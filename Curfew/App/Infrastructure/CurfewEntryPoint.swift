import AppKit
import Darwin
import Foundation
import SwiftUI

@main
struct CurfewEntryPoint {
    @MainActor
    static func main() {
        guard CommandLine.arguments.contains("--ssh-enroll") else {
            CurfewApp.main()
            return
        }
        guard isatty(STDIN_FILENO) == 1 else {
            fputs("Account enrollment requires an interactive SSH terminal.\n", stderr)
            exit(1)
        }
        Task { @MainActor in
            let result = await HeadlessAccountEnrollment().run()
            exit(result)
        }
        dispatchMain()
    }
}
