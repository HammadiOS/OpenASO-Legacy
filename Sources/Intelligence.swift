import Foundation

struct MarketEvidence: Codable {
    var sampleCount: Int
    var ratedCount: Int
    var medianRatings: Int?
    var exactTitleMatches: Int
    var smallRatingApps: Int
    var meanRating: Double?
    var source: SearchSource

    init(_ snapshot: SearchSnapshot) {
        let sample = Array(snapshot.apps.prefix(10))
        let counts = sample.compactMap(\.userRatingCount).filter { $0 >= 0 }.sorted()
        let stars = sample.compactMap(\.averageUserRating).filter { (0...5).contains($0) }
        let tokens = words(snapshot.keyword)
        self.sampleCount = sample.count
        ratedCount = counts.count
        if counts.isEmpty { medianRatings = nil }
        else {
            let m = counts.count / 2
            medianRatings = counts.count.isMultiple(of: 2) ? counts[m-1] + (counts[m] - counts[m-1])/2 : counts[m]
        }
        exactTitleMatches = sample.filter { app in
            let title = words(app.trackName)
            guard !tokens.isEmpty, title.count >= tokens.count else { return false }
            return (0...(title.count - tokens.count)).contains { Array(title[$0..<($0+tokens.count)]) == tokens }
        }.count
        smallRatingApps = counts.filter { $0 < 100 }.count
        meanRating = stars.isEmpty ? nil : stars.reduce(0,+) / Double(stars.count)
        source = snapshot.source
    }
}

struct KeywordLead: Identifiable, Codable {
    var phrase: String
    var origin: String
    var id: String { key(phrase) }
}

enum Discovery {
    // Generic modifiers are hypotheses, not measured autocomplete or demand.
    static func leads(seed: String, apps: [StoreApp]) -> [KeywordLead] {
        let base = key(seed)
        guard !base.isEmpty else { return [] }
        let baseWords = Set(words(base))
        let generic = ["offline", "batch", "automatic", "fast", "simple", "converter", "organizer", "manager", "editor", "utility", "tool", "export", "import", "sync"]
        let extracted = suggestions(seed: seed, apps: apps).filter { term in !baseWords.isDisjoint(with: words(term)) }
        var leads = extracted.map { KeywordLead(phrase:$0,origin:"Related competitor metadata") }
        for modifier in generic where !baseWords.contains(modifier) {
            leads.append(KeywordLead(phrase: base + " " + modifier, origin:"Untested feature hypothesis"))
        }
        var seen = Set<String>([base])
        return Array(leads.filter { seen.insert($0.id).inserted && $0.phrase.count <= 80 }.prefix(35))
    }

    static func observations(_ snapshots: [SearchSnapshot], appID: Int64, country: String, platform: Platform) -> [RatingObservation] {
        let rows: [RatingObservation] = snapshots.compactMap { s in
            guard s.country == country, s.platform == platform,
                  let app = s.apps.first(where: { $0.id == appID }),
                  let count = app.userRatingCount, count >= 0 else { return nil }
            return RatingObservation(date:s.date, count:count, source:s.source)
        }
        return rows.sorted { $0.date > $1.date }
    }
}

struct RatingObservation: Identifiable, Codable {
    var date: Date
    var count: Int
    var source: SearchSource
    var id: String { "\(date.timeIntervalSince1970)-\(source.rawValue)" }
}

struct CompetitorSample: Identifiable {
    var app: StoreApp
    var reviews: [Review]
    var error: String?
    var id: Int64 { app.id }
}

struct GapTheme: Identifiable, Codable {
    var label: String
    var criticalReviews: Int
    var apps: Int
    var excerpt: String
    var id: String { label }
}

enum Gaps {
    static let categories: [(String,[String])] = [
        ("Crashes and stability",["crash","crashes","crashing","freeze","freezes","frozen","hang","hangs","bug","bugs","broken","error","errors"]),
        ("Pricing and subscription",["subscription","subscriptions","paywall","expensive","pricing","refund","trial","billing","charged","price"]),
        ("Performance and speed",["slow","lag","laggy","performance","speed","loading","takes forever"]),
        ("Files and export",["export","import","format","save","saving","files","folder","folders","conversion"]),
        ("Offline and connectivity",["offline","internet","network","connection","sync","icloud","server"]),
        ("Usability and workflow",["confusing","interface","difficult","complicated","workflow","keyboard","shortcut","shortcuts","navigation"]),
        ("Accessibility and compatibility",["accessibility","compatible","compatibility","screen reader","voiceover","macos","ventura","sonoma","sequoia"]),
        ("Privacy and login",["privacy","tracking","account","sign in","login","permission","permissions","data collection"]),
        ("Feature requests",["please add","wish","missing","feature request","would like","needs","should add"])
    ]
    static func themes(_ samples: [CompetitorSample]) -> [GapTheme] {
        categories.compactMap { category, terms in
            var count = 0
            var affected = Set<Int64>()
            var excerpt = ""
            for sample in samples {
                for review in sample.reviews where review.rating <= 3 {
                    let body = words(review.title + " " + review.body)
                    let joined = " " + body.joined(separator:" ") + " "
                    guard terms.contains(where: { joined.contains(" " + $0 + " ") }) else { continue }
                    count += 1
                    affected.insert(sample.id)
                    if excerpt.isEmpty { excerpt = String((review.title + ": " + review.body).prefix(240)) }
                }
            }
            guard count > 0 else { return nil }
            return GapTheme(label:category,criticalReviews:count,apps:affected.count,excerpt:excerpt)
        }.sorted { a,b in a.criticalReviews == b.criticalReviews ? a.label < b.label : a.criticalReviews > b.criticalReviews }
    }
}

extension AppleResearch {
    static func lookupMany(ids: [Int64], country: String, platform: Platform) async throws -> [StoreApp] {
        let valid = Array(ids.filter { $0 > 0 }.prefix(50))
        guard !valid.isEmpty else { return [] }
        let endpoint = try url(host: "itunes.apple.com", path: "/lookup", query: ["id":valid.map { String($0) }.joined(separator:","),"country":country,"entity":platform.entity])
        let data = try await request(endpoint)
        return try JSONDecoder().decode(Response.self, from:data).results
    }

    // Only trust pagination references tied to the verified matching page and a
    // nonambiguous prefix/disjoint continuation. Never use hydrated catalog order.
    static func continuationIDs(_ data: Data, keyword: String, country: String, platform: Platform, shown: [Int64]) -> [Int64]? {
        guard let html = String(data:data,encoding:.utf8),
            let regex = try? NSRegularExpression(pattern: #"<script[^>]*id=["']serialized-server-data["'][^>]*>(.*?)</script>"#, options:.dotMatchesLineSeparators) else { return nil }
        let matches = regex.matches(in: html, range:NSRange(html.startIndex..<html.endIndex,in:html))
        guard matches.count == 1, let range = Range(matches[0].range(at:1),in:html) else { return nil }
        var json = String(html[range])
        for (a,b) in [("&quot;","\""),("&#34;","\""),("&#39;","'"),("&lt;","<"),("&gt;",">"),("&amp;","&")] { json = json.replacingOccurrences(of:a,with:b) }
        guard let parsed = try? JSONSerialization.jsonObject(with:Data(json.utf8)), let root = parsed as? [String:Any], let entries = root["data"] as? [[String:Any]] else { return nil }
        let matching = entries.filter { entry in
            guard let intent = entry["intent"] as? [String:Any] else { return false }
            return intent["$kind"] as? String == "SearchResultsPageIntent" && intent["term"] as? String == keyword && (intent["storefront"] as? String)?.lowercased() == country && intent["platform"] as? String == platform.rawValue
        }
        guard matching.count == 1, let page = matching[0]["data"] as? [String:Any], let next = page["nextPage"] as? [String:Any], let refs = next["results"] as? [[String:Any]] else { return nil }
        var ordered: [Int64] = []
        var seen = Set<Int64>()
        for ref in refs {
            let type = ref["type"] as? String
            if ["editorial-items","app-bundles","in-apps"].contains(type ?? "") { continue }
            guard type == "apps", let id = number(ref["id"]), id > 0 else { return nil }
            if seen.insert(id).inserted { ordered.append(id) }
        }
        if ordered.starts(with: shown) { return ordered }
        if seen.isDisjoint(with: shown) { return shown + ordered }
        return nil
    }
}
