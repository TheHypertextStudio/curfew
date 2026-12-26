import Foundation
import Security

/// Reads the bundle version from disk. `Bundle` caches its dictionary for the
/// life of the process, which hides the replacement this is looking for.
public nonisolated enum BundleVersion {
    public static func read(application: URL) -> String? {
        let url = application.appendingPathComponent("Contents/Info.plist")
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let info = plist as? [String: Any]
        else { return nil }
        return info["CFBundleVersion"] as? String
    }
}

/// Accepts a replacement only when launchd and the XPC peers will accept it too.
public nonisolated struct ReplacementBundleVerifier: Sendable {
    public let applicationRequirement: String
    public let executableRequirement: String

    public init(applicationRequirement: String, executableRequirement: String) {
        self.applicationRequirement = applicationRequirement
        self.executableRequirement = executableRequirement
    }

    public init(identity: DaemonSigningIdentity, executableIdentifier: String) {
        self.init(
            applicationRequirement: identity.clientRequirement,
            executableRequirement: identity.requirement(identifier: executableIdentifier)
        )
    }

    public func verify(applicationURL: URL, executableURL: URL) -> Bool {
        Self.satisfies(applicationURL, requirement: applicationRequirement) &&
            Self.satisfies(executableURL, requirement: executableRequirement)
    }

    private static func satisfies(_ url: URL, requirement text: String) -> Bool {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess,
              let code,
              SecRequirementCreateWithString(
                  text as CFString, SecCSFlags(), &requirement
              ) == errSecSuccess,
              let requirement
        else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
    }
}

/// Watches the running helper's own file for a replaced app bundle.
public nonisolated struct BundleHandoffMonitor {
    public let launchedVersion: String
    private let executableURL: URL
    private let applicationURL: URL
    private let verify: (URL, URL) -> Bool
    private let launched: ExecutableFileIdentity
    private var policy: BundleHandoffPolicy
    private var checkedReplacement: (file: ExecutableFileIdentity, isTrusted: Bool)?

    /// Create this first thing at launch, while the path still names the running file.
    public init?(
        executableURL: URL,
        applicationURL: URL,
        verify: @escaping (URL, URL) -> Bool
    ) {
        guard let launched = ExecutableFileIdentity.read(executableURL),
              let version = BundleVersion.read(application: applicationURL)
        else { return nil }
        self.launchedVersion = version
        self.executableURL = executableURL
        self.applicationURL = applicationURL
        self.verify = verify
        self.launched = launched
        self.policy = BundleHandoffPolicy(launched: launched)
    }

    /// `nil` for an unsigned or unbundled process, which then never hands off.
    public static func current(executableIdentifier: String) -> Self? {
        guard let executableURL = SupervisorBundleLocation.executableURL(),
              let applicationURL = SupervisorBundleLocation
                  .enclosingApplication(executableURL: executableURL),
              let identity = DaemonSigningIdentity.current
        else { return nil }
        let verifier = ReplacementBundleVerifier(
            identity: identity, executableIdentifier: executableIdentifier
        )
        return Self(executableURL: executableURL, applicationURL: applicationURL) {
            verifier.verify(applicationURL: $0, executableURL: $1)
        }
    }

    /// Whether a trusted copy of Curfew now sits where this helper started, as
    /// after an update. An absent or badly signed copy is not a replacement.
    ///
    /// Checking a signature reads the whole bundle, so each copy is checked once.
    public mutating func isReplacedByTrustedCopy() -> Bool {
        guard let current = ExecutableFileIdentity.read(executableURL), current != launched else {
            return false
        }
        if let checkedReplacement, checkedReplacement.file == current {
            return checkedReplacement.isTrusted
        }
        let isTrusted = verify(applicationURL, executableURL)
        checkedReplacement = (current, isTrusted)
        return isTrusted
    }

    public mutating func shouldHandOff(lockoutActive: Bool) -> Bool {
        // Copied out because the policy is mutated while the closure runs.
        let (verify, application, executable) = (verify, applicationURL, executableURL)
        return policy.shouldHandOff(
            current: ExecutableFileIdentity.read(executable),
            lockoutActive: lockoutActive,
            verify: { verify(application, executable) }
        )
    }
}
