import CurfewKit
import CurfewProtocols
import Foundation

/// Lets an assistant start or extend a work block for a saved profile.
///
/// Like `curfew_declare_work`, this bypasses the consent queue: it can only make
/// the owner's commitment longer, never weaker. There is no MCP tool that ends
/// or shortens a block; the owner does that with break-glass.
let startWorkBlockTool = makeStartWorkBlockTool()

func makeStartWorkBlockTool(
    inbox: WorkBlockInbox = WorkBlockInbox(),
    profiles: @escaping () -> [WorkBlockProfile] = { WorkBlockStore().loadProfiles() },
    now: @escaping () -> Date = Date.init,
    wait: TimeInterval = 5
) -> MCPTool {
    MCPTool(
        name: "curfew_start_work_block",
        description: """
        Starts a work block on this Mac for a saved profile until `until` (a UTC \
        time such as 2027-01-15T08:00:00Z), or extends the block already running \
        for that profile. Only the profile's apps and sites stay open until it \
        ends. A later `until` extends the block and an earlier one changes \
        nothing. This tool cannot end or shorten a block, and a block started \
        here runs at most 12 hours.
        """,
        inputSchema: [
            "type": "object",
            "additionalProperties": false,
            "properties": [
                "profile": [
                    "type": "string", "minLength": 1,
                    "maxLength": CurfewKit.WorkBlockStartRequest.maximumProfileLength,
                    "description": "The name of a work block profile saved on the Mac. "
                        + "Matching ignores case and accents."
                ],
                "until": [
                    "type": "string",
                    "description": "When the block ends, as a UTC ISO 8601 instant."
                ]
            ] as [String: Any],
            "required": ["profile", "until"]
        ] as [String: Any],
        call: { arguments in
            try startWorkBlock(
                arguments,
                inbox: inbox,
                profiles: profiles(),
                now: now(),
                wait: wait
            )
        }
    )
}

/// Reads the arguments through curfew-protocols' generated
/// `WorkBlockStartRequest`, so a drift between the published schema and this
/// tool fails here instead of in a user's assistant.
func contractRequest(from arguments: [String: Any]) throws -> CurfewKit.WorkBlockStartRequest {
    guard Set(arguments.keys) == ["profile", "until"]
    else { throw WorkBlockStartError.malformedRequest }
    var wire = arguments
    wire["schemaVersion"] = CurfewKit.WorkBlockStartRequest.schemaVersion
    let data = try JSONSerialization.data(withJSONObject: wire)
    let published = try JSONDecoder().decode(CurfewProtocols.WorkBlockStartRequest.self, from: data)
    return try CurfewKit.WorkBlockStartRequest.fromArguments(
        ["profile": published.profile, "until": published.until],
        source: .mcp
    )
}

private func startWorkBlock(
    _ arguments: [String: Any],
    inbox: WorkBlockInbox,
    profiles: [WorkBlockProfile],
    now: Date,
    wait: TimeInterval
) throws -> [[String: Any]] {
    let request: CurfewKit.WorkBlockStartRequest
    do {
        request = try contractRequest(from: arguments)
        _ = try request.validate(profiles: profiles, at: now)
    } catch {
        throw MCPToolError.invalidArgument(error.localizedDescription)
    }
    do {
        try inbox.submit(request)
    } catch {
        throw MCPToolError
            .queueUnavailable("Could not reach Curfew: \(error.localizedDescription)")
    }
    switch inbox.waitForOutcome(of: request.id, timeout: wait) {
    case .success(let result):
        let object = result.wireObject
        return [textContent(
            "Work block \(object["status"] ?? ""): \(result.profile) until \(object["until"] ?? "")."
        )]
    case .failure(let error):
        throw MCPToolError.invalidArgument(error.localizedDescription)
    case nil:
        return [textContent(
            "Work block queued for \(request.profile). Curfew starts it as soon as the app is running."
        )]
    }
}
