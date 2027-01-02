import CurfewKit
import Foundation

/// Post-`super.init()` wiring for `CurfewAppModel` plus the `static` seed
/// helpers the designated initialiser calls. Split from the main class so the
/// initialiser body stays within the lint budget and closure-capturing setup
/// (which must run after `super.init()`) lives in one obvious place.
@MainActor
extension CurfewAppModel {
    /// Finishes constructing the model after `super.init()`: watches for wake
    /// and clock changes on the widget's behalf, wires the idle-state
    /// callback, and installs the notification, MCP, CloudKit, and
    /// license-change wiring.
    func completeInitialization() {
        runtimeState.schedulePersistenceError = mcpGrantRecovery.scheduleError
        guard !isDemoSession else { return }
        widgetMirror?.observeSystemEvents()
        if featureFlags.widgetKitEnabled, !RuntimeEnvironment.isUnitTestHost {
            WidgetUpgradeCoordinator.live().reconcileAfterLaunchInBackground()
        }

        idleWatcher.onIdleStateChanged = { [weak self] idle in
            self?.setIdleState(idle)
        }

        reflectionState.configuration = settingsStore.loadReflectionConfiguration()
        loadSunrisePreferences()
        lastExternalPreferencesToken = externalPreferencesCoordinator.currentToken()
        seedReflectionGatesResolvedToday()
        // A relaunch that lands already inside `.working`/`.locked` (app
        // force-quit or crashed mid-session, then reopened) has no in-session
        // "previous phase" to transition from, so the tick-driven check in
        // `evaluateReflectionGates` would never see a transition and that
        // day's gate would be silently missed for good. `.dayOff` can't equal
        // either target phase, so passing it here forces the same evaluation
        // a live `→ working` / `→ locked` transition would do, without
        // duplicating that logic.
        evaluateReflectionGates(previousPhase: .dayOff)
        configureNotificationCallback()
        enableLiveProtectedWorkDetection()
        subscribeToAccessibilityTrustChanges()
        browserNativeRuntime.onOpenSettings = { [weak self] in
            self?.settingsDestination = .workBlocks
            self?.openSettings()
        }
        let tabJudge = WorkBlockJudge(
            safety: workBlockSafetySet,
            model: FoundationModelsWorkBlockJudge.make()
        )
        browserNativeRuntime.judgeTab = { change, policy in
            await tabJudge.verdict(for: change, input: WorkBlockJudgeInput(policy: policy))
        }
        if !RuntimeEnvironment.isUnitTestHost {
            browserNativeRuntime.start()
        }
    }

    /// Wires the notification manager's snooze callback and MCP request
    /// monitor back into the model after `super.init()` completes. Lifted
    /// out of the initialiser body because closures capturing `self` must
    /// run post-init.
    private func configureNotificationCallback() {
        notificationManager.onSnoozeRequested = { [weak self] in
            self?.requestNotificationSnooze()
        }
        mcpRequestMonitor.onNewRequests = { [weak self] requests in
            self?.handleNewMCPRequests(requests)
        }
        if featureFlags.mcpServerEnabled, settings.mcpEnabled {
            mcpRequestMonitor.start()
            mcpSocketServer.start()
        }
        licenseGate.loadStoredKey()

        cloudKitSyncEngine.onSettingsReceived = { [weak self] remoteSettings in
            guard let self,
                  SyncAuthorityResolver.allowsCloudKit(account: settings.accountSync) else {
                return
            }
            commitScheduleSettings(mergedSettingsApplyingRemote(remoteSettings))
        }
        cloudKitSyncEngine.onLockoutStateReceived = { [weak self] snapshot in
            guard let self,
                  SyncAuthorityResolver.allowsCloudKit(account: settings.accountSync)
            else { return }
            warningStagesFiredToday.formUnion(snapshot.warningStagesFired)
        }
        configureAccountSyncCallbacks()
        subscribeToLicenseChanges()
        reconcilePlusGatedModules()
        refreshSubscriptionLicenseIfNeeded()
    }

    private func configureAccountSyncCallbacks() {
        accountSyncEngine.onSynchronizedReceived = { [weak self] _ in
            self?.publishAccountStatusWhileAwaitingSetup()
        }
        accountSyncEngine.onWakeStatusReceived = { [weak self] update in
            self?.acceptAccountWakeStatus(update)
        }
        accountSyncEngine.onRemoteOverrideReceived = { [weak self] override in
            self?.acceptAccountRemoteOverride(override)
        }
        accountSyncEngine.onRemoteCommandResultReceived = { [weak self] result in
            self?.acceptRemoteCommandResult(result)
        }
        // Another Mac's schedule takes the same cooldown and lockout path as
        // a local edit, so sync can never loosen enforcement sooner.
        accountSyncEngine.onRemoteScheduleReceived = { [weak self] schedule in
            guard let self, schedule != settings.schedule else { return }
            // A sync poll lands between ticks, and after sleep the last tick
            // can be hours old. Stamping the request with that stale time
            // would shorten the cooldown, so read the clock first.
            currentTime = enforcementClock()
            isApplyingRemoteSchedule = true
            defer { isApplyingRemoteSchedule = false }
            queueScheduleUpdate(schedule, requestedBy: .app)
        }
        accountSyncEngine.onCheckpointSnapshotReceived = { [weak self] snapshot in
            self?.reconcileCheckpoints(with: snapshot)
        }
        accountSyncEngine.onUnlockSnapshotReceived = { [weak self] snapshot in
            self?.reconcileUnlocks(with: snapshot)
        }
        accountSyncEngine.onMorningReleasesReceived = { [weak self] releases in
            self?.acceptMorningReleases(releases)
        }
        accountSyncEngine.onWorkBlockProviderEventReceived = { [weak self] event in
            _ = self?.workBlocks.applyProviderEvent(event)
        }
    }

    /// Handles a silent CloudKit database push by pulling remote settings when
    /// CloudKit remains the active sync authority.
    func handleCloudKitRemoteNotification(_: [String: Any]) {
        guard !isDemoSession,
              SyncAuthorityResolver.allowsCloudKit(account: settings.accountSync)
        else { return }
        let localSettings = settings
        let now = currentTime
        Task { [weak self] in
            await self?.cloudKitSyncEngine.pull(
                localSettings: localSettings,
                localModifiedAt: now
            )
            self?.cloudKitSyncEngine.pullLockoutState()
        }
    }

    /// Merges a remote settings payload with the live local copy, deferring
    /// a `.weaker` schedule change when the device is currently locked.
    /// Closing M7: without this, a fast-clock device that loosens its
    /// schedule wins last-write and releases the locked device's lockout on
    /// the next sync. The C7 guard then catches it on the apply path too,
    /// but deferring at receive time keeps the local schedule in `settings`
    /// rather than silently rewriting it.
    ///
    /// Weekly limits are gated on every receipt, locked or not: a raise from
    /// another Mac waits here as a local raise would (`WeeklyLimitPolicy`).
    private func mergedSettingsApplyingRemote(_ remote: CurfewSettings) -> CurfewSettings {
        var merged = limitPolicy.gateRemote(remote, local: settings, at: currentTime)
        guard state.phase == .locked else { return merged }
        let classification = policyEngine.classifyChange(
            from: settings.schedule,
            to: remote.schedule
        )
        guard classification == .weaker else { return merged }
        merged.schedule = settings.schedule
        merged.pendingScheduleChange = PendingScheduleChange(
            proposedSchedule: remote.schedule,
            requestedAt: currentTime,
            effectiveAt: currentTime,
            classification: .weaker
        )
        return merged
    }
}
