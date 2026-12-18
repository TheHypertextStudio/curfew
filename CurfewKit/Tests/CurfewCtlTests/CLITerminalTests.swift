@testable import curfew_ctl
import Foundation
import Testing

struct CLITerminalTests {
    @Test("Terminal prose wraps within its margin while paths stay intact")
    func terminalWrapping() {
        let path = "/a/long/path/that/must/not/be/split/inside/a/token"
        let text = "This prose explains a recorded event without losing its words.\n\(path)"
        let result = CLIText.render(
            text,
            title: "Activity",
            terminal: true,
            width: 40,
            color: false
        )
        #expect(result.hasPrefix("Activity\n\n  This prose"))
        #expect(result.contains("  \(path)"))
        for line in result.split(separator: "\n") where !line.contains(path) {
            #expect(line.count <= 40)
        }
        #expect(CLIText
            .render(text, title: "Activity", terminal: false, width: 40, color: false) == text)
    }

    @Test("Prose never runs wider than 80 columns, even on a wide terminal")
    func proseWidthIsCapped() {
        #expect(CLIText.proseWidth(columns: nil, terminalColumns: 200) == 80)
        #expect(CLIText.proseWidth(columns: "160", terminalColumns: 200) == 80)
        #expect(CLIText.proseWidth(columns: "50", terminalColumns: 200) == 50)
        #expect(CLIText.proseWidth(columns: nil, terminalColumns: 60) == 60)
        #expect(CLIText.proseWidth(columns: "junk", terminalColumns: nil) == 80)
        #expect(CLIText.proseWidth(columns: "0", terminalColumns: 0) == 80)
    }

    @Test("Commands in backticks and indented command lines are never broken")
    func commandsStayWhole() {
        let text = "To end it early yourself, run `sudo curfew-ctl break-glass` from any terminal.\n"
            + "    sudo curfew-ctl break-glass --reason \"the client call moved and I need Slack\"\n"
            + "Code: block.end_refused"
        let result = CLIText.render(text, title: "Curfew", terminal: true, width: 40, color: false)
        #expect(result.contains("`sudo curfew-ctl break-glass`"))
        #expect(result
            .contains(
                "      sudo curfew-ctl break-glass --reason \"the client call moved and I need Slack\""
            ))
        #expect(result.split(separator: "\n").contains("  Code: block.end_refused"))
    }

    @Test("A curfew-ctl command named in prose wraps as one piece")
    func namedCommandsStayWhole() {
        let words = (
            "For emergency shutdown recovery, see curfew-ctl break-glass --help. "
                + "Then run sudo curfew-ctl status to check."
        ).split(separator: " ").map(String.init)
        let joined = CLIText.joiningCommands(words)
        #expect(joined.contains("curfew-ctl break-glass --help."))
        #expect(joined.contains("sudo curfew-ctl status"))
        #expect(joined.contains("to"))
        for width in [20, 40, 60] {
            let lines = CLIText.wrap(words.joined(separator: " "), width: width)
            #expect(lines.contains { $0.contains("curfew-ctl break-glass --help.") })
        }
    }

    @Test("Pagers run only for long interactive output")
    func pagerGating() {
        let text = Array(repeating: "A recorded event.", count: 20).joined(separator: "\n")
        #expect(CLIText.shouldPage(
            text,
            streams: (stdout: true, stdin: true),
            rows: 10,
            noPager: false,
            environment: [:]
        ))
        #expect(!CLIText.shouldPage(
            text,
            streams: (stdout: false, stdin: true),
            rows: 10,
            noPager: false,
            environment: [:]
        ))
        #expect(!CLIText.shouldPage(
            text,
            streams: (stdout: true, stdin: false),
            rows: 10,
            noPager: false,
            environment: [:]
        ))
        #expect(!CLIText.shouldPage(
            text,
            streams: (stdout: true, stdin: true),
            rows: 10,
            noPager: true,
            environment: [:]
        ))
        #expect(!CLIText.shouldPage(
            text,
            streams: (stdout: true, stdin: true),
            rows: 10,
            noPager: false,
            environment: ["CI": "true"]
        ))
        #expect(!CLIText.shouldPage(
            text,
            streams: (stdout: true, stdin: true),
            rows: 10,
            noPager: false,
            environment: ["PAGER": ""]
        ))
    }

    @Test("Color control follows NO_COLOR before forced color")
    func colorControl() {
        #expect(!CLIText.colorEnabled(
            terminal: true,
            noColor: false,
            environment: ["NO_COLOR": "1", "FORCE_COLOR": "1"]
        ))
        #expect(!CLIText.colorEnabled(
            terminal: true,
            noColor: true,
            environment: ["FORCE_COLOR": "1"]
        ))
        #expect(!CLIText.colorEnabled(
            terminal: true,
            noColor: false,
            environment: ["TERM": "dumb"]
        ))
        #expect(CLIText.colorEnabled(
            terminal: false,
            noColor: false,
            environment: ["FORCE_COLOR": "1"]
        ))
    }

    @Test("First interruption waits for the protected step and the second stops immediately")
    func interruptionState() {
        var messages: [String] = []
        var forced: [Int32] = []
        let interrupts = CLIInterrupts(
            message: { messages.append($0) },
            forceExit: { forced.append($0) }
        )
        interrupts.receive(SIGINT)
        #expect(interrupts.exitStatus == 130)
        #expect(forced.isEmpty)
        #expect(messages.count == 1)
        interrupts.receive(SIGINT)
        #expect(forced == [130])
        let terminated = CLIInterrupts(message: { _ in }, forceExit: { _ in })
        terminated.receive(SIGTERM)
        #expect(terminated.exitStatus == 143)
    }
}
