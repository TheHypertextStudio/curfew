import CurfewKit
import Foundation

/// Docket `day_start` directive polling, fallback handling, and completion
/// acknowledgment for the Sunrise gate.
@MainActor
extension CurfewAppModel {
    func acknowledgeDocketFallback() {
        sunriseRuntime.docketFallbackAcknowledged = true
    }

    func refreshSunriseDirective() async {
        guard !isDemoSession else { return }
        if sunriseRuntime.docketDirective == nil,
           case .idle = sunriseRuntime.docketDirectiveState {
            sunriseRuntime.docketDirectiveState = .loading
        }
        let result: SunriseDocketPlanState = if let fetch = sunriseRuntime.fetchSunriseDirective {
            await fetch()
        } else {
            await fetchDefaultSunriseDirective()
        }
        sunriseRuntime.docketDirectiveState = result
        if case .connected(let directive) = result {
            sunriseRuntime.docketDirective = directive
            sunriseRuntime.docketFallbackAcknowledged = false
        }
    }

    func startSunriseDirectivePolling() {
        sunriseRuntime.docketPollTask?.cancel()
        sunriseRuntime.docketPollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await refreshSunriseDirective()
                if case .connected(let directive) = sunriseRuntime.docketDirectiveState,
                   directive.isDayStartOpen {
                    return
                }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    func stopSunriseDirectivePolling() {
        sunriseRuntime.docketPollTask?.cancel()
        sunriseRuntime.docketPollTask = nil
    }

    func acknowledgeObservedDirective() {
        guard !isDemoSession, let directive = sunriseRuntime.docketDirective else { return }
        if let ack = sunriseRuntime.acknowledgeSunriseDirective {
            Task { await ack(directive) }
            return
        }
        Task {
            let store = DocketCredentialStore(purpose: .browserPolicy)
            guard let tokens = try? store.load() else { return }
            let oauth = DocketOAuthClient(store: store, purpose: .browserPolicy)
            let transport = DocketMCPHTTPTransport()
            let ack = DocketDirectiveAcknowledgment(
                directiveId: directive.directiveId,
                appliedPosture: directive.posture,
                enforced: true,
                note: "Sunrise gate completed."
            )
            do {
                let token: String = tokens.expiresAt > currentTime.addingTimeInterval(30)
                    ? tokens.accessToken
                    : try await oauth.refresh(now: currentTime).accessToken
                try await transport.acknowledgeDirective(ack, accessToken: token)
            } catch {
                NSLog("Curfew directive acknowledgment skipped: %@", error.localizedDescription)
            }
        }
    }

    private func fetchDefaultSunriseDirective() async -> SunriseDocketPlanState {
        let store = DocketCredentialStore(purpose: .browserPolicy)
        let tokens: DocketOAuthTokens?
        do {
            tokens = try store.load()
        } catch {
            return .notConnected
        }
        guard let tokens else { return .notConnected }
        let oauth = DocketOAuthClient(store: store, purpose: .browserPolicy)
        let transport = DocketMCPHTTPTransport()
        do {
            let token: String = tokens.expiresAt > currentTime.addingTimeInterval(30)
                ? tokens.accessToken
                : try await oauth.refresh(now: currentTime).accessToken
            let directive = try await transport.readDirective(accessToken: token)
            return .connected(directive)
        } catch DocketClientError.unauthorized {
            do {
                await transport.resetSession()
                let refreshed = try await oauth.refresh(now: currentTime)
                let directive = try await transport.readDirective(
                    accessToken: refreshed.accessToken
                )
                return .connected(directive)
            } catch {
                return .unavailable("Docket session expired. Sign in again or continue.")
            }
        } catch {
            return .unavailable("Docket is unreachable right now.")
        }
    }
}
