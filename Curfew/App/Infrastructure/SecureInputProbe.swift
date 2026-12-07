import Carbon.HIToolbox

/// Injectable seam over macOS Secure Keyboard Entry detection.
///
/// Terminal emulators and password fields can enable Secure Keyboard Entry
/// (`IsSecureEventInputEnabled()`), which causes macOS to withhold keyboard
/// events from user-space `CGEvent` taps while reporting the tap as enabled.
protocol SecureInputProbing {
    /// Returns `true` when Secure Keyboard Entry is currently active.
    func isSecureInputEnabled() -> Bool
}

/// Production ``SecureInputProbing`` backed by Carbon HIToolbox.
struct CarbonSecureInputProbe: SecureInputProbing {
    func isSecureInputEnabled() -> Bool {
        IsSecureEventInputEnabled()
    }
}

/// Fixed-value ``SecureInputProbing`` for unit tests and test hosts.
struct StubSecureInputProbe: SecureInputProbing {
    let enabled: Bool

    func isSecureInputEnabled() -> Bool {
        enabled
    }
}

/// Closure-backed ``SecureInputProbing`` for tests that toggle state mid-run.
struct ClosureSecureInputProbe: SecureInputProbing {
    let probe: () -> Bool

    func isSecureInputEnabled() -> Bool {
        probe()
    }
}
