import CurfewKit
import Foundation
import Testing

struct DocketTimeCategoriesTests {
    @Test("Category choices preserve hierarchy, archived state, and truncation")
    func decodesCategories() throws {
        // swiftlint:disable:next line_length
        let json = #"{"categories":[{"id":"parent","name":"Work","parentId":null,"archived":false},{"id":"child","name":"Design","parentId":"parent","archived":true}],"truncated":true}"#
        let result = try DocketTimeCategories.decode(Data(json.utf8))
        #expect(result.categories.count == 2)
        #expect(result.categories[1].parentID == "parent")
        #expect(result.categories[1].archived)
        #expect(result.truncated)
    }

    @Test("Duplicate and blank identifiers cannot become ambiguous choices")
    func rejectsAmbiguousCategories() {
        for json in [
            // swiftlint:disable:next line_length
            #"{"categories":[{"id":"a","name":"One","parentId":null,"archived":false},{"id":"a","name":"Two","parentId":null,"archived":false}],"truncated":false}"#,
            #"{"categories":[{"id":" ","name":"One","parentId":null,"archived":false}],"truncated":false}"#
        ] {
            #expect(throws: (any Error).self) {
                try DocketTimeCategories.decode(Data(json.utf8))
            }
        }
    }
}
