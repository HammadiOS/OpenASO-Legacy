import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers

struct AdsView: View {
    @EnvironmentObject var store: Store
    @State private var config = AdsConfig()
    @State private var accounts: [AdsAccount] = []
    @State private var terms = "pdf compressor\nclipboard manager\nimage converter"
    @State private var country = "us"
    @State private var weeks = 4
    @State private var response: AdsPopularityResponse?
    @State private var status: String?
    @State private var error: String?
    @State private var busy = false
    @State private var task: Task<Void,Never>?
    @State private var clearConfirmation = false
    @State private var didLoad = false

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:14) {
                PageHeader(title:"Apple Ads Popularity",subtitle:"Optional read-only demand evidence from Apple's official API.")
                HStack {
                    Image(systemName:"lock.shield").font(.title2).foregroundColor(.teal)
                    VStack(alignment:.leading,spacing:4) {
                        Text("No spending operations").font(.headline)
                        Text("Only account verification and search-term insights are implemented. API eligibility depends on your Apple Ads account. You can use all other tools without connecting an account.").font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    Link("Apple setup",destination:URL(string:"https://developer.apple.com/documentation/apple-ads-platform-api/implementing-oauth-for-the-apple-ads-platform-api")!)
                }.padding(12).background(Color(NSColor.controlBackgroundColor)).cornerRadius(8)
                connectionPanel
                if let status { Label(status,systemImage:"checkmark.circle").font(.caption).foregroundColor(.green) }
                if let error { ErrorStrip(text:error) }
                queryPanel
                if let response { resultPanel(response) }
            }.padding(22)
        }.onAppear { load() }.onDisappear { task?.cancel() }
          .confirmationDialog("Remove saved Apple Ads credentials from this Mac?",isPresented:$clearConfirmation) {
            Button("Remove credentials",role:.destructive) {
                do { try AdsKeychain.clear(); config = AdsConfig(); accounts = []; status = "Local credentials removed."; response = nil; error = nil }
                catch { self.error = error.localizedDescription }
            }
            Button("Cancel",role:.cancel) { }
        }
    }
    var connectionPanel: some View {
        GroupBox("1. Connect your existing Apple Ads API account") {
            VStack(alignment:.leading,spacing:9) {
                Text("Create a local EC key (or import your existing key). Upload ONLY the public key in Apple Ads → Account Settings → API. Then enter the returned client, team and key IDs. Private credentials never go into your research CSVs or GitHub.").font(.caption).foregroundColor(.secondary)
                HStack {
                    Button("Generate local key") {
                        config.privateKey = P256.Signing.PrivateKey().rawRepresentation
                        status = "Key generated in memory. Save to Keychain before closing this page."; error = nil
                    }.disabled(busy || config.privateKey != nil)
                    Button("Import private PEM") { importPEM() }.disabled(busy || config.privateKey != nil)
                    Button("Copy public key") {
                        guard let pem = config.publicPEM else { return }
                        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(pem,forType:.string)
                        status = "Public key copied. Never upload the private key."
                    }.disabled(config.publicPEM == nil)
                    Spacer()
                    if config.privateKey != nil { Label("Private key available",systemImage:"key.fill").font(.caption).foregroundColor(.teal) }
                }
                TextField("Client ID (SEARCHADS.…)",text:$config.clientID)
                TextField("Team ID (SEARCHADS.…)",text:$config.teamID)
                TextField("Key ID",text:$config.keyID)
                if !accounts.isEmpty {
                    Picker("Ad account",selection:$config.accountID) {
                        ForEach(accounts) { a in Text(a.name + " · " + String(a.id)).tag(String(a.id)) }
                    }
                } else {
                    TextField("Ad account ID (or use Verify & find accounts)",text:$config.accountID)
                }
                HStack {
                    Button("Save locally to Keychain") { save() }.disabled(busy || config.privateKey == nil)
                    Button("Verify & find accounts") { verify() }.buttonStyle(.borderedProminent).disabled(busy || !config.ready)
                    Spacer()
                    Button("Remove credentials",role:.destructive) { clearConfirmation = true }.disabled(busy || config.privateKey == nil)
                }
                Text("Verification is a read-only request. If your account is not eligible, do not start a paid campaign or add a payment method just to use this tool. CSV import remains available.").font(.caption2).foregroundColor(.secondary)
            }.padding(7).textFieldStyle(.roundedBorder).disabled(busy)
        }
    }
    var queryPanel: some View {
        GroupBox("2. Fetch market popularity") {
            VStack(alignment:.leading,spacing:9) {
                Text("Enter up to 30 keywords, one per line. Apple returns weekly relative popularity for eligible terms (not exact monthly volume or Mac-specific demand).").font(.caption).foregroundColor(.secondary)
                TextEditor(text:$terms).font(.system(.caption,design:.monospaced)).frame(height:85).overlay(RoundedRectangle(cornerRadius:5).stroke(Color.secondary.opacity(0.2)))
                HStack {
                    Picker("Storefront",selection:$country) { ForEach(AppleResearch.countries,id:\.self) { c in Text(c.uppercased()).tag(c) } }.frame(width:150)
                    Picker("Weeks",selection:$weeks) { ForEach([1,4,8,12],id:\.self) { Text(String($0)).tag($0) } }.frame(width:130)
                    Spacer()
                    if busy { ProgressView().controlSize(.small); Button("Stop") { task?.cancel() } }
                    Button("Fetch & save popularity") { fetch() }.buttonStyle(.borderedProminent).disabled(busy || !config.ready || !config.accountReady || key(terms).isEmpty)
                }
            }.padding(7)
        }
    }
    func resultPanel(_ response: AdsPopularityResponse) -> some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Text("Weekly observations").font(.headline)
                Spacer()
                Button("Export CSV") { export(response) }.disabled(response.observations.isEmpty)
            }
            Text("\(response.observations.count) observations · \(response.missing.count) keywords without eligible rows" + (response.partial ? " · Partial API pagination" : "")).font(.caption).foregroundColor(.secondary)
            ForEach(response.observations) { p in
                HStack {
                    Text(p.keyword).font(.caption.weight(.medium)).frame(maxWidth:.infinity,alignment:.leading)
                    Text(p.country.uppercased()).font(.caption)
                    Text(p.date.formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundColor(.secondary)
                    Text("\(p.score)/100").font(.headline).foregroundColor(.teal).frame(width:80,alignment:.trailing)
                }
                Divider()
            }
            if !response.missing.isEmpty { Text("Unknown: " + response.missing.joined(separator:", ")).font(.caption).foregroundColor(.secondary) }
        }
    }
    func load() {
        guard !didLoad else { return }; didLoad = true
        do { if let saved = try AdsKeychain.read() { config = saved } }
        catch { self.error = error.localizedDescription }
    }
    func importPEM() {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let pem = try String(contentsOf:url,encoding:.utf8)
            let privateKey = try P256.Signing.PrivateKey(pemRepresentation:pem)
            config.privateKey = privateKey.rawRepresentation
            status = "Private key imported in memory; save to Keychain."; error = nil
        } catch { self.error = "Unable to import a P-256 PEM private key. No credentials were changed." }
    }
    func save() {
        do { try AdsKeychain.save(config); status = "Credentials saved locally to macOS Keychain."; error = nil }
        catch { self.error = error.localizedDescription }
    }
    func verify() {
        let local = config; busy = true; error = nil; status = nil
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let returned = try await AdsAPI.verify(local)
                try Task.checkCancellation()
                accounts = returned
                if !returned.contains(where:{ String($0.id) == config.accountID }) { config.accountID = String(returned[0].id) }
                status = "Verified. Select an account and save locally if desired."
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    func fetch() {
        let local = config, raw = terms.components(separatedBy:.newlines), market = country, count = weeks
        busy = true; error = nil; response = nil; status = nil
        task = Task { @MainActor in
            defer { busy = false }
            do {
                let result = try await AdsAPI.popularity(local,terms:raw,country:market,weeks:count)
                try Task.checkCancellation(); response = result; store.mergePopularity(result.observations)
                status = result.observations.isEmpty ? "No eligible global popularity rows. Missing is unknown." : "Popularity observations saved for other research screens."
            } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    func export(_ response: AdsPopularityResponse) {
        let rows = response.observations.map { [$0.keyword,$0.country,String($0.score),$0.source,ISO8601DateFormatter().string(from:$0.date)] }
        store.export(CSV.encode([["keyword","country","popularity","source","observed_at"]] + rows),name:"apple-ads-popularity.csv")
    }
}
