import SwiftUI
import AppKit
import UniformTypeIdentifiers
import CryptoKit

struct EvidenceRow: View {
    let snapshot: SearchSnapshot
    let popularity: Popularity?
    var evidence: MarketEvidence { MarketEvidence(snapshot) }
    var priority: Int? {
        guard let demand = popularity, let competition = snapshot.competition else { return nil }
        return (demand.score + 100 - competition.score) / 2
    }
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            HStack(alignment:.top) {
                VStack(alignment:.leading,spacing:3) {
                    Text(snapshot.keyword).font(.headline)
                    Text("\(snapshot.country.uppercased()) · \(snapshot.platform.title) · \(snapshot.source.rawValue)").font(.caption2).foregroundColor(.secondary)
                }
                Spacer()
                if let priority { Text("Priority \(priority)/100").font(.caption.weight(.semibold)).foregroundColor(.teal) }
            }
            HStack(spacing:8) {
                StatCard(title:"Popularity",value:popularity.map { String($0.score) } ?? "—",note:popularity?.source ?? "Unknown")
                StatCard(title:"Difficulty",value:snapshot.competition.map { String($0.score) } ?? "—",note:snapshot.competition?.confidence ?? "Native evidence needed")
                StatCard(title:"Median ratings",value:evidence.medianRatings.map { $0.formatted() } ?? "—",note:"\(evidence.ratedCount)/\(evidence.sampleCount) apps")
                StatCard(title:"Exact titles",value:"\(evidence.exactTitleMatches)/\(evidence.sampleCount)",note:"Top-ten result sample")
            }
            if let app = snapshot.apps.first {
                HStack {
                    AppIcon(app:app,size:24)
                    Text(app.trackName).font(.caption).lineLimit(1)
                    Spacer()
                    Text("\(snapshot.apps.count) results returned").font(.caption2).foregroundColor(.secondary)
                }
            }
        }.padding(12).background(Color(NSColor.controlBackgroundColor).opacity(0.55)).cornerRadius(9)
    }
}

struct DiscoveryView: View {
    @EnvironmentObject var store: Store
    @State private var seed = "pdf compressor"
    @State private var country = "us"
    @State private var platform = Platform.mac
    @State private var base: SearchSnapshot?
    @State private var leads: [KeywordLead] = []
    @State private var opted = Set<String>()
    @State private var scans: [SearchSnapshot] = []
    @State private var errors: [String] = []
    @State private var busy = false
    @State private var progress = ""
    @State private var task: Task<Void,Never>?
    @State private var customLead = ""
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            PageHeader(title:"Keyword Discovery",subtitle:"Start with a product problem; expand, select and verify feature-specific keyword leads.")
            HStack {
                TextField("Root keyword, e.g. image resizer",text:$seed).textFieldStyle(.roundedBorder)
                Button("Discover") { discover() }.buttonStyle(.borderedProminent).disabled(busy || key(seed).isEmpty)
            }
            HStack {
                MarketPicker(country:$country,platform:$platform)
                Spacer()
                if busy { ProgressView().controlSize(.small); Text(progress).font(.caption); Button("Stop") { task?.cancel() } }
            }
            if let base {
                Text("Seed: \(base.keyword) · \(base.country.uppercased()) · \(base.platform.title) · \(base.source.rawValue)").font(.caption).foregroundColor(.secondary)
            }
            HStack(alignment:.top,spacing:15) {
                leadColumn
                Divider()
                resultsColumn
            }.frame(maxHeight:.infinity)
            Text("Only verified native samples receive difficulty. Metadata-derived and generated leads are hypotheses; Apple Ads popularity, if available, is a separate index.").font(.caption).foregroundColor(.secondary)
        }.padding(22).onDisappear { task?.cancel() }
    }
    var leadColumn: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("Candidate leads").font(.headline); Spacer()
                Text("\(opted.count)/8").font(.caption).foregroundColor(.secondary)
            }
            HStack {
                TextField("Add your own phrase",text:$customLead).textFieldStyle(.roundedBorder)
                Button("Add") { addCustom() }.disabled(busy || key(customLead).isEmpty || base == nil)
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:8) {
                    ForEach(leads) { lead in
                        Toggle(isOn:Binding(get:{ opted.contains(lead.id) },set:{ value in
                            if value && opted.count < 8 { opted.insert(lead.id) }
                            else if !value { opted.remove(lead.id) }
                        })) {
                            VStack(alignment:.leading,spacing:2) {
                                Text(lead.phrase).font(.caption.weight(.medium))
                                Text(lead.origin).font(.caption2).foregroundColor(.secondary)
                            }
                        }.disabled(busy || (!opted.contains(lead.id) && opted.count >= 8))
                        Divider()
                    }
                    if leads.isEmpty { Text("Discover a seed to generate related candidates.").font(.caption).foregroundColor(.secondary).padding() }
                }
            }
            Button("Verify selected keywords") { verify() }.buttonStyle(.borderedProminent).disabled(busy || opted.isEmpty)
        }.frame(width:260)
    }
    var resultsColumn: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Text("Verified research samples").font(.headline); Spacer()
                Button("Export CSV") { export() }.disabled(scans.isEmpty)
            }
            ScrollView {
                LazyVStack(spacing:10) {
                    ForEach(scans) { snapshot in
                        EvidenceRow(snapshot:snapshot,popularity:store.workspace.demand(keyword:snapshot.keyword,country:snapshot.country))
                    }
                    ForEach(errors,id:\.self) { ErrorStrip(text:$0) }
                    if scans.isEmpty { Text("Run discovery, then verify the most relevant candidates.").font(.caption).foregroundColor(.secondary).padding(.top,50) }
                }
            }
        }.frame(maxWidth:.infinity)
    }
    func addCustom() {
        let value = customLead.trimmingCharacters(in:.whitespacesAndNewlines)
        let lead = KeywordLead(phrase:value,origin:"User-supplied candidate")
        if !leads.contains(where:{ $0.id == lead.id }), leads.count < 75 { leads.insert(lead,at:0) }
        customLead = ""
    }
    func discover() {
        let term = seed, market = country, device = platform
        busy = true; progress = "Finding related terms…"; errors = []; leads = []; opted = []; scans = []; base = nil
        task = Task { @MainActor in
            defer { busy = false; progress = "" }
            do {
                let result = try await AppleResearch.search(keyword:term,country:market,platform:device,limit:20)
                try Task.checkCancellation()
                base = result; store.record(result); scans = [result]
                leads = Discovery.leads(seed:term,apps:result.apps)
            } catch { if !Task.isCancelled { errors.append(error.localizedDescription) } }
        }
    }
    func verify() {
        guard let base else { return }
        let batch = leads.filter { opted.contains($0.id) }.map(\.phrase)
        busy = true; errors = []
        task = Task { @MainActor in
            defer { busy = false; progress = "" }
            for (i,term) in batch.enumerated() {
                if Task.isCancelled { break }
                progress = "\(i+1)/\(batch.count)"
                do {
                    let s = try await AppleResearch.search(keyword:term,country:base.country,platform:base.platform,limit:20)
                    try Task.checkCancellation()
                    scans.removeAll { key($0.keyword) == key(s.keyword) }; scans.append(s); store.record(s)
                } catch { if !Task.isCancelled { errors.append("\(term): \(error.localizedDescription)") } }
                if i+1 < batch.count { try? await Task.sleep(nanoseconds:1_100_000_000) }
            }
        }
    }
    func export() {
        var rows = [["keyword","country","platform","ranking_source","sample_count","median_rating_count","rated_sample","exact_title_matches","difficulty","popularity","popularity_source"]]
        for s in scans {
            let evidence = MarketEvidence(s)
            let p = store.workspace.demand(keyword:s.keyword,country:s.country)
            let median = evidence.medianRatings.map { String($0) } ?? ""
            let difficulty = s.competition.map { String($0.score) } ?? ""
            let popularity = p.map { String($0.score) } ?? ""
            let source = p?.source ?? ""
            let row: [String] = [s.keyword,s.country,s.platform.rawValue,s.source.rawValue,String(s.apps.count),median,String(evidence.ratedCount),String(evidence.exactTitleMatches),difficulty,popularity,source]
            rows.append(row)
        }
        store.export(CSV.encode(rows),name:"keyword-discovery.csv")
    }
}

struct MarketComparisonView: View {
    @EnvironmentObject var store: Store
    @State private var keyword = "pdf compressor"
    @State private var platform = Platform.mac
    @State private var markets = Set(["us","gb","de"])
    @State private var snapshots: [SearchSnapshot] = []
    @State private var errors: [String] = []
    @State private var busy = false
    @State private var progress = ""
    @State private var task: Task<Void,Never>?
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            PageHeader(title:"Market Comparison",subtitle:"Compare the same keyword across up to five storefronts; spot localization and competitor differences.")
            HStack {
                TextField("Keyword",text:$keyword).textFieldStyle(.roundedBorder)
                Picker("Platform",selection:$platform) { ForEach(Platform.allCases) { p in Text(p.title).tag(p) } }.frame(width:150)
                Button("Compare") { run() }.buttonStyle(.borderedProminent).disabled(busy || markets.isEmpty || key(keyword).isEmpty)
                if busy { ProgressView().controlSize(.small); Button("Stop") { task?.cancel() } }
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),alignment:.leading,spacing:8) {
                ForEach(AppleResearch.countries,id:\.self) { c in
                    Toggle(c.uppercased(),isOn:Binding(get:{ markets.contains(c) },set:{ value in
                        if value && markets.count < 5 { markets.insert(c) } else if !value { markets.remove(c) }
                    })).disabled(busy || (!markets.contains(c) && markets.count >= 5))
                    .help(Locale(identifier:"en_US").localizedString(forRegionCode:c.uppercased()) ?? c)
                }
            }.padding(10).background(Color(NSColor.controlBackgroundColor)).cornerRadius(8)
            HStack {
                Text(busy ? progress : "\(snapshots.count) storefront samples").font(.caption).foregroundColor(.secondary)
                Spacer()
                Button("Export comparison") { export() }.disabled(snapshots.isEmpty)
            }
            ScrollView {
                LazyVStack(spacing:12) {
                    ForEach(snapshots) { s in EvidenceRow(snapshot:s,popularity:store.workspace.demand(keyword:s.keyword,country:s.country)) }
                    if snapshots.count > 1 { overlapPanel }
                    ForEach(errors,id:\.self) { ErrorStrip(text:$0) }
                }
            }
            Text("A different local-language seed may be needed to evaluate localized demand. A storefront sample is not total market size.").font(.caption).foregroundColor(.secondary)
        }.padding(22).onDisappear { task?.cancel() }
    }
    var overlapPanel: some View {
        let results = crossMarketApps()
        return VStack(alignment:.leading,spacing:8) {
            Text("Competitors across storefronts").font(.headline)
            ForEach(results.prefix(12),id:\.app.id) { item in
                HStack {
                    AppIcon(app:item.app,size:30); Text(item.app.trackName).font(.caption)
                    Spacer()
                    Text(item.countries.sorted().map { $0.uppercased() }.joined(separator:" · ")).font(.caption2).foregroundColor(.secondary)
                }
                Divider()
            }
        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Color(NSColor.controlBackgroundColor)).cornerRadius(8)
    }
    func crossMarketApps() -> [(app:StoreApp,countries:[String])] {
        var apps: [Int64:StoreApp] = [:], countries: [Int64:Set<String>] = [:]
        for s in snapshots {
            for a in s.apps.prefix(10) { apps[a.id] = a; countries[a.id,default:[]].insert(s.country) }
        }
        return apps.values.map { (app:$0,countries:Array(countries[$0.id] ?? [])) }.sorted { a,b in a.countries.count == b.countries.count ? a.app.trackName < b.app.trackName : a.countries.count > b.countries.count }
    }
    func run() {
        let term = keyword, device = platform, selected = markets.sorted()
        snapshots = []; errors = []; busy = true
        task = Task { @MainActor in
            defer { busy = false }
            for (i,market) in selected.enumerated() {
                if Task.isCancelled { break }
                progress = "\(i+1)/\(selected.count): \(market.uppercased())"
                do {
                    let s = try await AppleResearch.search(keyword:term,country:market,platform:device,limit:20)
                    try Task.checkCancellation(); snapshots.append(s); store.record(s)
                } catch { if !Task.isCancelled { errors.append("\(market): \(error.localizedDescription)") } }
                if i+1 < selected.count { try? await Task.sleep(nanoseconds:1_100_000_000) }
            }
        }
    }
    func export() {
        var rows = [["keyword","country","platform","source","sample_position","app_id","title","rating_count","rating"]]
        for s in snapshots {
            for (i,a) in s.apps.enumerated() {
                let count = a.userRatingCount.map { String($0) } ?? ""
                let rating = a.averageUserRating.map { String($0) } ?? ""
                let row: [String] = [s.keyword,s.country,s.platform.rawValue,s.source.rawValue,String(i+1),String(a.id),a.trackName,count,rating]
                rows.append(row)
            }
        }
        store.export(CSV.encode(rows),name:"market-comparison.csv")
    }
}

struct GapResearchView: View {
    @EnvironmentObject var store: Store
    @State private var keyword = "pdf compressor"
    @State private var country = "us"
    @State private var platform = Platform.mac
    @State private var sampleCount = 5
    @State private var snapshot: SearchSnapshot?
    @State private var samples: [CompetitorSample] = []
    @State private var busy = false
    @State private var error: String?
    @State private var progress = ""
    @State private var task: Task<Void,Never>?
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            PageHeader(title:"Competitor Gap Lab",subtitle:"Mine recent critical reviews and public pricing to find feature, usability and monetization gaps.")
            HStack {
                TextField("Keyword or app niche",text:$keyword).textFieldStyle(.roundedBorder)
                Button("Research competitors") { run() }.buttonStyle(.borderedProminent).disabled(busy || key(keyword).isEmpty)
                if busy { ProgressView().controlSize(.small); Button("Stop") { task?.cancel() } }
            }
            HStack {
                MarketPicker(country:$country,platform:$platform)
                Picker("Apps",selection:$sampleCount) { ForEach([3,5,8],id:\.self) { Text(String($0)).tag($0) } }.frame(width:100)
                Spacer()
                Button("Export reviews") { export() }.disabled(samples.isEmpty)
                Button("Export themes") { exportThemes() }.disabled(Gaps.themes(samples).isEmpty)
            }.disabled(busy)
            if busy { Text(progress).font(.caption).foregroundColor(.secondary) }
            if let error { ErrorStrip(text:error) }
            HStack(spacing:10) {
                StatCard(title:"Competitors sampled",value:String(samples.count),note:snapshot?.source.rawValue ?? "No sample yet")
                StatCard(title:"Reviews returned",value:String(samples.reduce(0) { $0 + $1.reviews.count }),note:"Public recent feed")
                StatCard(title:"Critical reviews",value:String(samples.reduce(0) { $0 + $1.reviews.filter { $0.rating <= 3 }.count }),note:"1–3 stars")
            }
            HStack(alignment:.top,spacing:12) {
                competitorColumn
                Divider()
                themesColumn
            }.frame(maxHeight:.infinity)
            Text("Categories are explicit keyword-based leads, not semantic AI findings. Review coverage and pricing vary by storefront; validate excerpts before deciding what to build.").font(.caption).foregroundColor(.secondary)
        }.padding(22).onDisappear { task?.cancel() }
    }
    var competitorColumn: some View {
        VStack(alignment:.leading,spacing:9) {
            Text("Competitors").font(.headline)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    ForEach(samples) { sample in
                        VStack(alignment:.leading,spacing:6) {
                            HStack(alignment:.top) {
                                AppIcon(app:sample.app)
                                VStack(alignment:.leading,spacing:3) {
                                    Text(sample.app.trackName).font(.caption.weight(.semibold))
                                    Text(sample.app.displayPrice).font(.caption)
                                    Text(sample.app.userRatingCount.map { "\($0.formatted()) ratings" } ?? "Ratings unknown").font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer(minLength:0)
                            }
                            Text("\(sample.reviews.count) recent · \(sample.reviews.filter { $0.rating <= 3 }.count) critical").font(.caption2)
                            if let error = sample.error { Text(error).font(.caption2).foregroundColor(.orange) }
                            if let country = snapshot?.country, let url = sample.app.listing(country:country) { Link("Open listing",destination:url).font(.caption2) }
                            Divider()
                        }
                    }
                }
            }
        }.frame(width:245)
    }
    var themesColumn: some View {
        VStack(alignment:.leading,spacing:9) {
            Text("Repeated problem signals").font(.headline)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:12) {
                    ForEach(Gaps.themes(samples)) { theme in
                        VStack(alignment:.leading,spacing:6) {
                            HStack {
                                Text(theme.label).font(.headline)
                                Spacer()
                                Text("\(theme.criticalReviews) reviews · \(theme.apps) apps").font(.caption).foregroundColor(.teal)
                            }
                            Text(theme.excerpt).font(.caption).foregroundColor(.secondary).textSelection(.enabled)
                            Text("Example review excerpt").font(.caption2).foregroundColor(.secondary)
                        }.padding(12).frame(maxWidth:.infinity,alignment:.leading).background(Color(NSColor.controlBackgroundColor)).cornerRadius(8)
                    }
                    if Gaps.themes(samples).isEmpty { Text("No matching critical-review themes in the current sample. This is not proof of zero problems.").font(.caption).foregroundColor(.secondary).padding() }
                }
            }
        }.frame(maxWidth:.infinity)
    }
    func run() {
        let term = keyword, market = country, device = platform, count = sampleCount
        busy = true; samples = []; error = nil; snapshot = nil; progress = "Searching market…"
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let s = try await AppleResearch.search(keyword:term,country:market,platform:device,limit:20)
                try Task.checkCancellation(); snapshot = s; store.record(s)
                for (i,app) in s.apps.prefix(count).enumerated() {
                    if Task.isCancelled { break }
                    progress = "\(i+1)/\(min(count,s.apps.count)): \(app.trackName)"
                    let detail = (try? await AppleResearch.lookup(id:app.id,country:market,platform:device)) ?? app
                    if Task.isCancelled { break }
                    do {
                        let reviews = try await AppleResearch.reviews(appID:app.id,country:market)
                        try Task.checkCancellation(); samples.append(CompetitorSample(app:detail,reviews:reviews))
                    } catch { if !Task.isCancelled { samples.append(CompetitorSample(app:detail,reviews:[],error:error.localizedDescription)) } }
                    try? await Task.sleep(nanoseconds:1_100_000_000)
                }
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    func exportThemes() {
        guard let s = snapshot else { return }
        var rows = [["keyword","country","platform","theme","critical_reviews","competitor_apps","example_excerpt"]]
        for theme in Gaps.themes(samples) {
            rows.append([s.keyword,s.country,s.platform.rawValue,theme.label,String(theme.criticalReviews),String(theme.apps),theme.excerpt])
        }
        store.export(CSV.encode(rows),name:"competitor-gaps.csv")
    }
    func export() {
        guard let s = snapshot else { return }
        var rows = [["keyword","country","platform","app_id","app_name","base_price","rating","review_title","review_body","review_date"]]
        for sample in samples {
            for r in sample.reviews {
                rows.append([s.keyword,s.country,s.platform.rawValue,String(sample.id),sample.app.trackName,sample.app.displayPrice,String(r.rating),r.title,r.body,r.date])
            }
        }
        store.export(CSV.encode(rows),name:"competitor-reviews.csv")
    }
}

struct HistoryView: View {
    @EnvironmentObject var store: Store
    @State private var filter = ""
    @State private var selection: UUID?
    var filtered: [SearchSnapshot] { store.workspace.history.filter { key(filter).isEmpty || key($0.keyword).contains(key(filter)) || $0.country == key(filter) } }
    var selected: SearchSnapshot? { filtered.first(where:{ $0.id == selection }) ?? filtered.first }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            PageHeader(title:"Research Library",subtitle:"Revisit past searches and compare public rating-count evidence over time.")
            HStack {
                TextField("Filter by keyword or country",text:$filter).textFieldStyle(.roundedBorder)
                Text("\(filtered.count) saved samples").font(.caption).foregroundColor(.secondary)
                Button("Export selected") { if let s = selected { store.export(CSV.search(s),name:"saved-search.csv") } }.disabled(selected == nil)
            }
            HStack(alignment:.top,spacing:12) {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:5) {
                        ForEach(filtered) { s in
                            Button { selection = s.id } label: {
                                VStack(alignment:.leading,spacing:3) {
                                    Text(s.keyword).font(.caption.weight(.semibold))
                                    Text("\(s.country.uppercased()) · \(s.platform.title) · \(s.date.formatted(date:.abbreviated,time:.shortened))").font(.caption2).foregroundColor(.secondary)
                                }.frame(maxWidth:.infinity,alignment:.leading).padding(9).background(selected?.id == s.id ? Color.teal.opacity(0.12) : Color(NSColor.controlBackgroundColor)).cornerRadius(7)
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(width:250)
                Divider()
                ScrollView {
                    VStack(alignment:.leading,spacing:9) {
                        if let s = selected {
                            EvidenceRow(snapshot:s,popularity:store.workspace.demand(keyword:s.keyword,country:s.country))
                            Text("Evidence in this sample").font(.headline)
                            ForEach(Array(s.apps.enumerated()),id:\.element.id) { index, app in
                                appHistoryRow(app,snapshot:s,index:index)
                                Divider()
                            }
                        } else { Text("Saved searches will appear here.").foregroundColor(.secondary) }
                    }.padding(.trailing,5)
                }
            }.frame(maxHeight:.infinity)
            Text("Rating counts are cumulative public observations, not downloads or revenue. Delta is only shown between distinct observations from the same source.").font(.caption).foregroundColor(.secondary)
        }.padding(22)
    }
    func appHistoryRow(_ app: StoreApp,snapshot: SearchSnapshot,index: Int) -> some View {
        let observations = Discovery.observations(store.workspace.history,appID:app.id,country:snapshot.country,platform:snapshot.platform).filter { $0.source == snapshot.source && $0.date < snapshot.date }
        let prior = observations.first
        let delta: Int? = prior.flatMap { previous in app.userRatingCount.map { $0 - previous.count } }
        return HStack {
            Text(String(index+1)).font(.caption2).foregroundColor(.secondary).frame(width:20)
            AppIcon(app:app,size:34)
            VStack(alignment:.leading,spacing:2) {
                Text(app.trackName).font(.caption.weight(.semibold))
                Text(app.sellerName ?? "").font(.caption2).foregroundColor(.secondary)
            }
            Spacer()
            VStack(alignment:.trailing,spacing:3) {
                Text(app.userRatingCount.map { "\($0.formatted()) ratings" } ?? "—").font(.caption)
                if let delta, let prior { Text("\(delta >= 0 ? "+" : "")\(delta) since \(prior.date.formatted(date:.abbreviated,time:.omitted))").font(.caption2).foregroundColor(.secondary) }
            }
        }
    }
}
