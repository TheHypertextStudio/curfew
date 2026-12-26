import CurfewAtmosphere
import CurfewKit
import Foundation

/// What the choices on the current screen are, for the small Mac to show.
struct SetupMacInputs: Equatable {
    var isAccessibilityGranted = false
    var gate = ReflectionGate.evening
    var eveningPrompts: [ReflectionPrompt] = []
    var morningPrompts: [ReflectionPrompt] = []
    var warnings = WarningIntervals.default
    /// Which moment of the warnings the Mac has reached, counting up.
    var beat = 0
    var showsMenuBarIcon = true
    var startsWorkBlocks = false
}

/// The small Mac on setup's horizon: where it stands, and what is on its
/// screen. Each choice shows there as soon as it is made.
struct SetupMacScene: Equatable {
    enum Screen: Equatable {
        /// An ordinary evening's windows.
        case working
        /// The same windows during a work block: one in front, the rest away.
        case focused
        case asking(ReflectionGate, [ReflectionPrompt])
        /// System Settings, open on Accessibility.
        case settings
        case warning(WarningStage, minutes: Int)
        case locked
    }

    var isUp = true
    /// Nearer for the screens whose words have to be read on it.
    var isNear = false
    var screen = Screen.working
    var showsMenuBarItem = true
    /// The hour on its wallpaper, in ``SetupSky``'s story minutes.
    var skyMinute = SetupSky.dayLength - 38

    /// Words on the wallpaper stand where the moon would be.
    var showsMoon: Bool {
        switch screen {
        case .asking, .locked: false
        case .working, .focused, .settings, .warning: true
        }
    }

    /// Where the wallpaper's horizon is, as a share of the screen's height from
    /// its top. The questions and the lock have only sky, as on a real Mac.
    var horizon: Double {
        switch screen {
        case .asking: 1
        case .locked: SetupSky.lockedHorizon
        case .working, .focused, .settings, .warning: 1 - HorizonGeometry.horizon
        }
    }

    /// The minutes to curfew in its menu bar: what a warning says, or the hour
    /// on the wallpaper as a share of a working day of `dayMinutes`.
    func minutesLeft(dayMinutes: Double) -> Int {
        if case .warning(_, let minutes) = screen {
            return minutes
        }
        let share = min(max(1 - skyMinute / SetupSky.dayLength, 0), 1)
        return Int((share * dayMinutes / 5).rounded()) * 5
    }

    /// The length of the working day between an unlock and a curfew, whichever
    /// comes first.
    static func dayMinutes(curfew: Date, unlock: Date) -> Double {
        let minutes = (curfew.timeIntervalSince(unlock) / 60)
            .truncatingRemainder(dividingBy: SetupSky.day)
        return minutes < 0 ? minutes + SetupSky.day : minutes
    }

    private static let night = SetupSky.dayLength + 220
    private static let morning = 30.0

    static func scene(for step: FirstRunStep, inputs: SetupMacInputs) -> SetupMacScene {
        switch step {
        case .account, .schedule:
            SetupMacScene(isUp: false)
        case .reflection:
            questions(inputs)
        case .permissions:
            if inputs.isAccessibilityGranted {
                SetupMacScene(screen: .locked, skyMinute: night)
            } else {
                SetupMacScene(screen: .settings)
            }
        case .warnings:
            warning(inputs)
        case .background:
            SetupMacScene(
                showsMenuBarItem: inputs.showsMenuBarIcon, skyMinute: SetupSky.dayLength - 130
            )
        case .integrations:
            SetupMacScene(
                screen: inputs.startsWorkBlocks ? .focused : .working,
                skyMinute: SetupSky.restingMinute(for: .integrations)
            )
        case .ready:
            SetupMacScene(isNear: true, screen: .locked, skyMinute: night)
        }
    }

    /// The questions chosen or, with none, what happens without them: the lock
    /// at curfew and the open Mac in the morning.
    private static func questions(_ inputs: SetupMacInputs) -> SetupMacScene {
        let isEvening = inputs.gate == .evening
        let prompts = isEvening ? inputs.eveningPrompts : inputs.morningPrompts
        return SetupMacScene(
            isNear: true,
            screen: prompts.isEmpty
                ? (isEvening ? .locked : .working) : .asking(inputs.gate, prompts),
            skyMinute: isEvening ? night : morning
        )
    }

    /// Each warning in turn, nearer to curfew every time, then the lock.
    private static func warning(_ inputs: SetupMacInputs) -> SetupMacScene {
        let stages: [WarningStage] = [
            .thirtyMinutes, .fifteenMinutes, .fiveMinutes, .twoMinutes, .oneMinute
        ]
        let index = inputs.beat % (stages.count + 1)
        guard index < stages.count else {
            return SetupMacScene(screen: .locked, skyMinute: night)
        }
        let minutes = WarningPreset.minutes(inputs.warnings)[index]
        return SetupMacScene(
            screen: .warning(stages[index], minutes: minutes),
            skyMinute: SetupSky.dayLength - Double(minutes)
        )
    }
}
