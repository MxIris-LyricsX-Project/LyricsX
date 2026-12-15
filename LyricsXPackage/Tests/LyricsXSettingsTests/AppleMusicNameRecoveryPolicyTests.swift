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
