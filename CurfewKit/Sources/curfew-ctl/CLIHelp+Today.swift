extension CLIHelp {
    /// Examples for Today, the Journal, the browser work policy, the account, and
    /// subcommands whose group examples do not show them.
    static let dayExamples: [String: [Example]] = [
        "today": [
            Example(
                command: "curfew-ctl today one-thing 'Ship the billing migration'",
                description: "Name what today is for."
            ),
            Example(command: "curfew-ctl today more-time", description: "Take one extension."),
            Example(command: "curfew-ctl today lock", description: "Call it a day and lock now.")
        ],
        "today one-thing": [
            Example(command: "curfew-ctl today one-thing", description: "Show today's one thing."),
            Example(
                command: "curfew-ctl today one-thing --done",
                description: "Mark today's one thing done."
            )
        ],
        "today lock": [
            Example(
                command: "curfew-ctl today lock --dry-run",
                description: "Preview calling it a day."
            ),
            Example(
                command: "curfew-ctl today lock --yes",
                description: "Lock now without a prompt."
            )
        ],
        "journal": [
            Example(command: "curfew-ctl journal", description: "Show the last seven days."),
            Example(
                command: "curfew-ctl journal export --since 2026-01-01 --output journal.csv",
                description: "Export this year's Journal as CSV."
            )
        ],
        "journal show": [
            Example(
                command: "curfew-ctl journal show --days 14",
                description: "Show the last two weeks."
            ),
            Example(
                command: "curfew-ctl journal show --since 2026-11-01 --json",
                description: "Read Journal days in a script."
            )
        ],
        "work policy": [
            Example(
                command: "curfew-ctl work policy",
                description: "Show which sites the current task allows."
            ),
            Example(
                command: "curfew-ctl work policy --json",
                description: "Read the browser work policy in a script."
            )
        ],
        "account": [
            Example(command: "curfew-ctl account", description: "Show the account connection."),
            Example(
                command: "ssh -t studio.local curfew-ctl account enroll",
                description: "Connect another Mac over SSH."
            )
        ],
        "account status": [
            Example(
                command: "curfew-ctl account status",
                description: "Show whether this Mac is connected."
            ),
            Example(
                command: "curfew-ctl account status --json",
                description: "Read the connection in a script."
            )
        ],
        "limits show": [
            Example(
                command: "curfew-ctl limits show",
                description: "Read limits and what remains."
            ),
            Example(
                command: "curfew-ctl limits show --json",
                description: "Read limits in a script."
            )
        ],
        "sunrise show": [
            Example(
                command: "curfew-ctl sunrise show",
                description: "Show Sunrise and wake settings."
            ),
            Example(
                command: "curfew-ctl sunrise show --json",
                description: "Read Sunrise settings in a script."
            )
        ],
        "sunrise steps": [
            Example(
                command: "curfew-ctl sunrise steps list",
                description: "List morning Sunrise steps."
            ),
            Example(
                command: "curfew-ctl sunrise steps set readiness --required on --position 1",
                description: "Require the readiness step first."
            )
        ],
        "override": [
            Example(
                command: "curfew-ctl override",
                description: "Show how to end a lockout early in Curfew."
            ),
            Example(
                command: "curfew-ctl break-glass --help",
                description: "Read about emergency shutdown recovery."
            )
        ]
    ]
}
