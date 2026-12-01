import CurfewKit
import SwiftUI

/// Lists registered syncing Macs in Settings → Account when legacy CloudKit
/// sync is surfaced.
struct SettingsDevicesPanel: View {
    @Environment(CurfewAppModel.self) private var model

    var body: some View {
        Section("Devices") {
            if model.deviceRegistry.activeDevices.isEmpty {
                Text(
                    "No devices registered yet. Enable iCloud sync " +
                        "in Settings → Account → iCloud Sync."
                )
                .font(CurfewTypography.body(13))
                .foregroundStyle(CurfewTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(model.deviceRegistry.activeDevices) { device in
                        deviceRow(device)
                        if device.id != model.deviceRegistry.activeDevices.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    private func deviceRow(_ device: DeviceSummary) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(device.isActiveLocal ? CurfewTheme.accent : CurfewTheme.mutedInk)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(device.deviceName)
                    .font(CurfewTypography.bodyEmphasis(14))
                    .foregroundStyle(CurfewTheme.ink)

                Text(lastSeenLabel(for: device.lastSeen))
                    .font(CurfewTypography.label(12))
                    .foregroundStyle(CurfewTheme.mutedInk)
            }
            Spacer()

            if device.id == DeviceRegistry.localDeviceID() {
                Text("This Mac")
                    .font(CurfewTypography.label(11))
                    .foregroundStyle(CurfewTheme.mutedInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        CurfewTheme.surfaceMuted,
                        in: Capsule()
                    )
            }
        }
    }

    /// Relative last-seen text. "Now" while active, minute-granularity
    /// otherwise — seconds would churn the row every second.
    private func lastSeenLabel(for date: Date) -> String {
        let secondsAgo = Date().timeIntervalSince(date)
        if secondsAgo < 90 {
            return "Active now"
        }
        let minutesAgo = Int(secondsAgo / 60)
        if minutesAgo < 60 {
            return "Last seen \(minutesAgo) min ago"
        }
        let hoursAgo = minutesAgo / 60
        if hoursAgo < 24 {
            return "Last seen \(hoursAgo) hr ago"
        }
        return "Last seen \(hoursAgo / 24) d ago"
    }
}
