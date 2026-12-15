import LyricsXSettings
import Testing

// Recovering original names on the Apple Music settings page needs access to
// Apple Music through MusicKit. Turning the switch on asks for access only
// while the user has not decided; when access is denied or restricted, the
// switch goes back off and the user is told why. Turning it off never asks.
// The real MusicKit prompt is never shown here: access is a parameter.

/// Counts the requests for access and answers each with `answer`.
@MainActor
private final class AccessRequests {
    let answer: AppleMusicAccess
    private(set) var count = 0

    init(answering answer: AppleMusicAccess) {
        self.answer = answer
    }

    func request() async -> AppleMusicAccess {
        count += 1
        return answer
    }
}

@MainActor
@Test(arguments: [
    (AppleMusicAccess.denied, AppleMusicAccess.authorized, 0),
    (AppleMusicAccess.restricted, AppleMusicAccess.authorized, 0),
    (AppleMusicAccess.notDetermined, AppleMusicAccess.denied, 1),
    (AppleMusicAccess.notDetermined, AppleMusicAccess.restricted, 1),
])
func nameRecoveryRollsBackWhenMusicKitIsDenied(
    currentAccess: AppleMusicAccess,
    answer: AppleMusicAccess,
    expectedRequestCount: Int
) async {
    let requests = AccessRequests(answering: answer)

    let outcome = await AppleMusicNameRecoveryPolicy.turnOn(currentAccess: currentAccess, requestAccess: requests.request)

    #expect(outcome == .accessDenied)
    #expect(outcome.isEnabled == false)
    #expect(requests.count == expectedRequestCount)
}

@MainActor
@Test
func nameRecoveryTurnsOnWithoutAskingOnceAccessIsGranted() async {
    let requests = AccessRequests(answering: .denied)

    let outcome = await AppleMusicNameRecoveryPolicy.turnOn(currentAccess: .authorized, requestAccess: requests.request)

    #expect(outcome == .enabled)
    #expect(outcome.isEnabled)
    #expect(requests.count == 0)
}

@MainActor
@Test
func nameRecoveryAsksOnceWhileUndecidedAndTurnsOnWhenGranted() async {
    let requests = AccessRequests(answering: .authorized)

    let outcome = await AppleMusicNameRecoveryPolicy.turnOn(currentAccess: .notDetermined, requestAccess: requests.request)

    #expect(outcome == .enabled)
    #expect(requests.count == 1)
}

// MARK: - The switch

/// An access request that waits until the test answers it.
@MainActor
private final class PendingAccessRequest {
    private var continuation: CheckedContinuation<AppleMusicAccess, Never>?
    private(set) var count = 0

    func request() async -> AppleMusicAccess {
        count += 1
        return await withCheckedContinuation { continuation = $0 }
    }

    /// Answers the request once it has been made.
    func answer(_ access: AppleMusicAccess) async throws {
        try #require(await pollUntil(timeout: .seconds(5)) { continuation != nil }, "access was never requested")
        continuation?.resume(returning: access)
        continuation = nil
    }
}

/// What the switch stored, and how often it told the user access is denied.
@MainActor
private final class SwitchEffects {
    var stored = false
    private(set) var storedValues: [Bool] = []
    private(set) var accessDeniedCount = 0

    func store(_ value: Bool) {
        stored = value
        storedValues.append(value)
    }

    func accessDenied() {
        accessDeniedCount += 1
    }
}

@MainActor
private func makeSwitch(
    currentAccess: AppleMusicAccess,
    request: PendingAccessRequest,
    effects: SwitchEffects
) -> AppleMusicNameRecoverySwitch {
    AppleMusicNameRecoverySwitch(
        currentAccess: { currentAccess },
        requestAccess: request.request,
        store: effects.store,
        accessDenied: effects.accessDenied
    )
}

@Test @MainActor
func theSwitchShowsTheStoredSettingWhileNothingIsPending() {
    let nameRecoverySwitch = makeSwitch(currentAccess: .authorized, request: PendingAccessRequest(), effects: SwitchEffects())

    // Whatever wrote the setting — this page, an earlier page, a request
    // that finished after its page was left — the switch shows it.
    #expect(nameRecoverySwitch.isOn(stored: true))
    #expect(!nameRecoverySwitch.isOn(stored: false))
}

@Test @MainActor
func theSwitchShowsATurnOnWhileAccessIsAskedForThenTheStoredOutcome() async throws {
    let request = PendingAccessRequest()
    let effects = SwitchEffects()
    let nameRecoverySwitch = makeSwitch(currentAccess: .notDetermined, request: request, effects: effects)

    nameRecoverySwitch.set(true)
    #expect(nameRecoverySwitch.isOn(stored: effects.stored), "the switch does not show the user's turn-on while access is asked for")
    #expect(effects.storedValues.isEmpty, "the setting is stored before access is granted")

    try await request.answer(.authorized)
    await nameRecoverySwitch.accessRequest?.value

    #expect(effects.storedValues == [true])
    #expect(nameRecoverySwitch.pendingValue == nil)
    #expect(nameRecoverySwitch.isOn(stored: effects.stored))
}

@Test @MainActor
func aTurnOffWhileAccessIsAskedForWinsOverTheLateAnswer() async throws {
    let request = PendingAccessRequest()
    let effects = SwitchEffects()
    let nameRecoverySwitch = makeSwitch(currentAccess: .notDetermined, request: request, effects: effects)

    nameRecoverySwitch.set(true)
    let firstRequest = try #require(nameRecoverySwitch.accessRequest)
    nameRecoverySwitch.set(false)
    try await request.answer(.authorized)
    await firstRequest.value

    #expect(effects.storedValues == [false])
    #expect(!nameRecoverySwitch.isOn(stored: effects.stored))
    #expect(effects.accessDeniedCount == 0)
}

@Test @MainActor
func aDeniedAccessTurnsTheSwitchBackOffAndSaysWhere() async {
    let request = PendingAccessRequest()
    let effects = SwitchEffects()
    let nameRecoverySwitch = makeSwitch(currentAccess: .denied, request: request, effects: effects)

    nameRecoverySwitch.set(true)
    await nameRecoverySwitch.accessRequest?.value

    #expect(effects.storedValues == [false])
    #expect(!nameRecoverySwitch.isOn(stored: effects.stored))
    #expect(effects.accessDeniedCount == 1)
    #expect(request.count == 0, "a denial the user made before is asked about again")
}

/// The page shows the stored setting, or what the user turned the switch to
/// while MusicKit has not answered; it never keeps a copy of the setting from
/// when the page was made, which went stale when the page was left and opened
/// again while access was being asked for. One switch serves every page made,
/// so a request from a page that is gone still counts as the latest change.
/// The page is in the app target, so this reads its source, comments left out.
@Test
func theAppleMusicPageShowsTheStoredNameRecoverySetting() throws {
    let source = ApplicationSource.removingComments(
        from: try ApplicationSource.text(of: "LyricsX/Settings/Pages/AppleMusicSettingsPage.swift")
    )
    #expect(
        source.contains("@Setting(\\.lyricsSources.appleMusicNameRecoveryEnabled)"),
        "the page does not read the stored setting"
    )
    #expect(
        source.firstMatch(of: /static let nameRecoverySwitch = AppleMusicNameRecoverySwitch\(/) != nil,
        "the pages do not share one switch"
    )
    #expect(
        source.firstMatch(of: /Self\.nameRecoverySwitch\.isOn\(stored: appleMusicNameRecoveryEnabled\)/) != nil,
        "the switch does not show the stored setting"
    )
    #expect(source.firstMatch(of: /var isNameRecoveryOn(?!\w)/) == nil, "the page model still keeps its own copy of the setting")
}
