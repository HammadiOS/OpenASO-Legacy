import Foundation
import CryptoKit

@main struct CoreTests {
    static func require(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() { FileHandle.standardError.write(Data(("FAIL: " + message + "\n").utf8)); exit(1) }
    }
    static func main() throws {
        let fixture = """
        <html><script id="serialized-server-data">{"data":[{"intent":{"$kind":"SearchResultsPageIntent","term":"pdf converter","storefront":"us","platform":"mac"},"data":{"$kind":"SearchResultsPage","shelves":[{"id":"SearchResults.shelfId","$kind":"Shelf","contentType":"searchResult","items":[{"$kind":"AppSearchResult","resultType":"ad","lockup":{"adamId":"999","title":"Ad"}},{"$kind":"AppSearchResult","resultType":"content","lockup":{"adamId":"10","title":"PDF Converter","ratingCount":"2.7k","rating":4.7}},{"$kind":"AppSearchResult","resultType":"content","lockup":{"adamId":20,"title":"Convert Documents","ratingCount":"3,000"}},{"$kind":"AppSearchResult","resultType":"content","lockup":{"adamId":"30","title":"PDF Toolkit","ratingCount":10}}]}]}}]}</script></html>
        """
        let apps = try AppleResearch.parseNative(Data(fixture.utf8), keyword: "pdf converter", country: "us", platform: .mac)
        require(apps.map(\.id) == [10,20,30], "Native results exclude ads and retain organic order")
        require(apps[0].userRatingCount == 2700, "Rounded rating count parsed")
        require(apps[1].userRatingCount == 3000, "Grouped rating count parsed")
        require(Competition.calculate(keyword: "pdf converter", apps: apps, native: true) != nil, "Native competition calculated")
        require(Competition.calculate(keyword: "pdf converter", apps: apps, native: false) == nil, "Fallback does not receive difficulty")
        require(Competition.calculate(keyword: "pdf converter", apps: Array(apps.prefix(2)), native:true) == nil, "Too little evidence is unknown")
        do { _ = try AppleResearch.parseNative(Data(fixture.utf8), keyword: "other",country:"us",platform:.mac); require(false,"Intent must match") } catch {}
        let snap = SearchSnapshot(keyword:"pdf converter",country:"us",platform:.mac,source:.nativePage,apps:apps)
        require(snap.position(20) == 2, "Rank positions")
        let draft = MetadataDraft(title:"PDF Converter", subtitle:"Quick converter", keywords:"compress, pdf")
        require(draft.violations.count >= 2,"Duplicate and comma spacing warnings")
        require(draft.coverage("pdf compress") == "All words covered", "Coverage combines fields")
        let csv = CSV.encode([["keyword","label"],["pdf","a,b"],["quote","a\"b"],["formula","=1+1"]])
        let rows = CSV.parse(csv)
        require(rows.count == 4, "CSV row count")
        require(rows[1][1] == "a,b" && rows[2][1] == "a\"b", "CSV quoting")
        require(rows[3][1] == "'=1+1", "Spreadsheet formula guard")
        let decoded = try JSONDecoder().decode(SearchSnapshot.self, from: JSONEncoder().encode(snap))
        require(decoded.apps[0].id == 10,"Snapshot roundtrip")
        require(Platform.mac.entity == "macSoftware", "Mac query entity")
        require(Platform.ipad.entity == "iPadSoftware", "iPad query entity")
        let evidence = MarketEvidence(snap)
        require(evidence.medianRatings == 2700, "Median rating count")
        require(evidence.exactTitleMatches == 1, "Title phrase matching")
        require(evidence.smallRatingApps == 1, "Small review-count apps")
        let leads = Discovery.leads(seed:"pdf converter",apps:apps)
        require(leads.contains { $0.origin == "Untested feature hypothesis" }, "Hypotheses clearly classified")
        let critical = Review(id:"1",title:"Crashes",body:"Please fix crashes and subscription price",rating:1,author:"",date:"",version:"")
        let sample = CompetitorSample(app:apps[0],reviews:[critical])
        let themes = Gaps.themes([sample])
        require(themes.contains { $0.label == "Crashes and stability" && $0.criticalReviews == 1 }, "Review gaps per category")
        let paginated = """
        <html><script id="serialized-server-data">{"data":[{"intent":{"$kind":"SearchResultsPageIntent","term":"pdf converter","storefront":"us","platform":"mac"},"data":{"$kind":"SearchResultsPage","nextPage":{"results":[{"id":"10","type":"apps"},{"id":20,"type":"apps"},{"id":30,"type":"apps"},{"id":40,"type":"apps"}]}}}]}</script></html>
        """
        let ids = AppleResearch.continuationIDs(Data(paginated.utf8),keyword:"pdf converter",country:"us",platform:.mac,shown:[10,20,30])
        require(ids == [10,20,30,40],"Verified continuation order")
        let ambiguous = AppleResearch.continuationIDs(Data(paginated.utf8),keyword:"pdf converter",country:"us",platform:.mac,shown:[20,10])
        require(ambiguous == nil, "Ambiguous pagination rejected")
        var config = AdsConfig(clientID:"test-client",teamID:"test-team",keyID:"test-key",accountID:"1")
        let signingKey = P256.Signing.PrivateKey()
        config.privateKey = signingKey.rawRepresentation
        let jwt = try config.secret(now:Date(timeIntervalSince1970:1_700_000_000))
        let pieces = jwt.split(separator:".")
        require(pieces.count == 3,"JWT sections")
        var b64 = String(pieces[2]).replacingOccurrences(of:"-",with:"+").replacingOccurrences(of:"_",with:"/")
        while b64.count % 4 != 0 { b64 += "=" }
        let sig = try P256.Signing.ECDSASignature(rawRepresentation:Data(base64Encoded:b64)!)
        require(signingKey.publicKey.isValidSignature(sig,for:Data((String(pieces[0]) + "." + String(pieces[1])).utf8)), "JWT signature valid")
        let rowsAds: [[String:Any]] = [
            ["searchTerm":"pdf converter","countryOrRegion":"US","week":"2026-12-20","searchPopularity1to100":48],
            ["searchTerm":"pdf converter","countryOrRegion":"US","week":"2026-12-20","searchPopularity1to100":48],
            ["searchTerm":"missing","countryOrRegion":"US","week":"2026-12-20","searchPopularityInGenre":90],
            ["searchTerm":"wrong market","countryOrRegion":"GB","week":"2026-12-20","searchPopularity1to100":99],
            ["searchTerm":"conflict","countryOrRegion":"US","week":"2026-12-20","searchPopularity1to100":20],
            ["searchTerm":"conflict","countryOrRegion":"US","week":"2026-12-20","searchPopularity1to100":30]
        ]
        let popularity = AdsAPI.parseRows(rowsAds,terms:["pdf converter","missing","wrong market","conflict"],country:"us")
        require(popularity.count == 1 && popularity[0].score == 48,"Ads global index deduplicates; rejects unknown, mismatch, conflicts")
        let form = String(data:AdsAPI.form(["a":"one+two&three"]),encoding:.utf8)
        require(form == "a=one%2Btwo%26three","OAuth percent encoding")
        print("All core tests passed.")
    }
}
