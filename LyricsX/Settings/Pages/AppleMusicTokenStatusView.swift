import LyricsXFoundation
import SwiftUI

/// The row under the Apple Music token field: where the token check stands,
/// and a button that checks again.
///
/// Which status a check shows, and when the button is offered, is
/// `AppleMusicTokenStatus`'s, tested in the package; this words it. The text
/// keeps "Apple Music lyrics" in every state, because the token turns on
/// Apple Music lyrics and nothing else — not the name recovery above it.
struct AppleMusicTokenStatusView: View {
    let status: AppleMusicTokenStatus

    let checkAgain: () -> Void

    var body: some View {
        HStack {
            indicator
            Text(verbatim: message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(toolTip)
            if status.offersCheckAgain {
                Button("Check Again", action: checkAgain)
                    .controlSize(.small)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Apple Music token status"))
    }

    @ViewBuilder
    private var indicator: some View {
        switch status {
        case .noToken:
            EmptyView()
        case .checking:
            ProgressView()
                .controlSize(.small)
        case .valid:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .rejected:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        case .couldNotCheck:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }

    private var message: String {
        switch status {
        case .noToken:
            String(localized: "Paste a token to turn on Apple Music lyrics.")
        case .checking:
            String(localized: "Checking token…")
        case .valid(let regionName):
            String(localized: "Valid. Apple Music lyrics are on (region: \(regionName)).")
        case .rejected:
            String(localized: "Apple Music rejected this token. Copy it again from music.apple.com while signed in.")
        case .couldNotCheck:
            String(localized: "Couldn't check the token. Apple Music lyrics stay off until a check succeeds.")
        }
    }

    /// The reason a check failed, which is for the curious, not for the row.
    private var toolTip: String {
        if case .couldNotCheck(let reason) = status {
            return message + "\n\n" + reason
        }
        return message
    }
}
