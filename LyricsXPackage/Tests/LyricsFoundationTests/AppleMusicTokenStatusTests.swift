import Foundation
import Testing
import LyricsFoundation
@testable import LyricsPolicies

// The row under the Apple Music token field on the Apple Music settings page
// says where AppController's token check stands, and offers to check again
// once a check has finished.

@Test(arguments: [
    (AppleMusicTokenCheck.noToken, AppleMusicTokenStatus.noToken, false),
    (AppleMusicTokenCheck.checking, AppleMusicTokenStatus.checking, false),
    (AppleMusicTokenCheck.finished(.authorized(storefront: "jp")), AppleMusicTokenStatus.valid(regionName: "日本"), true),
    (AppleMusicTokenCheck.finished(.denied), AppleMusicTokenStatus.rejected, true),
    (
        AppleMusicTokenCheck.finished(.couldNotDetermine(reason: "The Internet connection appears to be offline.")),
        AppleMusicTokenStatus.couldNotCheck(reason: "The Internet connection appears to be offline."),
        true
    ),
])
func tokenStatusFollowsTheTokenCheck(check: AppleMusicTokenCheck, status: AppleMusicTokenStatus, offersCheckAgain: Bool) {
    let shownStatus = AppleMusicTokenStatus(check, locale: Locale(identifier: "zh-Hans"))

    #expect(shownStatus == status)
    #expect(shownStatus.offersCheckAgain == offersCheckAgain)
}

@Test
func theRegionIsNamedInTheGivenLanguage() {
    let status = AppleMusicTokenStatus(.finished(.authorized(storefront: "us")), locale: Locale(identifier: "en"))

    #expect(status == .valid(regionName: "United States"))
}
