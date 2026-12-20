import Foundation

/// What the row under the Apple Music token field says about the token check
/// (`AppleMusicTokenCheck`), which `AppController` runs and publishes.
///
/// Users who pasted a `media-user-token` had no way to tell whether Apple
/// Music accepted it (issue #223). The app target words each status, keeping
/// "Apple Music lyrics" in every one: the token turns on Apple Music lyrics
/// and nothing else, not the MusicKit name recovery beside it.
public enum AppleMusicTokenStatus: Hashable, Sendable {
    /// No token is entered.
    case noToken
    /// Apple Music is being asked about the token.
    case checking
    /// Apple Music accepted the token; `regionName` names the account's
    /// storefront in the user's language.
    case valid(regionName: String)
    /// Apple Music refused the token.
    case rejected
    /// Apple Music could not be asked; `reason` is for the tooltip.
    case couldNotCheck(reason: String)

    /// The status for `check`, with regions named in `locale`'s language.
    public init(_ check: AppleMusicTokenCheck, locale: Locale = .current) {
        switch check {
        case .noToken:
            self = .noToken
        case .checking:
            self = .checking
        case .finished(.authorized(let storefront)):
            self = .valid(regionName: AppleMusicTokenCheck.regionName(forStorefront: storefront, locale: locale))
        case .finished(.denied):
            self = .rejected
        case .finished(.couldNotDetermine(let reason)):
            self = .couldNotCheck(reason: reason)
        }
    }

    /// Whether the row offers "Check Again": once a check has finished, since
    /// a token can expire, or start to work, while the app runs.
    public var offersCheckAgain: Bool {
        switch self {
        case .noToken, .checking:
            false
        case .valid, .rejected, .couldNotCheck:
            true
        }
    }
}
