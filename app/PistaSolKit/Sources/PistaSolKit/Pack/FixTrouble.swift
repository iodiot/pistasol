import CloudKit

/// Why a fix could not be sent.
public enum FixTrouble: Sendable, Equatable {
    /// No Apple Account on the phone, or iCloud is off.
    case signedOut
    case offline
    case other

    /// Nil when the fix had arrived after all, and this was a second try.
    public init?(_ error: any Error) {
        switch (error as? CKError)?.code {
        case .serverRecordChanged: return nil
        case .notAuthenticated, .accountTemporarilyUnavailable: self = .signedOut
        case .networkUnavailable, .networkFailure: self = .offline
        default: self = .other
        }
    }

    /// What will keep the phone from sending one, as far as its account tells.
    public init?(_ status: CKAccountStatus) {
        switch status {
        case .noAccount, .restricted, .temporarilyUnavailable: self = .signedOut
        default: return nil
        }
    }
}
