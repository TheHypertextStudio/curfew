extension CLIHelp {
    /// Examples for Today, the Journal, the browser work policy, and the account.
    static let dayExamples: [String: [Example]] = [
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
