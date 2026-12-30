import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor final class Store: ObservableObject {
    @Published private(set) var workspace = Workspace()
    @Published var notice: String?
    private var writable = true

    init() {
        do { workspace = try Workspace.read() }
        catch { writable = false; notice = "Could not read the workspace. It was left unchanged. Back up \(Workspace.url.path) before recovery." }
    }
    func save(_ next: Workspace) {
        guard writable else { notice = "Workspace is read-only until its saved data is recovered."; return }
        do { try next.write(); workspace = next }
        catch { notice = "Could not save: \(error.localizedDescription)" }
    }
    func record(_ snap: SearchSnapshot) {
        var next = workspace
        next.history.insert(snap, at: 0)
        next.history = Array(next.history.prefix(500))
        save(next)
    }
    func watch(_ snapshot: SearchSnapshot, app: StoreApp? = nil) {
        var next = workspace
        guard !next.watches.contains(where: { key($0.keyword) == key(snapshot.keyword) && $0.country == snapshot.country && $0.platform == snapshot.platform && $0.targetID == app?.id }) else {
            notice = "Already on your watchlist."; return
        }
        next.watches.append(Watch(keyword: snapshot.keyword, country: snapshot.country, platform: snapshot.platform, targetID: app?.id, targetName: app?.trackName))
        save(next)
        if workspace.watches.count == next.watches.count { notice = "Added to the watchlist." }
    }
    func deleteWatch(_ id: UUID) {
        var next = workspace
        next.watches.removeAll { $0.id == id }
        save(next)
    }
    func mergePopularity(_ incoming: [Popularity]) {
        guard !incoming.isEmpty else { return }
        var next = workspace
        for row in incoming {
            next.popularity.removeAll { key($0.keyword) == key(row.keyword) && $0.country == row.country && $0.date == row.date && $0.source == row.source }
            next.popularity.append(row)
        }
        save(next)
    }
    func addPopularity(_ row: Popularity) {
        var next = workspace
        next.popularity.append(row)
        save(next)
    }
    func export(_ text: String, name: String) {
        let panel = NSSavePanel(); panel.nameFieldStringValue = name; panel.allowedContentTypes = [.commaSeparatedText]; panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do { try text.write(to: url, atomically: true, encoding: .utf8); notice = "CSV exported." }
            catch { notice = error.localizedDescription }
        }
    }
    func importPopularity() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.commaSeparatedText]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let rows = CSV.parse(try String(contentsOf: url, encoding: .utf8))
            guard let header = rows.first?.map({ key($0).replacingOccurrences(of: "\u{FEFF}", with: "") }), let ki = header.firstIndex(of: "keyword"), let ci = header.firstIndex(of: "country"), let si = header.firstIndex(of: "popularity") else { notice = "CSV needs keyword,country,popularity columns."; return }
            let sourceIndex = header.firstIndex(of: "source")
            let dateIndex = header.firstIndex(of: "observed_at")
            var next = workspace; var accepted = 0
            for row in rows.dropFirst().prefix(5000) {
                guard row.count > max(ki, max(ci, si)), let score = Int(key(row[si])), (1...100).contains(score), !key(row[ki]).isEmpty, key(row[ci]).utf8.count == 2, key(row[ci]).utf8.allSatisfy({ (97...122).contains($0) }) else { continue }
                let source = sourceIndex.flatMap { $0 < row.count ? row[$0] : nil } ?? "User-provided CSV"
                let date = dateIndex.flatMap { $0 < row.count ? ISO8601DateFormatter().date(from: row[$0]) : nil }
                next.popularity.append(Popularity(keyword: row[ki], country: key(row[ci]), score: score, source: "Imported: " + source + (date == nil ? " (import date; observation date unknown)" : ""), date: date ?? Date()))
                accepted += 1
            }
            guard accepted > 0 else { notice = "No valid rows. Popularity must be an index from 1 to 100."; return }
            save(next)
            if workspace.popularity.count == next.popularity.count { notice = "Imported \(accepted) popularity observations." }
        } catch { notice = error.localizedDescription }
    }
}

private let accent = Color(red: 0.10, green: 0.52, blue: 0.62)
enum SectionTab: String, CaseIterable, Identifiable {
    case research = "Keyword Explorer", discovery = "Keyword Discovery", opportunities = "Opportunity Scanner", markets = "Market Comparison", gaps = "Competitor Gap Lab", watchlist = "Rank Watchlist", history = "Research Library", metadata = "Metadata Lab", ads = "Apple Ads Popularity", settings = "Data & MCP"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .research: return "magnifyingglass"
        case .discovery: return "sparkle.magnifyingglass"
        case .markets: return "globe"
        case .gaps: return "bubble.left.and.bubble.right"
        case .history: return "clock.arrow.circlepath"
        case .ads: return "chart.bar.fill"
        case .opportunities: return "chart.bar.xaxis"
        case .watchlist: return "chart.line.uptrend.xyaxis"
        case .metadata: return "text.alignleft"
        case .settings: return "gearshape"
        }
    }
}

struct RootView: View {
    @StateObject private var store = Store()
    @State private var tab = SectionTab.research

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10).fill(accent).frame(width: 36, height: 36)
                        Image(systemName: "chart.bar.xaxis").font(.system(size: 19, weight: .semibold)).foregroundColor(.white)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("OpenASO").font(.system(size: 17, weight: .bold))
                        Text("Legacy").font(.caption).foregroundColor(.secondary)
                    }
                }.padding(.bottom, 18)
                ScrollView { VStack(alignment: .leading, spacing: 5) {
                ForEach(SectionTab.allCases) { item in
                    Button {
                        tab = item
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.icon).frame(width: 18)
                            Text(item.rawValue).font(.system(size: 13, weight: tab == item ? .semibold : .regular))
                            Spacer()
                        }.padding(11)
                        .foregroundColor(tab == item ? accent : .primary)
                        .background(tab == item ? accent.opacity(0.13) : Color.clear)
                        .cornerRadius(8)
                    }.buttonStyle(.plain)
                }
                } }
                Spacer(minLength: 0)
                Divider()
                HStack {
                    Image(systemName: "internaldrive")
                    Text("Local workspace").font(.caption)
                }.foregroundColor(.secondary).padding(.bottom, 6)
                Text("\(store.workspace.history.count) samples · \(store.workspace.watches.count) watches").font(.caption2).foregroundColor(.secondary)
                Text("Version 0.2 · macOS 13+").font(.caption2).foregroundColor(.secondary)
            }.padding(18).frame(width: 205).background(Color(NSColor.controlBackgroundColor))
            Divider()
            VStack(spacing: 0) {
                switch tab {
                case .research: ResearchView()
                case .discovery: DiscoveryView()
                case .markets: MarketComparisonView()
                case .gaps: GapResearchView()
                case .history: HistoryView()
                case .ads: AdsView()
                case .opportunities: OpportunitiesView()
                case .watchlist: WatchlistView()
                case .metadata: MetadataView()
                case .settings: SettingsView()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.environmentObject(store)
        .frame(minWidth: 1050, minHeight: 660)
        .alert("OpenASO Legacy", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("OK") { store.notice = nil }
        } message: { Text(store.notice ?? "") }
        .accentColor(accent)
    }
}

struct PageHeader: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 28, weight: .semibold))
            Text(subtitle).foregroundColor(.secondary).font(.subheadline)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MarketPicker: View {
    @Binding var country: String
    @Binding var platform: Platform
    var body: some View {
        Picker("Storefront", selection: $country) {
            ForEach(AppleResearch.countries, id: \.self) { c in
                Text((Locale(identifier: "en_US").localizedString(forRegionCode: c.uppercased()) ?? c.uppercased()) + " (" + c.uppercased() + ")").tag(c)
            }
        }.frame(width: 185)
        Picker("Platform", selection: $platform) {
            ForEach(Platform.allCases) { p in Text(p.title).tag(p) }
        }.frame(width: 140)
    }
}

struct StatCard: View {
    let title: String
    let value: String
    let note: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption).foregroundColor(.secondary)
            Text(value).font(.system(size: 25, weight: .semibold, design: .rounded)).lineLimit(1)
            Text(note).font(.caption2).foregroundColor(.secondary).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(13)
            .background(Color(NSColor.controlBackgroundColor)).cornerRadius(10)
    }
}

struct AppIcon: View {
    let app: StoreApp
    var size: CGFloat = 40
    var body: some View {
        AsyncImage(url: app.artworkUrl100.flatMap(URL.init(string:))) { phase in
            if let image = phase.image { image.resizable().scaledToFit() }
            else { ZStack { RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.14)); Image(systemName: "app").foregroundColor(.secondary) } }
        }.frame(width: size, height: size).cornerRadius(size / 5)
    }
}

struct ErrorStrip: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
            Text(text).font(.caption).textSelection(.enabled)
            Spacer(minLength: 0)
        }.padding(10).background(Color.orange.opacity(0.09)).cornerRadius(8)
    }
}

struct ResearchView: View {
    @EnvironmentObject var store: Store
    @State private var keyword = ""
    @State private var country = "us"
    @State private var platform = Platform.mac
    @State private var limit = 20
    @State private var snapshot: SearchSnapshot?
    @State private var selected: StoreApp?
    @State private var busy = false
    @State private var error: String?
    @State private var searchTask: Task<Void,Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "Keyword Explorer", subtitle: "Search organic app results and inspect competing apps by storefront.")
            HStack {
                TextField("e.g. PDF compressor", text: $keyword).textFieldStyle(.roundedBorder).onSubmit(run)
                Button { run() } label: { Label("Search", systemImage: "magnifyingglass") }
                    .buttonStyle(.borderedProminent).disabled(busy || key(keyword).isEmpty)
                if busy { ProgressView().controlSize(.small); Button("Stop") { searchTask?.cancel() } }
            }
            HStack {
                MarketPicker(country: $country, platform: $platform)
                Picker("Limit", selection: $limit) {
                    ForEach([10,20,50], id: \.self) { Text(String($0)).tag($0) }
                }.frame(width: 95)
                Spacer()
            }.disabled(busy)
            if let error { ErrorStrip(text: error) }
            if let s = snapshot {
                evidence(s)
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Search results").font(.headline)
                            Spacer()
                            Button { store.watch(s) } label: { Label("Track", systemImage: "pin") }
                            Button { store.export(CSV.search(s), name: "search-results.csv") } label: { Label("CSV", systemImage: "square.and.arrow.up") }
                        }
                        results(s)
                        if !suggestions(seed: s.keyword, apps: s.apps).isEmpty {
                            Text("Related terms from result metadata").font(.caption).foregroundColor(.secondary)
                            ScrollView(.horizontal, showsIndicators: true) {
                                HStack {
                                    ForEach(suggestions(seed: s.keyword, apps: s.apps), id: \.self) { term in
                                        Button(term) { keyword = term; run() }.buttonStyle(.bordered).disabled(busy)
                                    }
                                }
                            }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    Divider()
                    if let a = selected { AppDetail(app: a, snapshot: s).id("\(s.id)-\(a.id)").frame(width: 330) }
                    else { Text("Select an app to inspect its details and reviews.").foregroundColor(.secondary).frame(width: 300).frame(maxHeight: .infinity) }
                }
            } else {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass.circle").font(.system(size: 55, weight: .ultraLight)).foregroundColor(accent)
                    Text("Find your next opportunity").font(.title2.weight(.semibold))
                    Text("Choose a platform and storefront, then search a feature or app idea.").foregroundColor(.secondary)
                }.frame(maxWidth: .infinity)
                Spacer()
            }
        }.padding(22).onDisappear { searchTask?.cancel() }
    }

    func evidence(_ s: SearchSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                StatCard(title: "Visible sample", value: String(s.apps.count), note: "Not total market size")
                StatCard(title: "Competition estimate", value: s.competition.map { "\($0.score)/100" } ?? "Unknown", note: s.competition.map { "\($0.rated)/\($0.sample) rating counts" } ?? "Needs native result evidence")
                let demand = store.workspace.demand(keyword: s.keyword, country: s.country)
                StatCard(title: "Popularity index", value: demand.map { "\($0.score)/100" } ?? "Unknown", note: demand.map { $0.source } ?? "Import Apple Ads data")
            }
            Text("\(s.keyword) · \(s.country.uppercased()) · \(s.platform.title) · \(s.source.rawValue) · \(s.date.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption).foregroundColor(.secondary).textSelection(.enabled)
            if let n = s.note { Text(n).font(.caption2).foregroundColor(.secondary).lineLimit(3) }
        }
    }

    func results(_ s: SearchSnapshot) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(s.apps.enumerated()), id: \.element.id) { i, a in
                    Button { selected = a } label: {
                        HStack(spacing: 8) {
                            Text(String(i+1)).font(.caption.monospacedDigit()).foregroundColor(.secondary).frame(width: 22)
                            AppIcon(app: a)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(a.trackName).font(.system(size: 13, weight: .medium)).lineLimit(1)
                                Text(a.sellerName ?? "Unknown seller").font(.caption2).foregroundColor(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 5)
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(a.averageUserRating.map { String(format: "★ %.1f", $0) } ?? "—").font(.caption)
                                Text(a.userRatingCount.map { "\($0.formatted()) ratings" } ?? "Ratings unknown").font(.caption2).foregroundColor(.secondary)
                            }
                        }.padding(8).contentShape(Rectangle())
                            .background(selected?.id == a.id ? accent.opacity(0.10) : Color.clear)
                            .cornerRadius(7)
                    }.buttonStyle(.plain)
                    Divider()
                }
                if s.apps.isEmpty { Text("No apps in the returned sample. This does not prove no competition.").foregroundColor(.secondary).padding() }
            }
        }.frame(maxHeight: .infinity)
    }

    func run() {
        guard !busy, !key(keyword).isEmpty else { return }
        let term = keyword, market = country, device = platform, cap = limit
        busy = true; error = nil
        searchTask = Task { @MainActor in
            defer { busy = false }
            do {
                let result = try await AppleResearch.search(keyword: term, country: market, platform: device, limit: cap)
                try Task.checkCancellation()
                snapshot = result; selected = result.apps.first; store.record(result)
            } catch is CancellationError { }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}

struct AppDetail: View {
    @EnvironmentObject var store: Store
    let app: StoreApp
    let snapshot: SearchSnapshot
    @State private var detail: StoreApp?
    @State private var reviews: [Review]?
    @State private var loading = false
    @State private var error: String?
    @State private var reviewTask: Task<Void,Never>?
    @State private var onlyCritical = true
    var current: StoreApp { detail ?? app }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    AppIcon(app: current, size: 55)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(current.trackName).font(.headline)
                        Text(current.sellerName ?? "Unknown seller").font(.caption).foregroundColor(.secondary)
                        Text(current.subtitle ?? current.primaryGenreName ?? "").font(.caption2)
                    }
                    Spacer(minLength: 0)
                }
                HStack {
                    if let url = current.listing(country: snapshot.country) { Link("App Store", destination: url) }
                    Spacer()
                    Button { store.watch(snapshot, app: current) } label: { Label("Track app", systemImage: "pin") }
                }
                Divider()
                HStack {
                    StatCard(title: "Base price", value: current.displayPrice, note: "May exclude in-app purchases")
                    StatCard(title: "Rating", value: current.averageUserRating.map { String(format: "%.1f", $0) } ?? "—", note: current.userRatingCount.map { "\($0) ratings" } ?? "Count unknown")
                }
                if let desc = current.description {
                    Text("Description").font(.headline)
                    Text(desc).font(.caption).foregroundColor(.secondary).lineLimit(8).textSelection(.enabled)
                }
                if let urls = (snapshot.platform == .ipad ? current.ipadScreenshotUrls : current.screenshotUrls), !urls.isEmpty {
                    Text("Store screenshots").font(.headline)
                    ScrollView(.horizontal) {
                        HStack(alignment: .top) {
                            ForEach(Array(urls.prefix(5)), id: \.self) { raw in
                                AsyncImage(url: URL(string: raw)) { phase in
                                    if let img = phase.image { img.resizable().scaledToFit() }
                                    else { RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.1)) }
                                }.frame(width: 140, height: 135).cornerRadius(6)
                            }
                        }
                    }.frame(height: 150)
                }
                Divider()
                HStack {
                    Text("Recent reviews").font(.headline); Spacer()
                    Button(loading ? "Fetching…" : "Fetch reviews") { loadReviews() }.disabled(loading)
                }
                if loading { ProgressView().controlSize(.small) }
                if let error { ErrorStrip(text: error) }
                if let reviews {
                    let critical = reviews.filter { $0.rating <= 3 }
                    Text("\(reviews.count) recent reviews · \(critical.count) rated 1–3 stars").font(.caption).foregroundColor(.secondary)
                    if !reviewThemes(reviews).isEmpty {
                        Text("Frequent words in critical reviews").font(.caption.weight(.medium))
                        ForEach(Array(reviewThemes(reviews).prefix(8)), id: \.0) { theme in
                            HStack { Text(theme.0); Spacer(); Text("\(theme.1) reviews").foregroundColor(.secondary) }.font(.caption)
                        }
                        Text("Word frequency is a lead for manual review, not a verified complaint category.").font(.caption2).foregroundColor(.secondary)
                    }
                    Toggle("Show only 1–3 star reviews", isOn: $onlyCritical).font(.caption)
                    ForEach(onlyCritical ? critical : reviews) { review in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(repeating: "★", count: review.rating)).font(.caption).foregroundColor(.orange)
                            Text(review.title).font(.caption.weight(.semibold))
                            Text(review.body).font(.caption).textSelection(.enabled)
                            Text(review.version.isEmpty ? review.date : "v\(review.version) · \(review.date)").font(.caption2).foregroundColor(.secondary)
                            Divider()
                        }
                    }
                    if reviews.isEmpty { Text("No public reviews returned. The feed may be unavailable for this app or region.").font(.caption).foregroundColor(.secondary) }
                    Button("Export review CSV") {
                        store.export(CSV.encode([["app_id","country","rating","title","review","version","date"]] + reviews.map { [String(app.id),snapshot.country,String($0.rating),$0.title,$0.body,$0.version,$0.date] }), name: "reviews.csv")
                    }
                } else {
                    Text("Fetch a bounded recent sample from Apple's public review feed.").font(.caption).foregroundColor(.secondary)
                }
            }.padding(.trailing, 4)
        }.task {
            do { detail = try await AppleResearch.lookup(id: app.id, country: snapshot.country, platform: snapshot.platform) }
            catch { }
        }.onDisappear { reviewTask?.cancel() }
    }
    func loadReviews() {
        loading = true; error = nil
        reviewTask = Task { @MainActor in
            defer { loading = false }
            do { reviews = try await AppleResearch.reviews(appID: app.id, country: snapshot.country) }
            catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
}

struct OpportunitiesView: View {
    @EnvironmentObject var store: Store
    @State private var seeds = "pdf compressor\nclipboard manager\nmenu bar timer\nbatch image converter\nfile organizer"
    @State private var country = "us"
    @State private var platform = Platform.mac
    @State private var scans: [SearchSnapshot] = []
    @State private var errors: [String] = []
    @State private var task: Task<Void,Never>?
    @State private var progress = ""
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            PageHeader(title: "Opportunity Scanner", subtitle: "Compare demand evidence and estimated competition before choosing a niche.")
            Text("Feature keywords (one per line, up to 8 per scan)").font(.headline)
            TextEditor(text: $seeds).font(.system(.body, design: .monospaced)).frame(height: 95)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2)))
            HStack {
                MarketPicker(country: $country, platform: $platform)
                Spacer()
                if busy {
                    ProgressView().controlSize(.small)
                    Text(progress).font(.caption)
                    Button("Stop") { task?.cancel() }
                } else {
                    Button("Scan keywords") { scan() }.buttonStyle(.borderedProminent).disabled(key(seeds).isEmpty)
                }
            }
            HStack {
                StatCard(title: "Completed", value: String(scans.count), note: "Bounded keyword samples")
                StatCard(title: "Demand available", value: String(scans.filter { store.workspace.demand(keyword: $0.keyword,country: $0.country) != nil }.count), note: "User-imported index")
                StatCard(title: "Competition available", value: String(scans.filter { $0.competition != nil }.count), note: "Native evidence only")
            }
            HStack {
                Text("Opportunity evidence").font(.headline)
                Spacer()
                Button("Import popularity CSV") { store.importPopularity() }
                Button("Export CSV") { export() }.disabled(scans.isEmpty)
            }
            HStack {
                Text("Keyword").frame(maxWidth: .infinity, alignment: .leading)
                Text("Demand").frame(width: 70, alignment: .trailing)
                Text("Difficulty").frame(width: 75, alignment: .trailing)
                Text("Priority*").frame(width: 76, alignment: .trailing)
                Text("Top result").frame(width: 175, alignment: .leading)
                Text("Sample").frame(width: 55, alignment: .trailing)
            }.font(.caption.weight(.semibold)).foregroundColor(.secondary)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(sortedScans) { s in
                        HStack(spacing: 7) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.keyword).font(.system(size: 13, weight: .semibold))
                                Text(s.source.native ? "Native visible results" : "Catalog fallback").font(.caption2).foregroundColor(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            Text(store.workspace.demand(keyword: s.keyword, country: s.country).map { String($0.score) } ?? "—").frame(width: 70, alignment: .trailing)
                            Text(s.competition.map { String($0.score) } ?? "—").frame(width: 75, alignment: .trailing)
                            Text(priority(s).map(String.init) ?? "—").foregroundColor(accent).fontWeight(.semibold).frame(width: 76, alignment: .trailing)
                            Text(s.apps.first?.trackName ?? "No results").lineLimit(2).frame(width: 175, alignment: .leading)
                            Text(String(s.apps.count)).frame(width: 55, alignment: .trailing)
                        }.font(.caption).padding(.vertical, 4)
                        Divider()
                    }
                    ForEach(errors, id: \.self) { e in ErrorStrip(text: e) }
                    if scans.isEmpty && !busy { Text("Run a scan to compare your candidate keywords.").foregroundColor(.secondary).padding(.top, 30).frame(maxWidth: .infinity) }
                }
            }
            Text("* Priority = average of imported popularity and (100 − heuristic difficulty), only when both exist. It does not predict revenue or rankings. Unknown is not zero; verify intent and review gaps.").font(.caption).foregroundColor(.secondary)
        }.padding(22).onDisappear { task?.cancel() }
    }
    var sortedScans: [SearchSnapshot] {
        scans.sorted { a,b in
            let ap = priority(a) ?? -1, bp = priority(b) ?? -1
            return ap == bp ? a.keyword < b.keyword : ap > bp
        }
    }
    func priority(_ snapshot: SearchSnapshot) -> Int? {
        guard let p = store.workspace.demand(keyword: snapshot.keyword, country: snapshot.country), let d = snapshot.competition else { return nil }
        return (p.score + 100 - d.score) / 2
    }
    func scan() {
        let terms = Array(unique(seeds.components(separatedBy: .newlines)).prefix(8))
        let market = country, device = platform
        scans = []; errors = []; busy = true
        task = Task { @MainActor in
            defer { busy = false; progress = "" }
            for (i, term) in terms.enumerated() {
                if Task.isCancelled { break }
                progress = "\(i+1)/\(terms.count): \(term)"
                do {
                    let result = try await AppleResearch.search(keyword: term, country: market, platform: device, limit: 20)
                    try Task.checkCancellation(); scans.append(result); store.record(result)
                } catch { if !Task.isCancelled { errors.append("\(term): \(error.localizedDescription)") } }
                if i+1 < terms.count { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            }
        }
    }
    func export() {
        var rows: [[String]] = []
        for s in sortedScans {
            let p = store.workspace.demand(keyword: s.keyword, country: s.country)
            let popularity = p.map { String($0.score) } ?? ""
            let source = p?.source ?? ""
            let difficulty = s.competition.map { String($0.score) } ?? ""
            let priorityText = priority(s).map { String($0) } ?? ""
            let count = String(s.apps.count)
            let top = s.apps.first?.trackName ?? ""
            let observed = ISO8601DateFormatter().string(from:s.date)
            let row: [String] = [s.keyword, s.country, s.platform.rawValue, popularity, source, difficulty, priorityText, s.source.rawValue, count, top, observed]
            rows.append(row)
        }
        store.export(CSV.encode([["keyword","country","platform","popularity","popularity_source","difficulty_estimate","priority_estimate","ranking_source","sample_count","top_app","observed_at"]] + rows), name: "opportunities.csv")
    }
}

struct WatchlistView: View {
    @EnvironmentObject var store: Store
    @State private var selected: UUID?
    @State private var busy = false
    @State private var progress = ""
    @State private var task: Task<Void,Never>?
    @State private var errors: [String] = []
    @State private var pendingDelete: Watch?

    var selectedWatch: Watch? { store.workspace.watches.first { $0.id == selected } ?? store.workspace.watches.first }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "Rank Watchlist", subtitle: "Refresh tracked queries and compare dated samples. No background jobs required.")
            HStack {
                Text("\(store.workspace.watches.count) tracked queries").font(.headline)
                Spacer()
                if busy { ProgressView().controlSize(.small); Text(progress).font(.caption); Button("Stop") { task?.cancel() } }
                Button("Refresh all (up to 15)") { refresh(store.workspace.watches) }.disabled(busy || store.workspace.watches.isEmpty)
                Button("Export history CSV") { export() }.disabled(store.workspace.history.isEmpty)
            }
            HStack(alignment: .top, spacing: 16) {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(store.workspace.watches) { watch in
                            Button {
                                selected = watch.id
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(watch.keyword).font(.headline)
                                    Text(watch.targetName ?? "Market sample").font(.caption)
                                    Text("\(watch.country.uppercased()) · \(watch.platform.title)").font(.caption2).foregroundColor(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                                    .background(selectedWatch?.id == watch.id ? accent.opacity(0.1) : Color(NSColor.controlBackgroundColor)).cornerRadius(7)
                            }.buttonStyle(.plain)
                        }
                        if store.workspace.watches.isEmpty { Text("Track a keyword or app from Keyword Explorer.").foregroundColor(.secondary).padding() }
                    }
                }.frame(width: 245)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    if let watch = selectedWatch {
                        HStack {
                            Text(watch.keyword).font(.title2.weight(.semibold))
                            Spacer()
                            Button("Refresh") { refresh([watch]) }.disabled(busy)
                            Button(role: .destructive) { pendingDelete = watch } label: { Image(systemName: "trash") }.disabled(busy)
                        }
                        let history = store.workspace.history(for: watch)
                        let latest = history.first
                        HStack {
                            StatCard(title: "Native position", value: latest.flatMap { s in s.source.native ? watch.targetID.flatMap { s.position($0) } : nil }.map(String.init) ?? "—", note: watch.targetName ?? "No target app selected")
                            StatCard(title: "Snapshots", value: String(history.count), note: "Most recent 500 workspace samples retained")
                        }
                        Text("Rank is shown only when the target is in the native visible sample. Missing is not a position.").font(.caption).foregroundColor(.secondary)
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 9) {
                                ForEach(history) { s in
                                    HStack(alignment: .top) {
                                        VStack(alignment: .leading, spacing: 5) {
                                            Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.caption.weight(.semibold))
                                            Text(s.source.rawValue).font(.caption2).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        if let id = watch.targetID {
                                            if s.source.native, let p = s.position(id) { Text("#\(p)").font(.title3.weight(.semibold)).foregroundColor(accent) }
                                            else { Text("Unknown").font(.caption).foregroundColor(.secondary) }
                                        } else {
                                            Text(s.apps.first?.trackName ?? "No result").font(.caption).lineLimit(2)
                                        }
                                    }
                                    Divider()
                                }
                            }
                        }
                    } else { Spacer(); Text("No tracked keywords yet.").foregroundColor(.secondary).frame(maxWidth: .infinity); Spacer() }
                    ForEach(errors, id: \.self) { ErrorStrip(text: $0) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.padding(22)
            .confirmationDialog("Remove this watch? Recorded search history will remain.", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
                Button("Remove watch", role: .destructive) { if let w = pendingDelete { store.deleteWatch(w.id); pendingDelete = nil } }
                Button("Cancel", role: .cancel) { pendingDelete = nil }
            }
            .onDisappear { task?.cancel() }
    }
    func refresh(_ watches: [Watch]) {
        var seen = Set<String>()
        let batch = Array(watches.filter { seen.insert("\($0.country)|\($0.platform.rawValue)|\(key($0.keyword))").inserted }.prefix(15))
        busy = true; errors = []
        task = Task { @MainActor in
            defer { busy = false; progress = "" }
            for (i,w) in batch.enumerated() {
                guard !Task.isCancelled else { break }
                progress = "\(i+1)/\(batch.count)"
                do {
                    let s = try await AppleResearch.search(keyword: w.keyword, country: w.country, platform: w.platform)
                    try Task.checkCancellation(); store.record(s)
                } catch { if !Task.isCancelled { errors.append("\(w.keyword): \(error.localizedDescription)") } }
                if i+1 < batch.count { try? await Task.sleep(nanoseconds: 1_000_000_000) }
            }
        }
    }
    func export() {
        var rows = [["keyword","country","platform","observed_at","source","target_id","native_position","sample_count","top_app"]]
        for w in store.workspace.watches {
            for s in store.workspace.history(for: w) {
                let rank = s.source.native ? w.targetID.flatMap { s.position($0) }.map(String.init) : nil
                rows.append([s.keyword,s.country,s.platform.rawValue,ISO8601DateFormatter().string(from:s.date),s.source.rawValue,w.targetID.map(String.init) ?? "",rank ?? "",String(s.apps.count),s.apps.first?.trackName ?? ""])
            }
        }
        store.export(CSV.encode(rows), name: "rank-watchlist.csv")
    }
}

struct MetadataView: View {
    @EnvironmentObject var store: Store
    @State private var title = ""
    @State private var subtitle = ""
    @State private var keywordField = ""
    @State private var targets = ""
    var draft: MetadataDraft { MetadataDraft(title: title, subtitle: subtitle, keywords: keywordField) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "Metadata Lab", subtitle: "Validate your own metadata draft and see which candidate terms it covers.")
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text("App title").font(.headline); Spacer(); counter(title.count, max: 30) }
                    TextField("Title", text: $title)
                    HStack { Text("Subtitle").font(.headline); Spacer(); counter(subtitle.count, max: 30) }
                    TextField("Subtitle", text: $subtitle)
                    HStack { Text("Private keyword field").font(.headline); Spacer(); counter(keywordField.utf8.count, max: 100) }
                    TextField("keyword,phrase,another", text: $keywordField)
                    Text("Enter your own metadata; the app does not read private keywords or publish to App Store Connect. The 100-byte check is conservative for non-ASCII text.").font(.caption).foregroundColor(.secondary)
                }.textFieldStyle(.roundedBorder).padding(16).background(Color(NSColor.controlBackgroundColor)).cornerRadius(10)
                Text("Validation").font(.headline)
                if draft.violations.isEmpty {
                    Label("No length or duplication issues found.", systemImage: "checkmark.circle.fill").foregroundColor(.green)
                } else {
                    ForEach(draft.violations, id: \.self) { ErrorStrip(text: $0) }
                }
                Divider()
                Text("Keyword coverage").font(.headline)
                TextEditor(text: $targets).frame(height: 90).overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2)))
                Text("One target per line. Coverage checks token presence; it does not prove indexing or position.").font(.caption).foregroundColor(.secondary)
                HStack {
                    Button("Use watched keywords") { targets = unique(store.workspace.watches.map(\.keyword)).joined(separator: "\n") }
                    Spacer()
                    Button("Export coverage CSV") {
                        let terms = unique(targets.components(separatedBy: .newlines))
                        store.export(CSV.encode([["keyword","coverage"]] + terms.map { [$0,draft.coverage($0)] }), name: "metadata-coverage.csv")
                    }.disabled(key(targets).isEmpty)
                }
                ForEach(Array(unique(targets.components(separatedBy: .newlines)).prefix(100)), id: \.self) { term in
                    HStack { Text(term); Spacer(); Text(draft.coverage(term)).font(.caption).foregroundColor(.secondary) }
                    Divider()
                }
            }.padding(22)
        }
    }
    func counter(_ current: Int, max: Int) -> some View {
        Text("\(current)/\(max)").font(.caption.monospacedDigit()).foregroundColor(current > max ? .red : .secondary)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @State private var keyword = ""
    @State private var country = "us"
    @State private var score = ""
    @State private var source = "Apple Ads export"
    @State private var observedAt = Date()
    var mcpConfig: String {
        let path = Bundle.main.executablePath ?? "/Applications/OpenASO Legacy.app/Contents/MacOS/OpenASOLegacy"
        return "[mcp_servers.openaso_legacy]\ncommand = \"\(path.replacingOccurrences(of: "\"", with: "\\\""))\"\nargs = [\"--mcp-stdio\"]"
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                PageHeader(title: "Data & MCP", subtitle: "Manage your local evidence and connect a compatible desktop AI client.")
                GroupBox("Keyword popularity") {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Import or enter Apple Ads popularity (1–100). This is a user-provided index, not live search volume; scores are not assumed Mac-specific.").font(.caption).foregroundColor(.secondary)
                        HStack {
                            TextField("Keyword", text: $keyword)
                            Picker("Country", selection: $country) { ForEach(AppleResearch.countries, id: \.self) { Text($0.uppercased()).tag($0) } }.frame(width: 110)
                            TextField("1–100", text: $score).frame(width: 70)
                        }
                        HStack {
                            TextField("Evidence source", text: $source)
                            DatePicker("Observed", selection: $observedAt, in: ...Date(), displayedComponents: .date)
                            Button("Save") {
                                if let value = Int(score), (1...100).contains(value) {
                                    store.addPopularity(Popularity(keyword: keyword, country: country, score: value, source: "Entered: " + source, date: observedAt))
                                    keyword = ""; score = ""
                                }
                            }.buttonStyle(.borderedProminent).disabled(key(keyword).isEmpty || key(source).isEmpty || !(Int(score).map { (1...100).contains($0) } ?? false))
                        }
                        HStack {
                            Button("Import CSV") { store.importPopularity() }
                            Button("Export CSV") {
                                store.export(CSV.encode([["keyword","country","popularity","source","observed_at"]] + store.workspace.popularity.map { [$0.keyword,$0.country,String($0.score),$0.source,ISO8601DateFormatter().string(from:$0.date)] }), name: "popularity.csv")
                            }
                            Spacer()
                            Text("\(store.workspace.popularity.count) saved observations").font(.caption).foregroundColor(.secondary)
                        }
                        Text("CSV headers: keyword,country,popularity,source,observed_at (ISO 8601)").font(.caption.monospaced()).textSelection(.enabled)
                    }.padding(7)
                }
                GroupBox("MCP • local read-only tools") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Compatible local MCP clients can launch the included stdio server. The server searches Apple and reads your stored watchlist/history; it never publishes or modifies Apple data. A cloud chat cannot reach this local executable automatically.").font(.caption).foregroundColor(.secondary)
                        Text(mcpConfig).font(.system(.caption, design: .monospaced)).textSelection(.enabled).padding(8).frame(maxWidth: .infinity, alignment: .leading).background(Color(NSColor.textBackgroundColor)).cornerRadius(6)
                        Button("Copy Codex configuration") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(mcpConfig, forType: .string) }
                    }.padding(7)
                }
                GroupBox("Local workspace") {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(Workspace.url.path).font(.caption.monospaced()).textSelection(.enabled)
                        Button("Reveal workspace in Finder") { NSWorkspace.shared.selectFile(Workspace.url.path, inFileViewerRootedAtPath: Workspace.url.deletingLastPathComponent().path) }
                        Text("No analytics or third-party tracking. Apple requests are sent directly from your Mac. Optional Apple Ads credentials use macOS Keychain, not the workspace or exports. Back up the workspace while the app is closed.").font(.caption).foregroundColor(.secondary)
                    }.padding(7)
                }
                GroupBox("Version 0.2 limitations") {
                    Text("App Store Connect private metadata, paid campaign analytics, and automatic scheduled refresh are not implemented. Optional Apple Ads insights require eligible API credentials. Verified web continuation IDs can extend the sample where Apple exposes them. Native web results may fail; the app clearly labels its catalog-search fallback. Reviews and pricing are public samples.").font(.caption).foregroundColor(.secondary).padding(7)
                }
            }.padding(22)
        }
    }
}
