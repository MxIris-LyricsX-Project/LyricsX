import Foundation

/// Checks `condition` every 10 ms until it holds or `timeout` runs out, and
/// returns whether it held. For effects that land on a later main-actor turn,
/// such as the store's debounced auto-save.
@MainActor
func pollUntil(timeout: Duration, _ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    while clock.now < deadline {
        if condition() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
