extension CLIHelp {
    /// Examples for Today, the Journal, the browser work policy, and the account.
    static let dayExamples: [String: [Example]] = [
        "work policy": [
            Example(
                command: "curfew-ctl work policy",
                description: "Show which sites the current task allows."
            ),
            Example(
                command: "curfew-ctl work policy --json",
                description: "Read the browser work policy in a script."
            )
        ]
    ]
}
