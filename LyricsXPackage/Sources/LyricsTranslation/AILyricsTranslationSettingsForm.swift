import Foundation

/// Where the AI translation API key is kept: the Keychain in the app, a
/// dictionary in the tests.
///
/// A key is bound to the origin of the endpoint it was saved for
/// (`AILyricsTranslationPolicy.endpointOrigin`), so a request never sends it
/// to a server it was not saved for.
public protocol AILyricsTranslationCredentialStoring {
    /// Whether a key is saved for `endpoint`'s origin.
    func hasAPIKey(for endpoint: URL) throws -> Bool

    /// Saves `apiKey` for `endpoint`'s origin.
    func store(apiKey: String, for endpoint: URL) throws

    /// Removes the saved key.
    func removeAPIKey() throws
}

/// Why the AI translation settings could not be saved, or the key not
/// removed. The app words each one under the form.
public enum AILyricsTranslationSettingsProblem: Error, Equatable, Sendable {
    /// `AILyricsTranslationPolicy.configuration` refused the fields.
    case invalidSettings(AILyricsTranslationError)
    /// The fields failed for a reason the policy does not name.
    case unusableSettings
    /// The new key could not be saved.
    case apiKeyNotStored
    /// The saved key could not be removed.
    case apiKeyNotRemoved
}

/// What saving the AI translation settings stores, and whether the
/// connection is tested next.
public struct AILyricsTranslationSettingsSave: Equatable, Sendable {
    /// The settings as requests will use them.
    public let configuration: AILyricsTranslationConfiguration

    /// What to store as the endpoint: the validated URL.
    public let storedEndpoint: String

    /// What to store as the model.
    public let storedModel: String

    /// What to store as the prompt: empty while it is the default prompt.
    public let storedPrompt: String

    /// True for "Save and Test": the settings page tests the connection with
    /// `configuration` once they are stored.
    public let runsConnectionTest: Bool
}

/// The AI translation settings sheet's fields while they are edited, and
/// what saving them or removing the key does.
///
/// The sheet shows the stored settings, or the defaults where nothing is
/// stored. The API key field starts blank: a blank field keeps the key saved
/// for the endpoint's host, if there is one, which ``hasSavedAPIKey`` tells.
public struct AILyricsTranslationSettingsForm: Equatable, Sendable {
    public var endpoint: String

    public var model: String

    /// A new key to save, or blank to keep the saved one.
    public var apiKey: String

    public var prompt: String

    /// Whether a key is saved for the origin of ``endpoint`` as it was last
    /// checked: the field's placeholder and "Remove saved key" follow it.
    public private(set) var hasSavedAPIKey = false

    /// The origin ``hasSavedAPIKey`` was checked for, so the Keychain is read
    /// once per host and not once per keystroke while the endpoint is typed.
    private var checkedEndpointOrigin: String??

    public init(storedEndpoint: String, storedModel: String, storedPrompt: String) {
        endpoint = storedEndpoint.isEmpty ? AILyricsTranslationPolicy.defaultEndpoint : storedEndpoint
        model = storedModel.isEmpty ? AILyricsTranslationPolicy.defaultModel : storedModel
        apiKey = ""
        prompt = AILyricsTranslationPolicy.resolvedPrompt(storedPrompt)
    }

    /// The origin of ``endpoint`` as typed, or `nil` while it names no host.
    public var endpointOrigin: String? {
        URL(string: endpoint).flatMap(AILyricsTranslationPolicy.endpointOrigin)
    }

    /// Asks `credentialStore` whether a key is saved for ``endpoint``'s
    /// origin, unless it was already asked about that origin.
    public mutating func checkSavedAPIKey(in credentialStore: some AILyricsTranslationCredentialStoring) {
        let origin = endpointOrigin
        guard checkedEndpointOrigin != .some(origin) else { return }
        checkedEndpointOrigin = .some(origin)
        guard origin != nil, let endpointURL = URL(string: endpoint) else {
            hasSavedAPIKey = false
            return
        }
        hasSavedAPIKey = (try? credentialStore.hasAPIKey(for: endpointURL)) ?? false
    }

    /// Removes the saved key and clears the key field, so the form no longer
    /// looks as if it holds one.
    public mutating func removeSavedAPIKey(
        from credentialStore: some AILyricsTranslationCredentialStoring
    ) throws(AILyricsTranslationSettingsProblem) {
        do {
            try credentialStore.removeAPIKey()
        } catch {
            throw .apiKeyNotRemoved
        }
        apiKey = ""
        checkedEndpointOrigin = nil
        checkSavedAPIKey(in: credentialStore)
    }

    /// Validates the fields and saves a new key for the endpoint; the caller
    /// stores what the result says.
    ///
    /// A blank key field keeps whatever key is saved. A key is saved for the
    /// endpoint's origin only, so after moving to another host the key has
    /// to be entered again.
    public func save(
        targetLanguage: String,
        runsConnectionTest: Bool,
        credentialStore: some AILyricsTranslationCredentialStoring
    ) throws(AILyricsTranslationSettingsProblem) -> AILyricsTranslationSettingsSave {
        let configuration: AILyricsTranslationConfiguration
        do {
            configuration = try AILyricsTranslationPolicy.configuration(
                endpoint: endpoint,
                model: model.isEmpty ? AILyricsTranslationPolicy.defaultModel : model,
                targetLanguage: targetLanguage,
                prompt: prompt
            )
        } catch let error as AILyricsTranslationError {
            throw .invalidSettings(error)
        } catch {
            throw .unusableSettings
        }

        if !apiKey.isEmpty {
            do {
                try credentialStore.store(apiKey: apiKey, for: configuration.endpoint)
            } catch {
                throw .apiKeyNotStored
            }
        }

        return AILyricsTranslationSettingsSave(
            configuration: configuration,
            storedEndpoint: configuration.endpoint.absoluteString,
            storedModel: configuration.model,
            // Stored empty while it is still the default. Writing the default
            // text verbatim would freeze today's wording in the settings, and
            // a later improvement to it would then reach only users who had
            // never opened this sheet.
            storedPrompt: AILyricsTranslationPolicy.resolvedPrompt(prompt) == AILyricsTranslationPolicy.defaultPrompt
                ? ""
                : prompt,
            runsConnectionTest: runsConnectionTest
        )
    }
}

/// How testing the AI translation connection ended.
public enum AILyricsTranslationConnectionTestOutcome: Sendable {
    case succeeded
    /// No key is saved for the endpoint's host.
    case noAPIKey
    case failed(any Error)
    /// The test was stopped — the page went away, or another test began —
    /// and has nothing to report.
    case cancelled
}

/// The connection test "Save and Test" runs once the settings are stored.
public enum AILyricsTranslationConnectionTest {
    /// Reads the key saved for `configuration`'s endpoint and sends one test
    /// request with it.
    @MainActor
    public static func run(
        configuration: AILyricsTranslationConfiguration,
        apiKey: () throws -> String?,
        testConnection: (AILyricsTranslationConfiguration, String) async throws -> Void
    ) async -> AILyricsTranslationConnectionTestOutcome {
        do {
            guard let apiKey = try apiKey() else {
                return .noAPIKey
            }
            try await testConnection(configuration, apiKey)
            return Task.isCancelled ? .cancelled : .succeeded
        } catch is CancellationError {
            return .cancelled
        } catch let error as URLError where error.code == .cancelled {
            return .cancelled
        } catch {
            return Task.isCancelled ? .cancelled : .failed(error)
        }
    }
}
