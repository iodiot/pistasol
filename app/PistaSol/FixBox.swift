import CloudKit
import Foundation
import PistaSolKit

/// Where the corrections go: the app's public database in iCloud. Anyone signed in to iCloud may put one in; only the
/// developer may read them.
enum FixBox {
    private static let container = "iCloud.io.github.iodiot.pistasol"
    private static let recordType = "Fix"

    /// Whether the phone's iCloud account lets one be sent; yes, when there is no telling.
    static func canSend() async -> Bool {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "PSFakeSend") != nil { return true }
        #endif
        guard let status = try? await CKContainer(identifier: container).accountStatus() else { return true }
        return FixTrouble(status) == nil
    }

    /// What is said about one court, and maybe its club.
    struct Letter: Sendable {
        /// Stays the same when the letter is sent again, so that it never arrives twice.
        var id: String
        var report: String, summary: String, city: String, court: String
    }

    /// Sends them all together. Throws when any did not arrive; those that did are known by their names next time.
    static func send(_ letters: [Letter]) async throws {
        #if DEBUG
        // -PSFakeSend YES: as if it was sent, for a simulator without iCloud; fail: as if there was no connection
        if UserDefaults.standard.string(forKey: "PSFakeSend") == "fail" { throw CKError(.networkUnavailable) }
        if UserDefaults.standard.bool(forKey: "PSFakeSend") { try await Task.sleep(for: .seconds(1)); return }
        #endif
        let records = letters.map { letter in
            let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: letter.id))
            record["report"] = letter.report
            record["summary"] = letter.summary
            record["city"] = letter.city
            record["court"] = letter.court
            return record
        }
        let settings = CKOperation.Configuration()
        settings.qualityOfService = .userInitiated
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 30
        let results = try await CKContainer(identifier: container).publicCloudDatabase.configuredWith(configuration: settings) {
            try await $0.modifyRecords(saving: records, deleting: [], savePolicy: .ifServerRecordUnchanged, atomically: false).saveResults
        }
        for case .failure(let error) in results.values where FixTrouble(error) != nil { throw error }
    }

    /// The phone's model, as "iPhone18,2".
    static var device: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
