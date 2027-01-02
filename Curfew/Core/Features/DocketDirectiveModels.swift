import Foundation

/// One gate reported by `docket://hub/directive` (`day_start` or `day_end`).
nonisolated struct DocketDirectiveGate: Codable, Equatable, Sendable {
    let kind: String
    let state: String
    let outstandingSteps: [String]
    let releasedAt: Date?

    init(
        kind: String,
        state: String,
        outstandingSteps: [String] = [],
        releasedAt: Date? = nil
    ) {
        self.kind = kind
        self.state = state
        self.outstandingSteps = outstandingSteps
        self.releasedAt = releasedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.kind = try container.decode(String.self, forKey: .kind)
        self.state = try container.decode(String.self, forKey: .state)
        self.outstandingSteps = (try? container.decodeIfPresent(
            [String].self, forKey: .outstandingSteps
        )) ?? []
        self.releasedAt = try? container.decodeIfPresent(Date.self, forKey: .releasedAt)
    }
}

/// One committed item of today's plan from `docket://hub/directive`.
nonisolated struct DocketDirectivePlanItem: Codable, Equatable, Sendable {
    let taskId: String?
    let calendarItemId: String?
    let organizationId: String?
    let title: String
    let status: String
    let startsAt: String?
    let endsAt: String?
    let url: String?

    init(
        taskId: String? = nil,
        calendarItemId: String? = nil,
        organizationId: String? = nil,
        title: String,
        status: String = "planned",
        startsAt: String? = nil,
        endsAt: String? = nil,
        url: String? = nil
    ) {
        self.taskId = taskId
        self.calendarItemId = calendarItemId
        self.organizationId = organizationId
        self.title = title
        self.status = status
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.url = url
    }
}

/// Daily directive payload from `docket://hub/directive` (`directive/1`).
/// Deliberately generic: Curfew interprets gates and posture without any
/// Docket-side enforcement instructions or customer-specific assumptions.
nonisolated struct DocketDirective: Codable, Equatable, Sendable {
    let schemaVersion: String
    let directiveId: String
    let date: String
    let timezone: String
    let agendaReadiness: String
    let plan: [DocketDirectivePlanItem]
    let posture: String
    let reason: String
    let gates: [DocketDirectiveGate]
    let checkInsDue: Int

    init(
        schemaVersion: String = "directive/1",
        directiveId: String,
        date: String,
        timezone: String = "UTC",
        agendaReadiness: String = "ready",
        plan: [DocketDirectivePlanItem] = [],
        posture: String = "on_track",
        reason: String = "",
        gates: [DocketDirectiveGate] = [],
        checkInsDue: Int = 0
    ) {
        self.schemaVersion = schemaVersion
        self.directiveId = directiveId
        self.date = date
        self.timezone = timezone
        self.agendaReadiness = agendaReadiness
        self.plan = plan
        self.posture = posture
        self.reason = reason
        self.gates = gates
        self.checkInsDue = checkInsDue
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decode(String.self, forKey: .schemaVersion)
        self.directiveId = try container.decode(String.self, forKey: .directiveId)
        self.date = try container.decode(String.self, forKey: .date)
        self.timezone = (try? container.decodeIfPresent(String.self, forKey: .timezone)) ?? "UTC"
        self.agendaReadiness = (try? container.decodeIfPresent(
            String.self, forKey: .agendaReadiness
        )) ?? "not_generated"
        self.plan = (try? container.decodeIfPresent(
            [DocketDirectivePlanItem].self, forKey: .plan
        )) ?? []
        self.posture = (try? container.decodeIfPresent(
            String.self, forKey: .posture
        )) ?? "on_track"
        self.reason = (try? container.decodeIfPresent(String.self, forKey: .reason)) ?? ""
        self.gates = (try? container.decodeIfPresent(
            [DocketDirectiveGate].self, forKey: .gates
        )) ?? []
        self.checkInsDue = (try? container.decodeIfPresent(
            Int.self, forKey: .checkInsDue
        )) ?? 0
    }

    var dayStartGate: DocketDirectiveGate? {
        gates.first { $0.kind == "day_start" }
    }

    var isDayStartOpen: Bool {
        dayStartGate?.state == "open"
    }
}

/// Input payload for `acknowledge_directive`.
nonisolated struct DocketDirectiveAcknowledgment: Encodable, Equatable, Sendable {
    let directiveId: String
    let appliedPosture: String
    let enforced: Bool
    let note: String?

    init(
        directiveId: String,
        appliedPosture: String,
        enforced: Bool,
        note: String? = nil
    ) {
        self.directiveId = directiveId
        self.appliedPosture = appliedPosture
        self.enforced = enforced
        self.note = note
    }
}

/// Observable state of the Sunrise gate's Docket daily-plan lookup.
nonisolated enum SunriseDocketPlanState: Equatable, Sendable {
    case idle
    case loading
    case connected(DocketDirective)
    case notConnected
    case unavailable(String)
}
