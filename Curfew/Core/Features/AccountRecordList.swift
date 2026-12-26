import CurfewProtocols
import Foundation

/// The encrypted records of an account, as `GET /sync/records` lists them.
///
/// A newer Curfew app on another device can add a kind of record that this version doesn't
/// know. Such a record is left out, so this Mac keeps reading the kinds it does know. A record
/// of a known kind that is malformed still fails the whole list.
nonisolated struct AccountRecordList: Decodable {
    let records: [CurfewProtocols.EncryptedRecord]

    init(from decoder: any Decoder) throws {
        self.records = try decoder.singleValueContainer().decode([AccountRecordEntry].self)
            .compactMap(\.record)
    }
}

private nonisolated struct AccountRecordEntry: Decodable {
    let record: CurfewProtocols.EncryptedRecord?

    private enum CodingKeys: String, CodingKey {
        case namespace
    }

    init(from decoder: any Decoder) throws {
        let kind = try decoder.container(keyedBy: CodingKeys.self)
            .decode(String.self, forKey: .namespace)
        guard CurfewProtocols.EncryptedRecordNamespace(rawValue: kind) != nil else {
            self.record = nil
            return
        }
        self.record = try CurfewProtocols.EncryptedRecord(from: decoder)
    }
}
