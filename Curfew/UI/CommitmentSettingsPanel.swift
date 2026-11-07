import AppKit
import Combine
import CurfewKit
import SwiftUI
import UniformTypeIdentifiers

/// Local drafts stay inactive until device restrictions are configured.
struct CommitmentSettingsPanel: View {
    @StateObject private var controller = CommitmentSetupController(
        store: CommitmentTimeGoalStore(), connection: DocketTimeGoalConnection()
    )
    @StateObject private var sharing = CommitmentSharingController()
    @State private var showsEditor = false
    @State private var editing: CommitmentTimeGoal?
    @State private var pendingRemoval: CommitmentTimeGoal?
    @State private var showsRemovalConfirmation = false
    @State private var sharePreview: CommitmentSharingController.Preview?
    @State private var showsShareConfirmation = false
    @State private var title = ""
    @State private var weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    @State private var start = Self.time(8 * 60)
    @State private var end = Self.time(18 * 60)
    @State private var timeZone = TimeZone.current.identifier
    @State private var minutes = 60
    @State private var limit: CommitmentTimeGoal.Limit = .minimum
    @State private var categoryID = ""
    @State private var includeManual = false
    @State private var restrictWhenUnavailable = true
    @State private var applications: [CommitmentTimeGoal.Application] = []
    @State private var applicationAccess: CommitmentTimeGoal.ApplicationAccess = .blockSelected
    @State private var editorMessage: String?

    var body: some View {
        Group {
            Section("Docket") {
                Text("Connect Docket to choose a time category and check tracked time.")
                    .foregroundStyle(CurfewTheme.mutedInk)
                HStack {
                    Text(controller.connected ? "Connected" : "Not connected")
                    Spacer()
                    Button(controller.connected ? "Disconnect" : "Connect Docket") {
                        Task {
                            if controller.connected {
                                await controller.disconnect()
                            } else {
                                await controller.connect()
                            }
                        }
                    }
                    .disabled(controller.busy)
                }
                if controller.connected {
                    Button("Refresh categories") { Task { await controller.refreshCategories() } }
                        .disabled(controller.busy)
                }
                if controller.categoriesTruncated {
                    Text("Docket returned only the first 500 categories.")
                        .foregroundStyle(CurfewTheme.warning)
                }
                if let message = controller.message {
                    Text(message).foregroundStyle(CurfewTheme.warning)
                }
            }

            Section("Commitments") {
                Text("Drafts are saved on this Mac. They do not restrict access yet.")
                    .foregroundStyle(CurfewTheme.mutedInk)
                ForEach(controller.goals, id: \.id) { goal in
                    goalRow(goal)
                }
                if !showsEditor {
                    Button("Add commitment") { beginEditing(nil) }
                }
            }
            if showsEditor {
                editor
            }
        }
        .task {
            controller.load()
            sharing.refreshPreparedGoals()
            await controller.refreshCategories()
        }
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { _ in
            sharing.refreshPreparedGoals()
        }
        .alert(
            "Delete this draft?",
            isPresented: $showsRemovalConfirmation,
            presenting: pendingRemoval
        ) { goal in
            Button("Delete", role: .destructive) {
                sharing.refreshPreparedGoals()
                if !sharing.busy, !sharing.statusUnavailable,
                   !sharing.preparedGoalIDs.contains(goal.id) {
                    controller.remove(goal)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { goal in
            Text("Delete “\(goal.title)” from this Mac?")
        }
        .alert(
            "Share this window?",
            isPresented: $showsShareConfirmation,
            presenting: sharePreview
        ) { preview in
            Button("Share") { Task { await sharing.share(preview) } }
            Button("Cancel", role: .cancel) {}
        } message: { preview in
            let start = preview.window.startsAt.formatted(date: .abbreviated, time: .shortened)
            let end = preview.window.endsAt.formatted(date: .abbreviated, time: .shortened)
            let devices = preview.targets.count == 1 ? "device" : "devices"
            Text(
                "Send \(start)–\(end) to your \(preview.targets.count) other enrolled \(devices). "
                    + "Each compatible device needs setup. Curfew will check Docket on this Mac "
                    + "while connected, but won’t block apps here yet. "
                    + "You can’t change or withdraw this window yet."
            )
        }
    }

    private func goalRow(_ goal: CommitmentTimeGoal) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading) {
                    Text(goal.title).font(CurfewTypography.bodyEmphasis(13))
                    Text(goalSummary(goal))
                        .foregroundStyle(CurfewTheme.mutedInk)
                    Text(
                        sharing.statusUnavailable ? "Sharing status unavailable" :
                            sharing.preparedGoalIDs
                            .contains(goal.id) ? "Prepared for sharing · Not enforcing" :
                            "Draft · Not enforcing"
                    )
                    .foregroundStyle(CurfewTheme.mutedInk)
                }
                Spacer()
                Button("Edit") { beginEditing(goal) }
                    .disabled(
                        sharing.busy || sharing.statusUnavailable || sharing.preparedGoalIDs
                            .contains(goal.id)
                    )
                Button("Delete") {
                    pendingRemoval = goal
                    showsRemovalConfirmation = true
                }
                .disabled(
                    sharing.busy || sharing.statusUnavailable || sharing.preparedGoalIDs
                        .contains(goal.id)
                )
            }
            if let evaluation = controller.evaluations[goal.id] {
                Text(progressText(evaluation, goal: goal))
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
            Button("Check progress") { Task { await controller.check(goal) } }
                .disabled(!controller.connected || controller.busy)
            Button("Share window…") {
                Task {
                    if let preview = await sharing.prepare(goal) {
                        sharePreview = preview
                        showsShareConfirmation = true
                    }
                }
            }
            .disabled(!controller.connected || sharing.busy)
            CommitmentSharingNotes(
                message: sharing.messages[goal.id],
                prepared: sharing.preparedGoalIDs.contains(goal.id),
                unavailable: sharing.statusUnavailable
            )
        }
        .padding(.vertical, 4)
    }

    private var editor: some View {
        Section(editing == nil ? "New commitment" : "Edit commitment") {
            TextField("Name", text: $title)
            Picker("Time goal", selection: $limit) {
                Text("At least").tag(CommitmentTimeGoal.Limit.minimum)
                Text("At most").tag(CommitmentTimeGoal.Limit.maximum)
            }
            Stepper(value: $minutes, in: 1 ... 1440, step: 15) {
                Text("\(minutes) minutes")
            }
            Picker("Tracked work", selection: $categoryID) {
                Text("All tracked time").tag("")
                if !categoryID.isEmpty,
                   !controller.categories.contains(where: { $0.id == categoryID }) {
                    Text("Previously selected category").tag(categoryID)
                }
                ForEach(controller.categories) { category in
                    Text(categoryTitle(category)).tag(category.id)
                }
            }
            if editing?.filter.taskID != nil || editing?.filter.projectID != nil ||
                editing?.filter.workspaceID != nil {
                Text("This draft also filters specific Docket work.")
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
            Toggle("Include manually entered time", isOn: $includeManual)
            LabeledContent("Repeat") {
                HStack(spacing: 4) {
                    ForEach(Weekday.allCases) { day in
                        Toggle(day.shortName, isOn: Binding(
                            get: { weekdays.contains(day) },
                            set: { selected in
                                if selected {
                                    weekdays.insert(day)
                                } else {
                                    weekdays.remove(day)
                                }
                            }
                        ))
                        .toggleStyle(.button)
                    }
                }
            }
            DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute)
            DatePicker("Ends", selection: $end, displayedComponents: .hourAndMinute)
            Picker("Time zone", selection: $timeZone) {
                ForEach(
                    CommitmentTimeZoneDisplay.identifiers(current: timeZone),
                    id: \.self
                ) { identifier in
                    Text(CommitmentTimeZoneDisplay.title(identifier)).tag(identifier)
                }
            }
            if Self.minute(start) == Self.minute(end) {
                Text("Matching start and end times cover the full day.")
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
            Toggle(
                "Keep restrictions when progress can’t be checked",
                isOn: $restrictWhenUnavailable
            )
            Picker("App access on this Mac", selection: $applicationAccess) {
                Text("Block selected apps").tag(CommitmentTimeGoal.ApplicationAccess.blockSelected)
                Text("Allow only selected apps")
                    .tag(CommitmentTimeGoal.ApplicationAccess.allowOnlySelected)
            }
            LabeledContent("Selected apps") {
                Button("Choose apps…") { chooseApplications() }
            }
            if applications.isEmpty {
                Text("No apps selected.").foregroundStyle(CurfewTheme.mutedInk)
            } else {
                ForEach(applications) { app in
                    HStack {
                        Text(app.name)
                        Spacer()
                        Button("Remove") {
                            applications.removeAll { $0.id == app.id }
                        }
                        .accessibilityLabel("Remove \(app.name)")
                    }
                }
            }
            if let editorMessage {
                Text(editorMessage).foregroundStyle(CurfewTheme.warning)
            }
            HStack {
                Button("Cancel") { showsEditor = false }
                Button("Save draft") { save() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

private extension CommitmentSettingsPanel {
    func beginEditing(_ goal: CommitmentTimeGoal?) {
        editing = goal
        title = goal?.title ?? ""
        weekdays = goal?.schedule.weekdays ?? [.monday, .tuesday, .wednesday, .thursday, .friday]
        start = Self.time(goal?.schedule.startMinute ?? 8 * 60)
        end = Self.time(goal?.schedule.endMinute ?? 18 * 60)
        timeZone = goal?.schedule.timeZoneIdentifier ?? TimeZone.current.identifier
        minutes = (goal?.targetMilliseconds ?? 3_600_000) / 60000
        limit = goal?.limit ?? .minimum
        categoryID = goal?.filter.categoryID ?? ""
        includeManual = goal?.filter.includeManual ?? false
        restrictWhenUnavailable = goal?.restrictWhenUnavailable ?? true
        applications = goal?.applications ?? []
        applicationAccess = goal?.applicationAccess ?? .blockSelected
        editorMessage = nil
        showsEditor = true
    }

    private func save() {
        if let editing {
            sharing.refreshPreparedGoals()
            guard !sharing.busy, !sharing.statusUnavailable,
                  !sharing.preparedGoalIDs.contains(editing.id)
            else {
                editorMessage = "This window can’t be changed while it’s shared."
                return
            }
        }
        do {
            let schedule = try CommitmentSchedule(
                weekdays: weekdays, startMinute: Self.minute(start), endMinute: Self.minute(end),
                timeZoneIdentifier: timeZone
            )
            let goal = try CommitmentTimeGoal(
                id: editing?.id ?? UUID(), revision: (editing?.revision ?? 0) + 1,
                title: title, schedule: schedule, targetMilliseconds: minutes * 60000,
                limit: limit, filter: .init(
                    taskID: editing?.filter.taskID,
                    projectID: editing?.filter.projectID,
                    workspaceID: editing?.filter.workspaceID,
                    categoryID: categoryID.isEmpty ? nil : categoryID,
                    includeManual: includeManual
                ),
                restrictWhenUnavailable: restrictWhenUnavailable,
                applications: applications, applicationAccess: applicationAccess
            )
            if controller.save(goal, expectedRevision: editing?.revision) {
                showsEditor = false
            }
        } catch {
            editorMessage = "Enter a name and select at least one day."
        }
    }

    private func chooseApplications() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK else { return }
        var rejected = false
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  !CommitmentProtectedApplications.contains(
                      id, ownBundleIdentifier: Bundle.main.bundleIdentifier
                  ),
                  let app = try? CommitmentTimeGoal.Application(
                      bundleIdentifier: id,
                      name: FileManager.default.displayName(atPath: url.path)
                  ) else {
                rejected = true
                continue
            }
            if !applications.contains(where: { $0.id.lowercased() == app.id.lowercased() }) {
                applications.append(app)
            }
        }
        editorMessage = rejected ? "Some selected apps can’t be restricted." : nil
    }

    private func categoryTitle(_ category: DocketTimeCategories.Category) -> String {
        let prefix = category.parentID.flatMap { id in
            controller.categories.first(where: { $0.id == id })?.name
        }.map { "\($0) / " } ?? ""
        return prefix + category.name + (category.archived ? " (archived)" : "")
    }

    private func progressText(
        _ evaluation: CommitmentTimeGoal.Evaluation,
        goal: CommitmentTimeGoal
    ) -> String {
        switch evaluation {
        case .inactive: "Outside this commitment’s scheduled time."
        case .unavailable: "Progress isn’t available. Try checking again."
        case .measured(let elapsed, _):
            "\(elapsed / 60000) of \(goal.targetMilliseconds / 60000) minutes tracked."
        }
    }

    private func goalSummary(_ goal: CommitmentTimeGoal) -> String {
        let direction = goal.limit == .minimum ? "At least" : "At most"
        let days = Weekday.allCases.filter { goal.schedule.weekdays.contains($0) }
            .map(\.shortName).joined(separator: ", ")
        let category = goal.filter.categoryID.map { id in
            controller.categories.first(where: { $0.id == id })
                .map(categoryTitle) ?? "Selected category"
        } ?? "All tracked time"
        return "\(direction) \(goal.targetMilliseconds / 60000) min · \(category) · \(days)"
    }

    private static func minute(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func time(_ minute: Int) -> Date {
        var components = DateComponents()
        components.calendar = Calendar.current
        components.year = 2025
        components.month = 1
        components.day = 15
        components.hour = minute / 60
        components.minute = minute % 60
        return components.date ?? Date()
    }
}
