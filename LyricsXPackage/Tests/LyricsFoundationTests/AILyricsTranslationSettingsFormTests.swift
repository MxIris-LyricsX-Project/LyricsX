import Foundation
import Testing
@testable import LyricsTranslation

// The AI translation settings sheet. Its key is kept in the Keychain bound to
// the origin of the endpoint it was saved for, so a request never carries it
// to another server; a blank key field keeps the saved key. "Save and Test"
// stores the settings and then tests the connection with them, and the
// Translation page reports how that went. The Keychain is replaced here by a
// store that, like it, holds one key bound to one origin.

/// Holds one key bound to one origin, as the Keychain item does, and counts
/// how often it is asked whether it holds one.
private final class InMemoryCredentialStore: AILyricsTranslationCredentialStoring {
    private(set) var savedOrigin: String?
    private(set) var savedAPIKey: String?
    private(set) var keyCheckCount = 0
    var failsToStore = false
    var failsToRemove = false

    func hasAPIKey(for endpoint: URL) throws -> Bool {
        keyCheckCount += 1
        return apiKey(for: endpoint) != nil
    }

    func store(apiKey: String, for endpoint: URL) throws {
        if failsToStore {
            throw URLError(.cannotWriteToFile)
        }
        savedOrigin = AILyricsTranslationPolicy.endpointOrigin(endpoint)
        savedAPIKey = apiKey
    }

    func removeAPIKey() throws {
        if failsToRemove {
            throw URLError(.cannotRemoveFile)
        }
        savedOrigin = nil
        savedAPIKey = nil
    }

    func apiKey(for endpoint: URL) -> String? {
        guard let savedOrigin, savedOrigin == AILyricsTranslationPolicy.endpointOrigin(endpoint) else { return nil }
        return savedAPIKey
    }
}

private let exampleEndpoint = "https://api.example.com/v1/chat/completions"

@Test @MainActor
func aiSettingsSaveAndTestRunsTheConnectionTest() async throws {
    let credentialStore = InMemoryCredentialStore()
    var form = AILyricsTranslationSettingsForm(storedEndpoint: "", storedModel: "", storedPrompt: "")
    form.endpoint = exampleEndpoint
    form.model = "gpt-4.1-mini"
    form.apiKey = "sk-example"

    let save = try form.save(targetLanguage: "ja", runsConnectionTest: true, credentialStore: credentialStore)

    #expect(save.runsConnectionTest)
    #expect(save.storedEndpoint == exampleEndpoint)
    #expect(save.storedModel == "gpt-4.1-mini")
    #expect(save.configuration.targetLanguage == "ja")

    // The page then tests the connection with what was saved.
    var testedRequests: [(configuration: AILyricsTranslationConfiguration, apiKey: String)] = []
    let outcome = await AILyricsTranslationConnectionTest.run(configuration: save.configuration) {
        credentialStore.apiKey(for: save.configuration.endpoint)
    } testConnection: { configuration, apiKey in
        testedRequests.append((configuration, apiKey))
    }
    guard case .succeeded = outcome else {
        Issue.record("The connection test ended as \(outcome), not as a success.")
        return
    }
    #expect(testedRequests.count == 1)
    #expect(testedRequests.first?.configuration == save.configuration)
    #expect(testedRequests.first?.apiKey == "sk-example")

    // "Save" alone does not ask for a test.
    let plainSave = try form.save(targetLanguage: "ja", runsConnectionTest: false, credentialStore: credentialStore)
    #expect(plainSave.runsConnectionTest == false)
}

@Test @MainActor
func aFailedConnectionTestReportsItsError() async {
    let configuration = AILyricsTranslationConfiguration(
        endpoint: URL(string: exampleEndpoint)!,
        model: "gpt-4.1-mini",
        targetLanguage: "ja",
        prompt: ""
    )

    let failure = await AILyricsTranslationConnectionTest.run(configuration: configuration) {
        "sk-example"
    } testConnection: { _, _ in
        throw URLError(.notConnectedToInternet)
    }
    guard case .failed(let error) = failure else {
        Issue.record("The connection test ended as \(failure), not as a failure.")
        return
    }
    #expect((error as? URLError)?.code == .notConnectedToInternet)

    // A cancelled request has nothing to report.
    let cancellation = await AILyricsTranslationConnectionTest.run(configuration: configuration) {
        "sk-example"
    } testConnection: { _, _ in
        throw URLError(.cancelled)
    }
    guard case .cancelled = cancellation else {
        Issue.record("A cancelled request ended as \(cancellation).")
        return
    }
}

@Test @MainActor
func settingsThatDoNotValidateStoreNothing() {
    let credentialStore = InMemoryCredentialStore()
    var form = AILyricsTranslationSettingsForm(storedEndpoint: "", storedModel: "", storedPrompt: "")
    form.endpoint = "http://api.example.com/v1/chat/completions"
    form.apiKey = "sk-example"

    #expect(throws: AILyricsTranslationSettingsProblem.invalidSettings(.insecureEndpoint)) {
        try form.save(targetLanguage: "ja", runsConnectionTest: true, credentialStore: credentialStore)
    }
    // The key is not saved for a server the settings were refused for.
    #expect(credentialStore.savedAPIKey == nil)

    form.endpoint = exampleEndpoint
    credentialStore.failsToStore = true
    #expect(throws: AILyricsTranslationSettingsProblem.apiKeyNotStored) {
        try form.save(targetLanguage: "ja", runsConnectionTest: false, credentialStore: credentialStore)
    }
}

@Test @MainActor
func apiKeyIsStoredPerEndpointHost() async throws {
    let credentialStore = InMemoryCredentialStore()
    var form = AILyricsTranslationSettingsForm(storedEndpoint: exampleEndpoint, storedModel: "", storedPrompt: "")
    form.checkSavedAPIKey(in: credentialStore)
    #expect(form.hasSavedAPIKey == false)

    form.apiKey = "sk-example"
    let save = try form.save(targetLanguage: "zh-Hans", runsConnectionTest: false, credentialStore: credentialStore)
    #expect(credentialStore.savedOrigin == "https://api.example.com")
    #expect(credentialStore.apiKey(for: save.configuration.endpoint) == "sk-example")

    // Opened again: the key field is blank, and says the saved key is kept.
    var reopenedForm = AILyricsTranslationSettingsForm(storedEndpoint: save.storedEndpoint, storedModel: save.storedModel, storedPrompt: save.storedPrompt)
    #expect(reopenedForm.apiKey.isEmpty)
    reopenedForm.checkSavedAPIKey(in: credentialStore)
    #expect(reopenedForm.hasSavedAPIKey)

    // Another path on the same host keeps the key, and the Keychain is not
    // read again for it.
    let keyChecksBeforeEditingThePath = credentialStore.keyCheckCount
    reopenedForm.endpoint = "https://api.example.com/v2/chat/completions"
    reopenedForm.checkSavedAPIKey(in: credentialStore)
    #expect(reopenedForm.hasSavedAPIKey)
    #expect(credentialStore.keyCheckCount == keyChecksBeforeEditingThePath)

    // Another host has no key until one is entered for it.
    reopenedForm.endpoint = "https://llm.example.net/v1/chat/completions"
    reopenedForm.checkSavedAPIKey(in: credentialStore)
    #expect(reopenedForm.hasSavedAPIKey == false)
    let saveForTheOtherHost = try reopenedForm.save(targetLanguage: "zh-Hans", runsConnectionTest: true, credentialStore: credentialStore)
    #expect(credentialStore.apiKey(for: saveForTheOtherHost.configuration.endpoint) == nil)

    // So the connection test finds no key for it, and says so.
    let configuration = saveForTheOtherHost.configuration
    let outcome = await AILyricsTranslationConnectionTest.run(configuration: configuration) {
        credentialStore.apiKey(for: configuration.endpoint)
    } testConnection: { _, _ in
        Issue.record("A connection was tested without a key.")
    }
    if case .noAPIKey = outcome {} else {
        Issue.record("The connection test ended as \(outcome), not as a missing key.")
    }

    // Back on the first host the saved key shows again.
    reopenedForm.endpoint = exampleEndpoint
    reopenedForm.checkSavedAPIKey(in: credentialStore)
    #expect(reopenedForm.hasSavedAPIKey)
}

@Test @MainActor
func removingTheSavedKeyClearsTheField() throws {
    let credentialStore = InMemoryCredentialStore()
    try credentialStore.store(apiKey: "sk-example", for: URL(string: exampleEndpoint)!)
    var form = AILyricsTranslationSettingsForm(storedEndpoint: exampleEndpoint, storedModel: "", storedPrompt: "")
    form.checkSavedAPIKey(in: credentialStore)
    form.apiKey = "sk-typed"

    credentialStore.failsToRemove = true
    #expect(throws: AILyricsTranslationSettingsProblem.apiKeyNotRemoved) {
        try form.removeSavedAPIKey(from: credentialStore)
    }
    #expect(form.hasSavedAPIKey)

    credentialStore.failsToRemove = false
    try form.removeSavedAPIKey(from: credentialStore)
    #expect(form.apiKey.isEmpty)
    #expect(form.hasSavedAPIKey == false)
    #expect(credentialStore.savedAPIKey == nil)
}

@Test
func theFormShowsTheDefaultsWhereNothingIsStored() throws {
    let form = AILyricsTranslationSettingsForm(storedEndpoint: "", storedModel: "", storedPrompt: "")

    #expect(form.endpoint == AILyricsTranslationPolicy.defaultEndpoint)
    #expect(form.model == AILyricsTranslationPolicy.defaultModel)
    #expect(form.prompt == AILyricsTranslationPolicy.defaultPrompt)
    #expect(form.apiKey.isEmpty)
}

@Test @MainActor
func theDefaultPromptIsStoredEmpty() throws {
    let credentialStore = InMemoryCredentialStore()
    var form = AILyricsTranslationSettingsForm(storedEndpoint: "", storedModel: "", storedPrompt: "")

    #expect(try form.save(targetLanguage: "ja", runsConnectionTest: false, credentialStore: credentialStore).storedPrompt == "")

    form.prompt = "Translate into $targetLanguage, keeping the rhymes."
    #expect(try form.save(targetLanguage: "ja", runsConnectionTest: false, credentialStore: credentialStore).storedPrompt
        == "Translate into $targetLanguage, keeping the rhymes.")
}
