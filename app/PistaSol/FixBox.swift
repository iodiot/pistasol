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
        if UserDefaults.standard.bool(forKey: "PSFakeSend") { return true }
        #endif
        guard let status = try? await CKContainer(identifier: container).accountStatus() else { return true }
        return FixTrouble(status) == nil
    }

    /// `id` stays the same when one is sent again, so that it never arrives twice.
    static func send(id: String, report: String, summary: String, city: String, court: String) async throws {
        #if DEBUG
        // -PSFakeSend YES: as if it was sent, for a simulator without iCloud
        if UserDefaults.standard.bool(forKey: "PSFakeSend") { try await Task.sleep(for: .seconds(1)); return }
        #endif
        let record = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: id))
        record["report"] = report
        record["summary"] = summary
        record["city"] = city
        record["court"] = court
        let settings = CKOperation.Configuration()
        settings.qualityOfService = .userInitiated
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 30
        try await CKContainer(identifier: container).publicCloudDatabase.configuredWith(configuration: settings) {
            _ = try await $0.save(record)
        }
    }

    /// The phone's model, as "iPhone18,2".
    static var device: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] { return simulated }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
