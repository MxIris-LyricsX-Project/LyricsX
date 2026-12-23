import Dependencies
import Foundation
import LocalAuthentication
import LyricsFoundation
import OSToolbox
import Security

/// The tokens LyricsX signs in to lyrics sources with.
public enum LyricsSourceToken: CaseIterable, Sendable {
    /// Apple Music's `media-user-token`, copied from the cookies of
    /// `music.apple.com`.
    case appleMusicMediaUser
    /// Musixmatch's user token.
    case musixmatch

    fileprivate var keychainAccount: String {
        switch self {
        case .appleMusicMediaUser:
            return "apple-music-media-user-token"
        case .musixmatch:
            return "musixmatch-user-token"
        }
    }

    /// The preference the token sat in, in plain text, before it moved to
    /// the Keychain. Only read to move a token that is still there.
    fileprivate var legacyPreferenceKey: UserDefaults.DefaultsKey<String?> {
        switch self {
        case .appleMusicMediaUser:
            return .appleMusicMediaUserToken
        case .musixmatch:
            return .musixmatchToken
        }
    }
}

/// Keeps the lyrics sources' tokens in the Keychain. They used to sit in the
/// preferences, where any process of the user — LyricsX is not sandboxed —
/// and every backup could read them; the AI translation key was already in
/// the Keychain (`AILyricsTranslationCredentialStore`).
///
/// A token still in the preferences moves to the Keychain the first time it
/// is read, and leaves the preferences only once the Keychain holds it.
@Loggable(subsystem: "com.JH.LyricsX.LyricsSourceTokens", category: "LyricsSourceTokenStore")
public enum LyricsSourceTokenStore {
    private static let migrationLock = NSLock()

    static var service: String {
        @Dependency(\.lyricsAppConfiguration) var configuration
        return "\(configuration.bundleIdentifier).lyrics-source-tokens"
    }

    /// The token, or `nil` when there is none. Also `nil` when the Keychain
    /// would have to ask first — after the app's signature changed, say:
    /// tokens are read in the background, where an authentication sheet
    /// would come out of nowhere.
    public static func token(_ token: LyricsSourceToken) -> String? {
        if let storedToken = readToken(token) {
            return storedToken
        }
        return moveTokenFromPreferences(token)
    }

    /// Stores `value` as the token, or removes the token when `value` is
    /// empty. The preference it used to sit in goes too, so an old token
    /// cannot come back from there. Should the Keychain refuse, the token
    /// stays usable from the preferences until a later read moves it.
    public static func store(_ value: String, for token: LyricsSourceToken) {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if value.isEmpty {
                try removeToken(token)
            } else {
                try writeToken(value, for: token)
            }
            defaults.remove(token.legacyPreferenceKey)
        } catch {
            #log(.error, "Could not store a lyrics source token in the Keychain: \(String(describing: error), privacy: .public)")
            if value.isEmpty {
                defaults.remove(token.legacyPreferenceKey)
            } else {
                defaults[token.legacyPreferenceKey] = value
            }
        }
    }

    private static func moveTokenFromPreferences(_ token: LyricsSourceToken) -> String? {
        migrationLock.lock()
        defer { migrationLock.unlock() }
        guard let legacyToken = defaults[token.legacyPreferenceKey]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !legacyToken.isEmpty else {
            return nil
        }
        do {
            try writeToken(legacyToken, for: token)
            defaults.remove(token.legacyPreferenceKey)
        } catch {
            // The token stays in the preferences and works from there until
            // a later read manages the move.
            #log(.error, "Could not move a lyrics source token to the Keychain: \(String(describing: error), privacy: .public)")
        }
        return legacyToken
    }

    private static func readToken(_ token: LyricsSourceToken) -> String? {
        let authenticationContext = LAContext()
        authenticationContext.interactionNotAllowed = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: token.keychainAccount,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true,
            kSecUseAuthenticationContext as String: authenticationContext,
        ] as CFDictionary, &result)
        guard status == errSecSuccess else {
            if status != errSecItemNotFound {
                #log(.error, "Could not read a lyrics source token from the Keychain: OSStatus \(status, privacy: .public)")
            }
            return nil
        }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8), !value.isEmpty else {
            return nil
        }
        return value
    }

    private static func writeToken(_ value: String, for token: LyricsSourceToken) throws {
        let query = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: token.keychainAccount,
        ] as CFDictionary
        let tokenData = Data(value.utf8)
        let updateStatus = SecItemUpdate(query, [kSecValueData as String: tokenData] as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        guard updateStatus == errSecItemNotFound else {
            throw LyricsSourceTokenError.keychain(updateStatus)
        }
        let addStatus = SecItemAdd([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: token.keychainAccount,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: tokenData,
        ] as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw LyricsSourceTokenError.keychain(addStatus)
        }
    }

    private static func removeToken(_ token: LyricsSourceToken) throws {
        let status = SecItemDelete([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: token.keychainAccount,
        ] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw LyricsSourceTokenError.keychain(status)
        }
    }
}

public enum LyricsSourceTokenError: Error {
    case keychain(OSStatus)
}
