import Foundation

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
        print("All core tests passed.")
    }
}
