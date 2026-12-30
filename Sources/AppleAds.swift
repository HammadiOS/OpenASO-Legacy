import Foundation
import CryptoKit
import Security

struct AdsConfig: Codable {
    var clientID = ""
    var teamID = ""
    var keyID = ""
    var accountID = ""
    var privateKey: Data?
    var ready: Bool { !key(clientID).isEmpty && !key(teamID).isEmpty && !key(keyID).isEmpty && privateKey != nil }
    var accountReady: Bool { (Int64(accountID) ?? 0) > 0 }
    var publicPEM: String? {
        guard let raw = privateKey, let signed = try? P256.Signing.PrivateKey(rawRepresentation:raw) else { return nil }
        return signed.publicKey.pemRepresentation
    }
    func secret(now: Date = Date()) throws -> String {
        guard ready, let raw = privateKey else { throw ResearchError.response("Enter API identifiers and create/import a private key.") }
        let privateSigner = try P256.Signing.PrivateKey(rawRepresentation:raw)
        let iat = Int(now.timeIntervalSince1970)
        let header: [String:Any] = ["alg":"ES256","kid":keyID.trimmingCharacters(in:.whitespacesAndNewlines)]
        let payload: [String:Any] = ["iss":teamID.trimmingCharacters(in:.whitespacesAndNewlines),"sub":clientID.trimmingCharacters(in:.whitespacesAndNewlines),"aud":"https://appleid.apple.com","iat":iat,"exp":iat+3600]
        let signing = try AdsAPI.base64url(JSONSerialization.data(withJSONObject:header,options:.sortedKeys)) + "." + AdsAPI.base64url(JSONSerialization.data(withJSONObject:payload,options:.sortedKeys))
        let signature = try privateSigner.signature(for:Data(signing.utf8)).rawRepresentation
        return signing + "." + AdsAPI.base64url(signature)
    }
}

enum AdsKeychain {
    static let service = "com.openasolegacy.app.appleads"
    static let account = "read-only-api-credentials"
    static var query: [String:Any] { [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account] }
    static func read() throws -> AdsConfig? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary,&item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw ResearchError.response("Keychain access failed (\(status)). Credentials were not changed.") }
        return try JSONDecoder().decode(AdsConfig.self,from:data)
    }
    static func save(_ config: AdsConfig) throws {
        let data = try JSONEncoder().encode(config)
        var q = query
        let change: [String:Any] = [kSecValueData as String:data]
        let status = SecItemUpdate(q as CFDictionary,change as CFDictionary)
        if status == errSecItemNotFound {
            q[kSecValueData as String] = data
            let added = SecItemAdd(q as CFDictionary,nil)
            guard added == errSecSuccess else { throw ResearchError.response("Could not save credentials in Keychain (\(added)).") }
        } else if status != errSecSuccess { throw ResearchError.response("Could not update Keychain (\(status)).") }
    }
    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ResearchError.response("Could not remove credentials (\(status)).") }
    }
}

struct AdsAccount: Identifiable {
    var id: Int64
    var name: String
}

struct AdsPopularityResponse {
    var observations: [Popularity]
    var requested: [String]
    var partial: Bool
    var missing: [String] {
        let returned = Set(observations.map { key($0.keyword) })
        return requested.filter { !returned.contains(key($0)) }
    }
}

final class AdsNoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum AdsAPI {
    static func base64url(_ data: Data) -> String { data.base64EncodedString().replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"") }
    static func form(_ values: [String:String]) -> Data {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._~"))
        return Data(values.sorted { $0.key < $1.key }.map { name,value in
            (name.addingPercentEncoding(withAllowedCharacters:allowed) ?? "") + "=" + (value.addingPercentEncoding(withAllowedCharacters:allowed) ?? "")
        }.joined(separator:"&").utf8)
    }
    static func response(_ request: URLRequest) async throws -> [String:Any] {
        let session = URLSession(configuration:.ephemeral,delegate:AdsNoRedirects(),delegateQueue:nil)
        defer { session.finishTasksAndInvalidate() }
        let (bytes, response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw ResearchError.response("Apple Ads returned an invalid response.") }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 { throw ResearchError.response("Apple Ads authorization failed (HTTP \(http.statusCode)). Check API settings, key and ad-account role; an eligible account is required.") }
            if http.statusCode == 429 { throw ResearchError.response("Apple Ads rate limit. Wait before trying again.") }
            throw ResearchError.response("Apple Ads returned HTTP \(http.statusCode). No demand values were fabricated.")
        }
        guard bytes.count < 10_000_000, let result = try JSONSerialization.jsonObject(with:bytes) as? [String:Any] else { throw ResearchError.response("Apple Ads response could not be decoded.") }
        if let error = result["error"], !(error is NSNull) { throw ResearchError.response("Apple Ads returned an API error. Check credentials and account eligibility.") }
        return result
    }
    static func token(_ config: AdsConfig) async throws -> String {
        var req = URLRequest(url:URL(string:"https://appleid.apple.com/auth/oauth2/token")!,timeoutInterval:25)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
        req.httpBody = try form(["grant_type":"client_credentials","client_id":config.clientID.trimmingCharacters(in:.whitespacesAndNewlines),"client_secret":config.secret(),"scope":"searchadsorg"])
        let json = try await response(req)
        guard let token = json["access_token"] as? String, !token.isEmpty else { throw ResearchError.response("Apple did not return an access token.") }
        return token
    }
    static func request(path: String, token: String, account: String? = nil, body: [String:Any]? = nil) async throws -> [String:Any] {
        // Only the read-only ACL and insights routes are exposed by this app.
        guard path == "/v1/acls" || path == "/v1/insights/apps/search-term-popularity/query" else { throw ResearchError.response("This app only permits read-only Ads queries.") }
        var req = URLRequest(url:URL(string:"https://api.ads.apple.com" + path)!,timeoutInterval:30)
        req.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        req.setValue("application/json",forHTTPHeaderField:"Accept")
        if let account, let id = Int64(account), id > 0 { req.setValue("adAccountId=\(id)",forHTTPHeaderField:"X-AP-Context") }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:body)
        }
        return try await response(req)
    }
    static func verify(_ config: AdsConfig) async throws -> [AdsAccount] {
        let token = try await token(config)
        let response = try await request(path:"/v1/acls",token:token)
        let result = response["result"] as? [String:Any]
        let acls = result?["acls"] as? [[String:Any]] ?? []
        var seen = Set<Int64>()
        let accounts = acls.compactMap { row -> AdsAccount? in
            guard let item = row["adAccount"] as? [String:Any], let id = AppleResearch.number(item["id"]), id > 0, seen.insert(id).inserted else { return nil }
            return AdsAccount(id:id,name:item["name"] as? String ?? "Ad account \(id)")
        }
        guard !accounts.isEmpty else { throw ResearchError.response("Your OAuth key is accepted, but no eligible ad accounts were returned. Check the Apple Ads account role.") }
        return accounts
    }

    static func weekRange(now: Date = Date(), count: Int = 4) -> (String,String) {
        var calendar = Calendar(identifier:.gregorian); calendar.timeZone = TimeZone(secondsFromGMT:0)!; calendar.firstWeekday = 1
        let sunday = calendar.dateInterval(of:.weekOfYear,for:now)?.start ?? now
        let start = calendar.date(byAdding:.day,value:-7 * min(12,max(1,count)),to:sunday) ?? sunday
        let end = calendar.date(byAdding:.day,value:-1,to:sunday) ?? sunday
        let format = DateFormatter(); format.locale = Locale(identifier:"en_US_POSIX"); format.timeZone = calendar.timeZone; format.dateFormat = "yyyy-MM-dd"
        return (format.string(from:start),format.string(from:end))
    }
    static func popularityBody(terms: [String], country: String, range: (String,String), offset: Int) -> [String:Any] {
        ["filters":[["field":"countryOrRegion","operator":"EQUALS","value":country.uppercased()],["field":"searchTerm","operator":"IN","value":terms]],
         "timeRange":["start":range.0,"end":range.1,"timeZone":"UTC","granularity":"WEEKLY_SUN_SAT"],
         "pagination":["offset":offset,"pageSize":1000]]
    }

    static func parseRows(_ rows: [[String:Any]], terms: [String], country: String) -> [Popularity] {
        let names = Set(terms.map(key))
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT:0); formatter.dateFormat = "yyyy-MM-dd"
        var groups: [String:[Popularity]] = [:]
        for row in rows {
            guard let raw = row["searchTerm"] as? String, names.contains(key(raw)),
                  let code = row["countryOrRegion"] as? String, key(code) == key(country),
                  let week = row["week"] as? String, let date = formatter.date(from:week),
                  let score = AppleResearch.number(row["searchPopularity1to100"]), (1...100).contains(score) else { continue }
            let observation = Popularity(keyword:raw,country:key(country),score:Int(score),source:"Apple Ads global popularity • week \(week)",date:date)
            groups["\(key(raw))|\(week)",default:[]].append(observation)
        }
        // This is the global field repeated across genres. Do not average
        // conflicting rows or mistake within-genre popularity for global demand.
        return groups.values.compactMap { values -> Popularity? in
            guard let first = values.first, Set(values.map(\.score)).count == 1 else { return nil }
            return first
        }.sorted { a,b in key(a.keyword) == key(b.keyword) ? a.date > b.date : key(a.keyword) < key(b.keyword) }
    }

    static func popularity(_ config: AdsConfig, terms raw: [String], country: String, weeks: Int = 4) async throws -> AdsPopularityResponse {
        guard config.ready, config.accountReady else { throw ResearchError.response("Verify credentials and select an ad account first.") }
        let terms = Array(unique(raw).filter { $0.count <= 120 }.prefix(30))
        guard !terms.isEmpty else { throw ResearchError.invalidInput }
        try AppleResearch.validate(keyword:"popularity",country:key(country))
        let token = try await token(config)
        let range = weekRange(count:weeks)
        var rows: [[String:Any]] = []
        var offset = 0
        var partial = false
        for page in 0..<3 {
            try Task.checkCancellation()
            let body = popularityBody(terms:terms,country:country,range:range,offset:offset)
            let response = try await request(path:"/v1/insights/apps/search-term-popularity/query",token:token,account:config.accountID,body:body)
            guard let result = response["result"] as? [String:Any], let batch = result["rows"] as? [[String:Any]] else { throw ResearchError.response("Apple Ads did not return the expected popularity rows.") }
            rows += batch
            offset += batch.count
            let pagination = response["pagination"] as? [String:Any]
            let total = AppleResearch.number(pagination?["totalCount"])
            if batch.isEmpty || (total.map { Int64(offset) >= $0 } ?? (batch.count < 1000)) { break }
            if page == 2 { partial = true }
        }
        return AdsPopularityResponse(observations:parseRows(rows,terms:terms,country:country),requested:terms,partial:partial)
    }
}
