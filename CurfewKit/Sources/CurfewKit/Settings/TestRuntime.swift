import Foundation

/// Whether this process is running tests, and where its files go when it is.
///
/// The answer comes only from test code that is already loaded. A launch
/// environment variable never counts, because anyone can set one, and an
/// installed app must not be talked into reading a different lockout record.
public nonisolated enum TestRuntime {
    public static var isLoaded: Bool {
        if NSClassFromString("XCTestCase") != nil || NSClassFromString("XCTest") != nil {
            return true
        }
        return Bundle.allBundles.contains { $0.bundleURL.pathExtension == "xctest" }
    }

    /// Stands in for the user's home while tests run, so a test that reaches a
    /// default path cannot change the files of a Curfew installed on the same
    /// Mac. Each process gets its own, so nothing carries over between runs.
    /// Always `nil` in a Release build.
    static var temporaryHome: URL? {
        #if DEBUG
            isLoaded ? processHome : nil
        #else
            nil
        #endif
    }

    /// Stands in for Curfew's preferences domain while tests run, for the same
    /// reason: the test host resolves to the domain of an installed Curfew Dev.
    static var preferencesSuite: String? {
        #if DEBUG
            isLoaded ? processSuite : nil
        #else
            nil
        #endif
    }

    #if DEBUG
        private static let processSuite = "studio.hypertext.curfew.tests.\(UUID().uuidString)"
        private static let processHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("curfew-tests-home-\(UUID().uuidString)", isDirectory: true)
    #endif
}
