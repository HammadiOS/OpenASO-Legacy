import Foundation

// Minimal newline-delimited MCP JSON-RPC transport. Only read-only functions
// are advertised. Do not emit diagnostic text to stdout.
enum MCP {
    static let tools: [[String:Any]] = [
        tool("search_app_store_apps", "Search a bounded public App Store sample; returns ranking provenance, app metadata, and native-only competition estimate.", ["keyword":["type":"string"],"country":["type":"string"],"platform":["type":"string","enum":["mac","iphone","ipad"]],"limit":["type":"integer","minimum":1,"maximum":50]], ["keyword"]),
        tool("list_watches", "Read locally tracked keyword and app watches.", [:], []),
        tool("list_search_history", "Read up to 25 stored searches, including their ranking source and observation time.", ["keyword":["type":"string"],"limit":["type":"integer","minimum":1,"maximum":25]], []),
        tool("get_app_details", "Fetch public catalog metadata by numeric App Store ID for a specified storefront and platform.", ["app_id":["type":"integer"],"country":["type":"string"],"platform":["type":"string","enum":["mac","iphone","ipad"]]], ["app_id"]),
        tool("get_recent_reviews", "Fetch a bounded recent public review sample for an app and country.", ["app_id":["type":"integer"],"country":["type":"string"]], ["app_id"]),
        tool("get_keyword_popularity", "Read saved user-entered or imported popularity evidence, not live Apple Ads data.", ["keyword":["type":"string"],"country":["type":"string"]], ["keyword"]),
        tool("suggest_keywords", "Derive related keyword leads from public search-result metadata; no demand claim.", ["keyword":["type":"string"],"country":["type":"string"],"platform":["type":"string","enum":["mac","iphone","ipad"]]], ["keyword"]),
    ]

    static func tool(_ name: String, _ description: String, _ properties: [String:Any], _ required: [String]) -> [String:Any] {
        ["name":name,"description":description,"inputSchema":["type":"object","properties":properties,"required":required],
         "annotations":["readOnlyHint":true,"destructiveHint":false,"openWorldHint":true]]
    }
    static func json<T: Encodable>(_ value: T) throws -> Any {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        return try JSONSerialization.jsonObject(with: encoder.encode(value), options: .fragmentsAllowed)
    }
    static func snapshotJSON(_ s: SearchSnapshot) throws -> Any {
        var response = try json(s) as? [String:Any] ?? [:]
        if let c = s.competition { response["competition_estimate"] = try json(c) }
        else { response["competition_estimate"] = NSNull() }
        return response
    }
    static func call(_ name: String, _ args: [String:Any]) async throws -> Any {
        let term = args["keyword"] as? String ?? ""
        let country = (args["country"] as? String ?? "us").lowercased()
        guard let platform = Platform(rawValue: (args["platform"] as? String ?? "mac").lowercased()) else {
            throw ResearchError.response("Unsupported platform. Use mac, iphone, or ipad.")
        }
        switch name {
        case "search_app_store_apps":
            return try snapshotJSON(await AppleResearch.search(keyword: term,country: country,platform: platform,limit: args["limit"] as? Int ?? 20))
        case "list_watches": return try json(Workspace.read().watches)
        case "list_search_history":
            let limit = min(25,max(1,args["limit"] as? Int ?? 10))
            let items = try Workspace.read().history.filter { term.isEmpty || key($0.keyword) == key(term) }.prefix(limit)
            return try items.map { try snapshotJSON($0) }
        case "get_app_details":
            try AppleResearch.validate(keyword:"lookup",country:country)
            guard let id = AppleResearch.number(args["app_id"]), id > 0 else { throw ResearchError.response("Positive app_id required.") }
            return try json(await AppleResearch.lookup(id:id,country:country,platform:platform))
        case "get_recent_reviews":
            guard let id = AppleResearch.number(args["app_id"]), id > 0 else { throw ResearchError.response("Positive app_id required.") }
            return try json(await AppleResearch.reviews(appID:id,country:country))
        case "get_keyword_popularity":
            try AppleResearch.validate(keyword:term,country:country)
            return try json(Workspace.read().demand(keyword:term,country:country))
        case "suggest_keywords":
            let s = try await AppleResearch.search(keyword:term,country:country,platform:platform,limit:20)
            return ["keyword":term,"country":country,"platform":platform.rawValue,"source":s.source.rawValue,"suggestions":suggestions(seed:term,apps:s.apps),"note":"Metadata-derived leads; popularity unknown. Check relevance and brand terms before targeting."]
        default: throw ResearchError.response("Unknown tool: " + name)
        }
    }
    static func write(_ value: [String:Any]) {
        if let bytes = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), let line = String(data: bytes, encoding: .utf8) {
            FileHandle.standardOutput.write(Data((line + "\n").utf8))
        }
    }
    static func run() async {
        while let line = readLine() {
            if line.isEmpty { continue }
            guard let data = line.data(using: .utf8), let request = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any] else {
                write(["jsonrpc":"2.0","id":NSNull(),"error":["code":-32700,"message":"Parse error"]]); continue
            }
            guard let id = request["id"] else { continue }
            let params = request["params"] as? [String:Any] ?? [:]
            let method = request["method"] as? String ?? ""
            var response: [String:Any] = ["jsonrpc":"2.0","id":id]
            switch method {
            case "initialize":
                let requested = params["protocolVersion"] as? String ?? ""
                let supported = ["2024-11-05","2025-03-26","2025-06-18","2025-11-25"]
                response["result"] = ["protocolVersion":supported.contains(requested) ? requested : "2025-06-18","capabilities":["tools":["listChanged":false]],"serverInfo":["name":"openaso-legacy","version":"0.1.0"]]
            case "ping": response["result"] = [:] as [String:Any]
            case "tools/list": response["result"] = ["tools":tools]
            case "tools/call":
                do {
                    let result = try await call(params["name"] as? String ?? "", params["arguments"] as? [String:Any] ?? [:])
                    let bytes = try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted,.sortedKeys,.fragmentsAllowed])
                    let text = String(data: bytes, encoding:.utf8) ?? "null"
                    response["result"] = ["content":[["type":"text","text":text]],"isError":false]
                } catch {
                    response["result"] = ["content":[["type":"text","text":error.localizedDescription]],"isError":true]
                }
            default: response["error"] = ["code":-32601,"message":"Method not found"]
            }
            write(response)
        }
    }
}
