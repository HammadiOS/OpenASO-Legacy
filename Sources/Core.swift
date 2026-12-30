import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum Platform: String, Codable, CaseIterable, Identifiable {
    case mac, iphone, ipad
    var id: String { rawValue }
    var title: String { self == .mac ? "Mac" : self == .iphone ? "iPhone" : "iPad" }
    var entity: String { self == .mac ? "macSoftware" : self == .iphone ? "software" : "iPadSoftware" }
}

struct StoreApp: Codable, Identifiable, Hashable {
    var trackId: Int64
    var trackName: String
    var sellerName: String?
    var subtitle: String?
    var primaryGenreName: String?
    var description: String?
    var artworkUrl100: String?
    var trackViewUrl: String?
    var formattedPrice: String?
    var price: Double?
    var currency: String?
    var averageUserRating: Double?
    var userRatingCount: Int?
    var version: String?
    var currentVersionReleaseDate: String?
    var screenshotUrls: [String]?
    var ipadScreenshotUrls: [String]?
    var id: Int64 { trackId }
    func listing(country: String) -> URL? {
        URL(string: "https://apps.apple.com/\(country.lowercased())/app/id\(trackId)")
    }
    var displayPrice: String { formattedPrice ?? (price.map { $0 == 0 ? "Free" : String(format: "%.2f", $0) + " " + (currency ?? "") } ?? "Unknown") }
}

enum SearchSource: String, Codable {
    case nativePage = "App Store web results (visible sample)"
    case catalogAPI = "iTunes catalog search (fallback)"
    case nativeExtended = "App Store web results (verified ordered IDs)"
    var native: Bool { self == .nativePage || self == .nativeExtended }
}

struct SearchSnapshot: Codable, Identifiable {
    var id = UUID()
    var keyword: String
    var country: String
    var platform: Platform
    var source: SearchSource
    var date = Date()
    var apps: [StoreApp]
    var note: String?
    var competition: Competition? { Competition.calculate(keyword: keyword, apps: apps, native: source.native) }
    func position(_ id: Int64) -> Int? { apps.firstIndex { $0.trackId == id }.map { $0 + 1 } }
}

struct Competition: Codable {
    var score: Int
    var rated: Int
    var sample: Int
    var confidence: String { rated >= 8 ? "Higher sample coverage" : rated >= 5 ? "Moderate sample coverage" : "Limited sample coverage" }
    static func calculate(keyword: String, apps: [StoreApp], native: Bool) -> Competition? {
        guard native else { return nil }
        let terms = Set(words(keyword))
        let top = Array(apps.prefix(10))
        let rated = top.compactMap(\.userRatingCount).filter { $0 >= 0 }
        guard !terms.isEmpty, top.count >= 3, rated.count >= 3 else { return nil }
        let authority = rated.map { min(1, log10(Double($0) + 1) / 6) }.reduce(0, +) / Double(rated.count)
        let saturation = top.map { app -> Double in
            let covered = terms.intersection(Set(words(app.trackName + " " + (app.subtitle ?? "")))).count
            return Double(covered) / Double(terms.count)
        }.reduce(0, +) / Double(top.count)
        return Competition(score: Int((100 * (0.7 * authority + 0.3 * saturation)).rounded()), rated: rated.count, sample: top.count)
    }
}

struct Review: Codable, Identifiable {
    var id: String
    var title: String
    var body: String
    var rating: Int
    var author: String
    var date: String
    var version: String
}

struct Popularity: Codable, Identifiable {
    var id = UUID()
    var keyword: String
    var country: String
    var score: Int
    var source: String
    var date: Date
}

struct Watch: Codable, Identifiable {
    var id = UUID()
    var keyword: String
    var country: String
    var platform: Platform
    var targetID: Int64?
    var targetName: String?
}

struct Workspace: Codable {
    var history: [SearchSnapshot] = []
    var watches: [Watch] = []
    var popularity: [Popularity] = []
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenASO Legacy", isDirectory: true).appendingPathComponent("workspace.json")
    }
    static func read() throws -> Workspace {
        guard FileManager.default.fileExists(atPath: url.path) else { return Workspace() }
        return try JSONDecoder().decode(Workspace.self, from: Data(contentsOf: url))
    }
    func write() throws {
        try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: Self.url, options: .atomic)
    }
    func history(for watch: Watch) -> [SearchSnapshot] {
        history.filter { key($0.keyword) == key(watch.keyword) && $0.country == watch.country && $0.platform == watch.platform }.sorted { $0.date > $1.date }
    }
    func demand(keyword: String, country: String) -> Popularity? {
        popularity.filter { key($0.keyword) == key(keyword) && $0.country == country }.max { $0.date < $1.date }
    }
}

func key(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
func words(_ text: String) -> [String] {
    text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
}
func unique(_ strings: [String]) -> [String] {
    var seen = Set<String>()
    return strings.filter { seen.insert(key($0)).inserted && !key($0).isEmpty }
}

let stopWords: Set<String> = ["the","and","for","you","your","this","that","with","are","was","not","but","have","from","can","will","app","apps","our","all","has","get","new","more","use","using","just","very","they","its","what","when","had","about","would","could","their","one","only","like","really","some","been","there","into","how","also","now","too","than","then","does","work","works"]

func suggestions(seed: String, apps: [StoreApp]) -> [String] {
    let titles = apps.prefix(15).flatMap { app -> [String] in
        let t = words(app.trackName + " " + (app.subtitle ?? "")).filter { $0.count >= 3 && !stopWords.contains($0) }
        let pairs = zip(t, t.dropFirst()).map { $0.0 + " " + $0.1 }
        return pairs + t
    }
    var counts: [String:Int] = [:]
    for t in titles { counts[t, default: 0] += 1 }
    let sorted = counts.keys.sorted { a,b in counts[a, default: 0] == counts[b, default: 0] ? a < b : counts[a, default: 0] > counts[b, default: 0] }
    return Array(unique([seed] + sorted).filter { key($0) != key(seed) }.prefix(25))
}

func reviewThemes(_ reviews: [Review]) -> [(String, Int)] {
    var counts: [String:Int] = [:]
    for review in reviews where review.rating <= 3 {
        let tokens = Set(words(review.title + " " + review.body).filter { $0.count >= 4 && !stopWords.contains($0) })
        for token in tokens { counts[token, default: 0] += 1 }
    }
    return counts.sorted { a,b in a.value == b.value ? a.key < b.key : a.value > b.value }.prefix(18).map { ($0.key,$0.value) }
}

struct MetadataDraft {
    var title: String
    var subtitle: String
    var keywords: String
    var violations: [String] {
        var result: [String] = []
        if title.count > 30 { result.append("Title exceeds 30 characters.") }
        if subtitle.count > 30 { result.append("Subtitle exceeds 30 characters.") }
        if keywords.utf8.count > 100 { result.append("Keyword field exceeds 100 UTF-8 bytes.") }
        let keywordTokens = words(keywords)
        let combined = words(title) + words(subtitle) + keywordTokens
        let duplicates = Set(combined.filter { token in combined.filter { $0 == token }.count > 1 }).sorted()
        if !duplicates.isEmpty { result.append("Repeated words: " + duplicates.joined(separator: ", ")) }
        if keywords.contains(", ") { result.append("Use commas without following spaces to save room.") }
        let filler = Set(keywordTokens).intersection(["app","free"])
        if !filler.isEmpty { result.append("Avoid generic filler: " + filler.sorted().joined(separator: ", ")) }
        return result
    }
    func coverage(_ term: String) -> String {
        let target = Set(words(term))
        guard !target.isEmpty else { return "Empty" }
        let visible = Set(words(title + " " + subtitle))
        let all = visible.union(words(keywords))
        if target.isSubset(of: visible) { return "Visible words" }
        if target.isSubset(of: all) { return "All words covered" }
        return "Missing: " + target.subtracting(all).sorted().joined(separator: ", ")
    }
}

enum CSV {
    static func encode(_ rows: [[String]]) -> String {
        rows.map { $0.map { value in
            // Prevent spreadsheet formula execution on catalog/user text.
            let guarded = ["=", "+", "-", "@", "\t", "\r"].contains(String(value.prefix(1))) ? "'" + value : value
            return "\"" + guarded.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []; var row: [String] = []; var field = ""; var quoted = false
        let chars = Array(text); var index = 0
        while index < chars.count {
            let c = chars[index]
            if c == "\"" {
                if quoted && index + 1 < chars.count && chars[index+1] == "\"" { field.append("\""); index += 1 }
                else { quoted.toggle() }
            } else if !quoted && c == "," { row.append(field); field = "" }
            else if !quoted && (c == "\n" || c == "\r" || c == "\r\n") {
                row.append(field); rows.append(row); row = []; field = ""
                if c == "\r" && index + 1 < chars.count && chars[index+1] == "\n" { index += 1 }
            } else { field.append(c) }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }
    static func search(_ snapshot: SearchSnapshot) -> String {
        let header = ["keyword","country","platform","source","observed_at","sample_position","app_id","title","seller","rating","rating_count","price","competition_estimate"]
        var rows: [[String]] = []
        let observed = ISO8601DateFormatter().string(from: snapshot.date)
        let competition = snapshot.competition.map { String($0.score) } ?? ""
        for (i, app) in snapshot.apps.enumerated() {
            let rating = app.averageUserRating.map { String($0) } ?? ""
            let count = app.userRatingCount.map { String($0) } ?? ""
            let row: [String] = [snapshot.keyword, snapshot.country, snapshot.platform.rawValue, snapshot.source.rawValue, observed, String(i+1), String(app.id), app.trackName, app.sellerName ?? "", rating, count, app.displayPrice, competition]
            rows.append(row)
        }
        return encode([header] + rows)
    }
}

enum ResearchError: LocalizedError {
    case invalidInput, response(String), nativeUnavailable
    var errorDescription: String? {
        switch self {
        case .invalidInput: return "Enter a keyword and a valid two-letter storefront code."
        case .response(let s): return s
        case .nativeUnavailable: return "The App Store web page did not expose a verified search sample."
        }
    }
}

struct AppleResearch {
    static let countries = ["us","gb","ca","au","de","fr","es","it","jp","kr","in","pk","br","mx","ae","sa","nl","se","sg"]
    static func request(_ url: URL, html: Bool = false) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue(html ? "text/html,application/xhtml+xml" : "application/json", forHTTPHeaderField: "Accept")
        if html { req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent") }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw ResearchError.response("Apple returned HTTP \(code). Try again later.")
        }
        guard data.count <= 20_000_000 else { throw ResearchError.response("Apple response exceeded the size limit.") }
        return data
    }
    static func url(host: String, path: String, query: [String:String]) throws -> URL {
        var c = URLComponents(); c.scheme = "https"; c.host = host; c.path = path
        c.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let value = c.url else { throw ResearchError.invalidInput }; return value
    }
    static func validate(keyword: String, country: String) throws {
        guard !key(keyword).isEmpty, keyword.count <= 120, country.utf8.count == 2, country.utf8.allSatisfy({ (97...122).contains($0) }) else { throw ResearchError.invalidInput }
    }
    struct Response: Decodable { var results: [StoreApp] }
    static func catalog(keyword: String, country: String, platform: Platform, limit: Int) async throws -> [StoreApp] {
        let endpoint = try url(host: "itunes.apple.com", path: "/search", query: ["term": keyword, "country":country,"entity":platform.entity,"limit":String(limit)])
        let data = try await request(endpoint)
        return try JSONDecoder().decode(Response.self, from: data).results
    }
    static func lookup(id: Int64, country: String, platform: Platform) async throws -> StoreApp? {
        let endpoint = try url(host: "itunes.apple.com", path: "/lookup", query: ["id":String(id),"country":country,"entity":platform.entity])
        let data = try await request(endpoint)
        return try JSONDecoder().decode(Response.self, from: data).results.first { $0.id == id }
    }
    static func search(keyword raw: String, country: String, platform: Platform, limit: Int = 20) async throws -> SearchSnapshot {
        let keyword = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        try validate(keyword: keyword, country: country)
        let count = min(max(limit, 1), 50)
        do {
            let endpoint = try url(host: "apps.apple.com", path: "/\(country)/\(platform.rawValue)/search", query: ["term":keyword])
            let data = try await request(endpoint, html: true)
            let apps = try parseNative(data, keyword: keyword, country: country, platform: platform)
            if apps.count < count, !apps.isEmpty,
               let ordered = continuationIDs(data, keyword: keyword, country: country, platform: platform, shown: apps.map(\.id)),
               ordered.count > apps.count {
                let wanted = Array(ordered.prefix(count))
                let tail = wanted.filter { id in !apps.contains(where: { $0.id == id }) }
                if let hydrated = try? await lookupMany(ids: tail, country: country, platform: platform) {
                    try Task.checkCancellation()
                    var byID: [Int64:StoreApp] = [:]
                    for item in hydrated where tail.contains(item.id) { byID[item.id] = item }
                    for item in apps { byID[item.id] = item }
                    if wanted.allSatisfy({ byID[$0] != nil }) {
                        return SearchSnapshot(keyword:keyword,country:country,platform:platform,source:.nativeExtended,apps:wanted.compactMap { byID[$0] },note:"Verified web order, later IDs hydrated through Apple's catalog; not personalized device results.")
                    }
                }
            }
            return SearchSnapshot(keyword: keyword, country: country, platform: platform, source: .nativePage, apps: Array(apps.prefix(count)), note: "Visible organic web results only; this may not include later results or match a personalized device search.")
        } catch is CancellationError { throw CancellationError() }
        catch {
            try Task.checkCancellation()
            let reason = error.localizedDescription
            let apps = try await catalog(keyword: keyword, country: country, platform: platform, limit: count)
            return SearchSnapshot(keyword: keyword, country: country, platform: platform, source: .catalogAPI, apps: apps, note: "Native web lookup unavailable: \(reason) Catalog order is not verified native ranking; difficulty unavailable.")
        }
    }
    static func number(_ value: Any?) -> Int64? {
        if let n = value as? NSNumber { return n.int64Value }
        if let s = value as? String { return Int64(s) }
        return nil
    }
    static func ratingCount(_ value: Any?) -> Int? {
        if let n = value as? NSNumber { return n.intValue >= 0 ? n.intValue : nil }
        guard let s = value as? String else { return nil }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if t.isEmpty { return nil }
        if t.hasSuffix("k") || t.hasSuffix("m") {
            let scale = t.hasSuffix("k") ? 1000.0 : 1000000.0
            return Double(t.dropLast().replacingOccurrences(of: ",", with: ".")).flatMap { Int(exactly: ($0 * scale).rounded()) }.flatMap { $0 >= 0 ? $0 : nil }
        }
        return Int(t.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: ".", with: "")).flatMap { $0 >= 0 ? $0 : nil }
    }
    static func artwork(_ d: [String:Any]?) -> String? {
        guard let d else { return nil }
        if let url = d["url"] as? String { return url }
        guard let t = d["template"] as? String else { return nil }
        return t.replacingOccurrences(of: "{w}", with: "200").replacingOccurrences(of: "{h}", with: "200").replacingOccurrences(of: "{c}", with: "bb").replacingOccurrences(of: "{f}", with: "jpg")
    }
    static func parseNative(_ data: Data, keyword: String, country: String, platform: Platform) throws -> [StoreApp] {
        guard let html = String(data: data, encoding: .utf8),
              let regex = try? NSRegularExpression(pattern: #"<script[^>]*id=["']serialized-server-data["'][^>]*>(.*?)</script>"#, options: .dotMatchesLineSeparators) else { throw ResearchError.nativeUnavailable }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..<html.endIndex, in: html))
        guard matches.count == 1, let range = Range(matches[0].range(at: 1), in: html) else { throw ResearchError.nativeUnavailable }
        var json = String(html[range])
        for (a,b) in [("&quot;","\""),("&#34;","\""),("&#39;","'"),("&lt;","<"),("&gt;",">"),("&amp;","&")] { json = json.replacingOccurrences(of: a, with: b) }
        guard let root = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String:Any], let entries = root["data"] as? [[String:Any]] else { throw ResearchError.nativeUnavailable }
        let entry = entries.filter { e in
            guard let intent = e["intent"] as? [String:Any] else { return false }
            return intent["$kind"] as? String == "SearchResultsPageIntent" && intent["term"] as? String == keyword && (intent["storefront"] as? String)?.lowercased() == country && intent["platform"] as? String == platform.rawValue
        }
        guard entry.count == 1, let page = entry[0]["data"] as? [String:Any], page["$kind"] as? String == "SearchResultsPage", let shelves = page["shelves"] as? [[String:Any]] else { throw ResearchError.nativeUnavailable }
        let authoritative = shelves.filter { $0["id"] as? String == "SearchResults.shelfId" && $0["$kind"] as? String == "Shelf" && $0["contentType"] as? String == "searchResult" }
        guard authoritative.count == 1, let rows = authoritative[0]["items"] as? [[String:Any]] else { throw ResearchError.nativeUnavailable }
        var seen = Set<Int64>(); var apps = [StoreApp]()
        for row in rows {
            let kind = row["$kind"] as? String ?? ""
            let type = row["resultType"] as? String
            if kind == "AppSearchResult" && type == "ad" { continue }
            if ["EditorialSearchResult","DeveloperSearchResult","AppBundleSearchResult","InAppSearchResult","GroupingSearchResult"].contains(kind) { continue }
            guard (kind == "AppSearchResult" && type == "content") || (kind == "AppEventSearchResult" && type == "appEvent"), let lock = row["lockup"] as? [String:Any], let id = number(lock["adamId"]), id > 0, let title = lock["title"] as? String, !title.isEmpty else { throw ResearchError.nativeUnavailable }
            guard seen.insert(id).inserted else { continue }
            apps.append(StoreApp(trackId: id, trackName: title, sellerName: lock["developerName"] as? String, subtitle: lock["developerTagline"] as? String, artworkUrl100: artwork(lock["icon"] as? [String:Any]), averageUserRating: (lock["rating"] as? NSNumber)?.doubleValue, userRatingCount: ratingCount(lock["ratingCount"])))
        }
        return apps
    }
    static func reviews(appID: Int64, country: String) async throws -> [Review] {
        guard appID > 0 else { throw ResearchError.invalidInput }
        try validate(keyword: "reviews", country: country)
        let endpoint = try url(host: "itunes.apple.com", path: "/\(country)/rss/customerreviews/page=1/id=\(appID)/sortby=mostrecent/json", query: [:])
        let data = try await request(endpoint)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String:Any], let feed = root["feed"] as? [String:Any] else { throw ResearchError.response("Apple review feed format changed.") }
        let rows = feed["entry"] as? [[String:Any]] ?? []
        func label(_ d: [String:Any], _ k: String) -> String { (d[k] as? [String:Any])?["label"] as? String ?? "" }
        return rows.compactMap { r in
            guard let stars = Int(label(r,"im:rating")), (1...5).contains(stars) else { return nil }
            let id = label(r,"id")
            return Review(id: id.isEmpty ? UUID().uuidString : id, title: label(r,"title"), body: label(r,"content"), rating: stars, author: (r["author"] as? [String:Any]).map { label($0,"name") } ?? "", date: label(r,"updated"), version: label(r,"im:version"))
        }
    }
}
