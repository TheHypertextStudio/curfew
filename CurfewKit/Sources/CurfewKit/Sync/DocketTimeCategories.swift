import Foundation

/// The personal categories available when selecting a time-goal filter.
public struct DocketTimeCategories: Decodable, Equatable, Sendable {
    public struct Category: Decodable, Equatable, Identifiable, Sendable {
        public let id: String
        public let name: String
        public let parentID: String?
        public let archived: Bool

        private enum CodingKeys: String, CodingKey {
            case id, name, archived
            case parentID = "parentId"
        }
    }

    public enum ValidationError: Error {
        case invalidCategories
    }

    public let categories: [Category]
    public let truncated: Bool

    public static func decode(_ data: Data) throws -> DocketTimeCategories {
        let result = try JSONDecoder().decode(Self.self, from: data)
        guard result.categories.count <= 500,
              Set(result.categories.map(\.id)).count == result.categories.count,
              result.categories.allSatisfy({ category in
                  !category.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      !category.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                      (category.parentID.map { !$0.isEmpty } ?? true)
              })
        else { throw ValidationError.invalidCategories }
        return result
    }
}
