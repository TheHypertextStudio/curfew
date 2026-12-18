extension CLIHelp {
    /// Examples for Today, the Journal, the browser work policy, and the account.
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
        ]
    ]
}
