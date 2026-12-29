import { normalizeDestination } from './destination';
import type {
  BrowserDestinationScope,
  BrowserPolicySnapshot,
  BrowserWorkBlock,
  NativeResponse,
  NormalizedDestination,
} from './protocol';
import { connectionFromError, type AppConnection, type ExtensionStatus } from './connection';
import {
  buildDynamicRules,
  buildFailClosedRules,
  type DynamicRule,
  workBlockHasEnded,
} from './rules';

const policyKey = 'browserPolicy';
const policyRevisionKey = 'browserPolicyRevision';
const policyTransitionKey = 'browserPolicyTransition';
const workBlockDeniedScopesKey = 'workBlockDeniedScopes';
const requestKeyPrefix = 'browserRequest:';
/** Remembers which blocked page stands in for a tab that was left open. */
const blockerTabKeyPrefix = 'blockerTab:';
const requestLifetimeMilliseconds = 2 * 60 * 1_000;
const answerLimitBytes = 8_192;
const maximumAnswerCharacters = 1_000;
const invalidJustificationReason = 'Justification must contain 20 to 1,000 characters.';
const invalidChallengeAnswerReason = 'Challenge answer must contain 1 to 1,000 characters.';
const textEncoder = new TextEncoder();

export interface BrowserStorageDependency {
  get(keys: string | string[] | null): Promise<Record<string, unknown>>;
  set(items: Record<string, unknown>): Promise<void>;
  remove(keys: string | string[]): Promise<void>;
}

export interface BrowserRuleID {
  id: number;
}

export interface BrowserDynamicRulesUpdate {
  removeRuleIds: number[];
  addRules: DynamicRule[];
}

export interface BrowserRegexSupportOptions {
  regex: string;
  isCaseSensitive: boolean;
}

export interface BrowserRegexSupportResult {
  isSupported: boolean;
}

export interface BrowserDynamicRulesDependency {
  get(): Promise<BrowserRuleID[]>;
  replace(update: BrowserDynamicRulesUpdate): Promise<void>;
  isRegexSupported(options: BrowserRegexSupportOptions): Promise<BrowserRegexSupportResult>;
}

export interface BrowserTabURLUpdate {
  url: string;
}

export interface BrowserTabsDependency {
  update(tabId: number, update: BrowserTabURLUpdate): Promise<void>;
  /** Resolves to null once the tab is closed. */
  get(tabId: number): Promise<OpenTab | null>;
  /** The tab in front in each window. */
  active(): Promise<OpenTab[]>;
  /** Opens a page in front, right after the given tab. */
  openAfter(tab: OpenTab, url: string): Promise<number>;
  activate(tabId: number): Promise<void>;
  close(tabId: number): Promise<void>;
}

export interface BrowserNativeDependency {
  send(hostName: string, request: Record<string, unknown>): Promise<unknown>;
}

export interface BrowserExpiryDependency {
  schedule(date: Date | null): Promise<void>;
}

export interface BrowserRefreshDependency {
  scheduleRecurring(periodMinutes: number): Promise<void>;
}

export interface BrowserControllerDependencies {
  storage: BrowserStorageDependency;
  dynamicRules: BrowserDynamicRulesDependency;
  tabs: BrowserTabsDependency;
  native: BrowserNativeDependency;
  expiry: BrowserExpiryDependency;
  refresh: BrowserRefreshDependency;
  extensionURL(path: string): string;
  now(): Date;
  randomID(): string;
  /** The profile's random key, sent with each heartbeat when present. */
  profileKey?(): Promise<string>;
  nativeHostName: string;
  /** The name a site gives itself, so the blocked page can say "YouTube" for youtube.com. */
  siteName?(origin: string): Promise<string | null>;
}

export interface OpenTab {
  id: number;
  windowId: number;
  index: number;
  active: boolean;
  url?: string;
  /** Set while the tab is on its way to another page. */
  pendingUrl?: string;
}

export interface NavigationError {
  tabId: number;
  frameId: number;
  error: string;
  url: string;
}

export interface NavigationCommitted {
  tabId: number;
  frameId: number;
  url: string;
}

export type BrowserReviewOutcome =
  | { status: 'grant' }
  | { status: 'challenge'; question: string }
  | { status: 'deny'; reason: string }
  | { status: 'stale_session' }
  | { status: 'host_failure' }
  | { status: 'expired' }
  | { status: 'invalid_answer'; reason: string };

export function readNativeResponse(
  value: unknown,
  requestID: string,
  type: NativeResponse['type'],
): NativeResponse {
  if (
    !isRecord(value) ||
    value.schemaVersion !== 'browser-host/1' ||
    value.requestId !== requestID ||
    value.type !== type ||
    !hasValidDate(value.generatedAt)
  ) {
    throw new Error('The native host returned an invalid response');
  }
  if ('policy' in value && value.policy !== undefined && !isPolicy(value.policy)) {
    throw new Error('The native host returned an invalid policy');
  }
  if ('result' in value && value.result !== undefined) {
    if (
      !isRecord(value.result) ||
      !['grant', 'challenge', 'deny'].includes(String(value.result.decision)) ||
      typeof value.result.reason !== 'string' ||
      ('scope' in value.result &&
        value.result.scope !== undefined &&
        !isScope(value.result.scope)) ||
      ('question' in value.result &&
        value.result.question !== undefined &&
        typeof value.result.question !== 'string')
    ) {
      throw new Error('The native host returned an invalid review');
    }
  }
  if ('error' in value && value.error !== undefined && typeof value.error !== 'string') {
    throw new Error('The native host returned an invalid error');
  }
  if (
    'policyRevision' in value &&
    value.policyRevision !== undefined &&
    (typeof value.policyRevision !== 'string' ||
      value.policyRevision.length === 0 ||
      value.policyRevision.length > 128)
  ) {
    throw new Error('The native host returned an invalid policy revision');
  }
  return value as unknown as NativeResponse;
}

export class BrowserPolicyController {
  private policyOperations: Promise<void> = Promise.resolve();
  private navigationOwners = new Map<number, NavigationOwnership>();
  private connection: AppConnection = 'unanswered';
  private openTabChecks = new Set<number>();
  private policyGeneration = 0;
  private policyUpdatesInFlight = 0;

  constructor(private readonly dependencies: BrowserControllerDependencies) {}

  async initialize(): Promise<void> {
    try {
      await this.dependencies.refresh.scheduleRecurring(0.5);
    } catch {
      // A failed alarm must not prevent the immediate policy refresh below.
    }
    await this.serializePolicyOperation(async () => {
      try {
        const interruptedTransition = await this.recoverInterruptedPolicyTransition();
        const cached = interruptedTransition ? null : await this.readPolicy();
        await this.pruneStoredRequests(cached?.sessionID);
        if (cached !== null) {
          await this.cachePolicy(cached);
        }
      } catch {
        try {
          const dynamicRules = await this.dependencies.dynamicRules.get();
          await this.dependencies.dynamicRules.replace({
            removeRuleIds: dynamicRules.map((rule) => rule.id),
            addRules: buildFailClosedRules(),
          });
        } catch {
          // Chrome keeps its last persisted DNR rules when rule recovery is unavailable.
        }
      }
    });
    await this.refreshPolicy();
  }

  async refreshPolicy(): Promise<void> {
    await this.serializePolicyOperation(async () => {
      const requestID = this.dependencies.randomID();
      try {
        const response = readNativeResponse(
          await this.dependencies.native.send(this.dependencies.nativeHostName, {
            schemaVersion: 'browser-host/1',
            requestId: requestID,
            type: 'get_policy',
          }),
          requestID,
          'get_policy',
        );
        // Curfew that has not published rules yet still answers, so it is connected.
        this.connection =
          response.error === undefined || response.error === 'policy_unavailable'
            ? 'connected'
            : 'unanswered';
        if (response.error !== undefined) {
          return;
        }
        await this.cachePolicy(
          response.policy ?? null,
          this.dependencies.now(),
          response.policyRevision,
        );
        await this.sendHeartbeat();
      } catch (error) {
        this.connection = connectionFromError(error);
        // The cached dynamic rules remain authoritative while Curfew is unavailable.
      }
    });
  }

  /** Asks Curfew again, then says whether it answered and what is limited now. */
  async getStatus(): Promise<ExtensionStatus> {
    await this.refreshPolicy();
    const policy = await this.readPolicy();
    const now = this.dependencies.now();
    if (policy === null || workBlockHasEnded(policy, now)) {
      return { connection: this.connection, limits: null };
    }
    const { workBlock, breakEndsAt } = policy;
    return {
      connection: this.connection,
      limits: {
        title: workBlock?.title ?? policy.task.title,
        kind: workBlock === undefined ? 'task' : 'block',
        ...(workBlock?.startedAt === undefined ? {} : { startedAt: workBlock.startedAt }),
        ...(workBlock?.endsAt === undefined ? {} : { endsAt: workBlock.endsAt }),
        ...(breakEndsAt !== null && Date.parse(breakEndsAt) > now.getTime() ? { breakEndsAt } : {}),
      },
    };
  }

  get isConnected(): boolean {
    return this.connection === 'connected';
  }

  async cachePolicy(
    policy: BrowserPolicySnapshot | null,
    at = this.dependencies.now(),
    revision?: string,
  ): Promise<void> {
    this.policyGeneration += 1;
    this.policyUpdatesInFlight += 1;
    try {
      await this.installCachedPolicy(policy, at, revision);
    } finally {
      this.policyUpdatesInFlight -= 1;
    }
  }

  private async installCachedPolicy(
    policy: BrowserPolicySnapshot | null,
    at: Date,
    revision?: string,
  ): Promise<void> {
    await this.dependencies.storage.set({ [policyTransitionKey]: true });
    const dynamicRules = await this.dependencies.dynamicRules.get();
    const storedDenials = await this.readStoredWorkBlockDenials();
    const denials =
      policy !== null &&
      policy.workBlock !== undefined &&
      storedDenials !== null &&
      storedDenials.sessionID === policy.sessionID
        ? storedDenials.entries
        : [];
    const rules = buildDynamicRules(
      policy,
      at,
      denials.map((entry) => entry.scope),
    );
    const failClosed = buildFailClosedRules();
    const installedRuleIDs = dynamicRules.map((rule) => rule.id);
    if (policy === null) {
      await this.dependencies.dynamicRules.replace({
        removeRuleIds: installedRuleIDs,
        addRules: [],
      });
    } else {
      const includesBaseBlock = rules.some((rule) => rule.id === failClosed[0].id);
      const regexRules = rules.filter((rule) => rule.id !== failClosed[0].id);
      if (includesBaseBlock) {
        const baseBlockIsInstalled = dynamicRules.some((rule) => rule.id === failClosed[0].id);
        if (!baseBlockIsInstalled) {
          await this.dependencies.dynamicRules.replace({
            removeRuleIds: installedRuleIDs,
            addRules: failClosed,
          });
        }
        if (rules.length <= 1_000 && (await this.supportsEveryRegex(regexRules))) {
          try {
            await this.dependencies.dynamicRules.replace({
              removeRuleIds: baseBlockIsInstalled
                ? installedRuleIDs
                : failClosed.map((rule) => rule.id),
              addRules: rules,
            });
          } catch {
            if (baseBlockIsInstalled) {
              await this.dependencies.dynamicRules.replace({
                removeRuleIds: installedRuleIDs,
                addRules: failClosed,
              });
            }
          }
        } else if (baseBlockIsInstalled) {
          await this.dependencies.dynamicRules.replace({
            removeRuleIds: installedRuleIDs,
            addRules: failClosed,
          });
        }
      } else if (rules.length <= 1_000 && (await this.supportsEveryRegex(regexRules))) {
        try {
          await this.dependencies.dynamicRules.replace({
            removeRuleIds: installedRuleIDs,
            addRules: rules,
          });
        } catch {
          await this.dependencies.dynamicRules.replace({
            removeRuleIds: installedRuleIDs,
            addRules: failClosed,
          });
        }
      } else {
        await this.dependencies.dynamicRules.replace({
          removeRuleIds: installedRuleIDs,
          addRules: failClosed,
        });
      }
    }
    if (policy === null) {
      await this.dependencies.storage.remove([policyKey, workBlockDeniedScopesKey]);
      if (revision !== undefined) {
        await this.dependencies.storage.set({ [policyRevisionKey]: revision });
      }
    } else {
      if (
        policy.workBlock === undefined ||
        (storedDenials !== null && storedDenials.sessionID !== policy.sessionID)
      ) {
        await this.dependencies.storage.remove(workBlockDeniedScopesKey);
      }
      await this.dependencies.storage.set({
        [policyKey]: policy,
        ...(revision === undefined ? {} : { [policyRevisionKey]: revision }),
      });
    }
    await this.dependencies.storage.remove(policyTransitionKey);
    await this.pruneStoredRequests(policy?.sessionID, at);
    await this.scheduleNextExpiry(policy, at);
  }

  async rebuildForExpiry(at = this.dependencies.now()): Promise<void> {
    await this.serializePolicyOperation(async () => {
      await this.cachePolicy(await this.readPolicy(), at);
    });
  }

  async handleNavigationError(details: NavigationError): Promise<void> {
    if (details.frameId !== 0 || !details.error.endsWith('ERR_BLOCKED_BY_CLIENT')) {
      return;
    }
    let destination: NormalizedDestination;
    try {
      destination = normalizeDestination(details.url);
    } catch {
      return;
    }
    const owner: NavigationOwnership = { url: details.url };
    this.navigationOwners.set(details.tabId, owner);
    const isCurrent = () => this.navigationOwners.get(details.tabId) === owner;
    let redirected = false;
    try {
      const policy = await this.readPolicy();
      if (!isCurrent() || policy === null) {
        return;
      }
      const createdAt = this.dependencies.now();
      if (policyAllows(policy, destination, createdAt)) {
        return;
      }
      await this.discardStoredRequestsForTab(details.tabId, undefined, owner);
      if (!isCurrent()) {
        return;
      }
      const id = this.dependencies.randomID();
      owner.requestID = id;
      let judgeReason: string | undefined;
      if (policy.workBlock !== undefined) {
        const cached = await this.findWorkBlockDenial(policy.sessionID, destination);
        if (!isCurrent()) {
          return;
        }
        judgeReason = cached?.reason;
      }
      const request: StoredBrowserRequest = {
        id,
        tabId: details.tabId,
        originalURL: details.url,
        destination,
        sessionID: policy.sessionID,
        task: policy.task,
        ...(policy.workBlock === undefined ? {} : { workBlock: policy.workBlock }),
        ...(judgeReason === undefined ? {} : { judgeReason }),
        challengeIssued: false,
        createdAt: createdAt.toISOString(),
        expiresAt: new Date(createdAt.getTime() + requestLifetimeMilliseconds).toISOString(),
      };
      await this.dependencies.storage.set({ [`${requestKeyPrefix}${id}`]: request });
      if (!isCurrent()) {
        return;
      }
      await this.scheduleNextExpiry(policy, createdAt);
      const generation = this.policyGeneration;
      const currentPolicy = await this.readPolicy();
      if (
        !isCurrent() ||
        generation !== this.policyGeneration ||
        this.policyUpdatesInFlight > 0 ||
        currentPolicy === null ||
        currentPolicy.sessionID !== policy.sessionID ||
        policyAllows(currentPolicy, destination, this.dependencies.now())
      ) {
        return;
      }
      await this.dependencies.tabs.update(details.tabId, { url: this.blockerURL(id) });
      redirected = true;
    } finally {
      delete owner.url;
      if (!redirected && owner.requestID !== undefined) {
        await this.dependencies.storage.remove(`${requestKeyPrefix}${owner.requestID}`);
        delete owner.requestID;
      }
    }
  }

  /**
   * Judges a top-level page after it commits during a work block so sites never
   * hit a pre-load block screen on first visit. Allowed sites stay open; denied
   * verdicts add a block rule for later visits and redirect this tab. Transport
   * failures block this tab without caching a deny rule.
   */
  async handleNavigationCommitted(details: NavigationCommitted): Promise<void> {
    if (details.frameId !== 0) {
      return;
    }
    let destination: NormalizedDestination;
    try {
      destination = normalizeDestination(details.url);
    } catch {
      return;
    }
    const owner: NavigationOwnership = {
      url: details.url,
      judgedOrigin: destination.origin,
    };
    this.navigationOwners.set(details.tabId, owner);
    const isCurrent = () => this.navigationOwners.get(details.tabId) === owner;
    let redirected = false;
    try {
      const policy = await this.readPolicy();
      if (!isCurrent() || policy === null || policy.workBlock === undefined) {
        return;
      }
      const createdAt = this.dependencies.now();
      if (policyAllows(policy, destination, createdAt)) {
        return;
      }
      const denial = await this.findOrJudgeDenial(policy, destination, isCurrent);
      if (denial === null || !isCurrent()) {
        return;
      }
      const judgeReason = denial.reason;
      await this.discardStoredRequestsForTab(details.tabId, undefined, owner);
      if (!isCurrent()) {
        return;
      }
      const id = this.dependencies.randomID();
      owner.requestID = id;
      const request: StoredBrowserRequest = {
        id,
        tabId: details.tabId,
        originalURL: details.url,
        destination,
        sessionID: policy.sessionID,
        task: policy.task,
        workBlock: policy.workBlock,
        ...(judgeReason === undefined ? {} : { judgeReason }),
        challengeIssued: false,
        createdAt: createdAt.toISOString(),
        expiresAt: new Date(createdAt.getTime() + requestLifetimeMilliseconds).toISOString(),
      };
      await this.dependencies.storage.set({ [`${requestKeyPrefix}${id}`]: request });
      if (!isCurrent()) {
        return;
      }
      await this.scheduleNextExpiry(policy, createdAt);
      const generation = this.policyGeneration;
      const currentPolicy = await this.readPolicy();
      if (
        !isCurrent() ||
        generation !== this.policyGeneration ||
        this.policyUpdatesInFlight > 0 ||
        currentPolicy === null ||
        currentPolicy.sessionID !== policy.sessionID ||
        policyAllows(currentPolicy, destination, this.dependencies.now())
      ) {
        return;
      }
      await this.dependencies.tabs.update(details.tabId, { url: this.blockerURL(id) });
      redirected = true;
    } finally {
      delete owner.url;
      delete owner.judgedOrigin;
      if (!redirected && owner.requestID !== undefined) {
        await this.dependencies.storage.remove(`${requestKeyPrefix}${owner.requestID}`);
        delete owner.requestID;
      }
    }
  }

  /** Checks the tab in front of each window, for a block that starts or a break that ends. */
  async checkActiveTabs(): Promise<void> {
    const policy = await this.readPolicy();
    if (policy?.workBlock === undefined) {
      return;
    }
    const tabs = await this.dependencies.tabs.active();
    await Promise.all(tabs.map((tab) => this.checkOpenTab(tab.id)));
  }

  /**
   * Judges a page that was already loaded, so a site opened before a work block
   * is blocked as soon as it is in front. The page may hold unsaved work, such
   * as a half-written form, so its tab is never navigated: the blocked page
   * opens in a tab beside it instead.
   */
  async checkOpenTab(tabId: number): Promise<void> {
    if (this.openTabChecks.has(tabId)) {
      return;
    }
    this.openTabChecks.add(tabId);
    try {
      const tab = await this.dependencies.tabs.get(tabId);
      const policy = await this.readPolicy();
      if (tab === null || !tab.active || tab.url === undefined || policy?.workBlock === undefined) {
        return;
      }
      // A page that is still loading is judged when it commits.
      if (
        tab.pendingUrl !== undefined ||
        this.navigationOwners.get(tabId)?.judgedOrigin !== undefined
      ) {
        return;
      }
      let destination: NormalizedDestination;
      try {
        destination = normalizeDestination(tab.url);
      } catch {
        return;
      }
      if (policyAllows(policy, destination, this.dependencies.now())) {
        return;
      }
      const denial = await this.findOrJudgeDenial(
        policy,
        destination,
        () => this.navigationOwners.get(tabId)?.judgedOrigin === undefined,
      );
      if (denial === null) {
        return;
      }
      const current = await this.dependencies.tabs.get(tabId);
      const currentPolicy = await this.readPolicy();
      if (
        current === null ||
        !current.active ||
        current.url === undefined ||
        current.pendingUrl !== undefined ||
        !isOnOrigin(current.url, destination.origin) ||
        this.navigationOwners.get(tabId)?.judgedOrigin !== undefined ||
        currentPolicy?.workBlock === undefined ||
        currentPolicy.sessionID !== policy.sessionID ||
        policyAllows(currentPolicy, destination, this.dependencies.now())
      ) {
        return;
      }
      await this.blockBesideOpenTab(
        current,
        current.url,
        destination,
        currentPolicy,
        denial.reason,
      );
    } finally {
      this.openTabChecks.delete(tabId);
    }
  }

  private async blockBesideOpenTab(
    tab: OpenTab,
    url: string,
    destination: NormalizedDestination,
    policy: BrowserPolicySnapshot,
    judgeReason: string | undefined,
  ): Promise<void> {
    const createdAt = this.dependencies.now();
    const blockerTab = await this.openBlockerTab(tab.id);
    if (blockerTab?.url !== undefined) {
      const shown = await this.readStoredRequest(
        new URL(blockerTab.url).searchParams.get('request') ?? '',
      );
      if (
        shown?.keptTabId === tab.id &&
        shown.sessionID === policy.sessionID &&
        shown.destination.origin === destination.origin
      ) {
        await this.dependencies.tabs.activate(blockerTab.id);
        return;
      }
    }
    const id = this.dependencies.randomID();
    const key = `${requestKeyPrefix}${id}`;
    const request: StoredBrowserRequest = {
      id,
      // The blocked page asks for its request as soon as it loads, so the
      // request is stored before Chrome has given the new tab an ID.
      tabId: -1,
      keptTabId: tab.id,
      originalURL: url,
      destination,
      sessionID: policy.sessionID,
      task: policy.task,
      ...(policy.workBlock === undefined ? {} : { workBlock: policy.workBlock }),
      ...(judgeReason === undefined ? {} : { judgeReason }),
      challengeIssued: false,
      createdAt: createdAt.toISOString(),
      expiresAt: new Date(createdAt.getTime() + requestLifetimeMilliseconds).toISOString(),
    };
    await this.dependencies.storage.set({ [key]: request });
    try {
      let blockerTabId: number;
      if (blockerTab === null) {
        blockerTabId = await this.dependencies.tabs.openAfter(tab, this.blockerURL(id));
      } else {
        blockerTabId = blockerTab.id;
        await this.dependencies.tabs.update(blockerTabId, { url: this.blockerURL(id) });
        await this.dependencies.tabs.activate(blockerTabId);
      }
      await this.dependencies.storage.set({
        [key]: { ...request, tabId: blockerTabId },
        [`${blockerTabKeyPrefix}${tab.id}`]: blockerTabId,
      });
    } catch {
      await this.dependencies.storage.remove(key);
      return;
    }
    await this.scheduleNextExpiry(policy, createdAt);
  }

  /**
   * The blocked page already standing beside a kept tab. Requests expire after
   * two minutes, so this outlives them and stops blocked pages from piling up.
   */
  private async openBlockerTab(keptTabId: number): Promise<OpenTab | null> {
    const key = `${blockerTabKeyPrefix}${keptTabId}`;
    const blockerTabId = (await this.dependencies.storage.get(key))[key];
    if (typeof blockerTabId !== 'number') {
      return null;
    }
    const tab = await this.dependencies.tabs.get(blockerTabId);
    return tab?.url?.startsWith(this.dependencies.extensionURL('blocker.html')) ? tab : null;
  }

  /** Returns to the page a request blocked, keeping whatever is in a tab that stayed open. */
  private async reopen(request: StoredBrowserRequest): Promise<void> {
    if (request.keptTabId !== undefined) {
      const kept = await this.dependencies.tabs.get(request.keptTabId);
      if (kept?.url !== undefined && isOnOrigin(kept.url, request.destination.origin)) {
        await this.dependencies.tabs.activate(request.keptTabId);
        await this.dependencies.tabs.close(request.tabId);
        return;
      }
    }
    await this.dependencies.tabs.update(request.tabId, { url: request.originalURL });
  }

  /** Why a work block denies a site, or null when it allows it or the caller moved on. */
  private async findOrJudgeDenial(
    policy: BrowserPolicySnapshot,
    destination: NormalizedDestination,
    isCurrent: () => boolean,
  ): Promise<{ reason?: string } | null> {
    const cached = await this.findWorkBlockDenial(policy.sessionID, destination);
    if (cached !== null || !isCurrent()) {
      return cached;
    }
    const verdict = await this.judgeDestination(policy, destination);
    if (verdict.decision === 'grant' || !isCurrent()) {
      return null;
    }
    if (verdict.cacheable) {
      await this.recordWorkBlockDenial(
        policy.sessionID,
        { kind: 'origin', origin: destination.origin },
        verdict.reason,
      );
    }
    return { reason: verdict.reason };
  }

  private async readStoredWorkBlockDenials(): Promise<StoredWorkBlockDenials | null> {
    const stored = (await this.dependencies.storage.get(workBlockDeniedScopesKey))[
      workBlockDeniedScopesKey
    ];
    return isStoredWorkBlockDenials(stored) ? stored : null;
  }

  private async findWorkBlockDenial(
    sessionID: string,
    destination: NormalizedDestination,
  ): Promise<StoredWorkBlockDenial | null> {
    const stored = await this.readStoredWorkBlockDenials();
    if (stored === null || stored.sessionID !== sessionID) {
      return null;
    }
    return stored.entries.find((entry) => scopeAllows(entry.scope, destination)) ?? null;
  }

  private async recordWorkBlockDenial(
    sessionID: string,
    scope: BrowserDestinationScope,
    reason?: string,
  ): Promise<void> {
    await this.serializePolicyOperation(async () => {
      const currentPolicy = await this.readPolicy();
      if (
        currentPolicy === null ||
        currentPolicy.sessionID !== sessionID ||
        currentPolicy.workBlock === undefined
      ) {
        return;
      }
      const existing = await this.readStoredWorkBlockDenials();
      const entries =
        existing !== null && existing.sessionID === sessionID ? [...existing.entries] : [];
      const key =
        scope.kind === 'origin'
          ? `origin:${scope.origin}`
          : `path_prefix:${scope.origin}:${scope.path}`;
      const matchIndex = entries.findIndex((entry) => {
        const entryKey =
          entry.scope.kind === 'origin'
            ? `origin:${entry.scope.origin}`
            : `path_prefix:${entry.scope.origin}:${entry.scope.path}`;
        return entryKey === key;
      });
      const updated: StoredWorkBlockDenial = {
        scope,
        ...(reason === undefined ? {} : { reason }),
      };
      if (matchIndex >= 0) {
        entries[matchIndex] = updated;
      } else {
        entries.push(updated);
      }
      await this.dependencies.storage.set({
        [workBlockDeniedScopesKey]: { sessionID, entries },
      });
      await this.cachePolicy(currentPolicy);
    });
  }

  /**
   * Asks Curfew's on-device judge whether a site outside the work block's
   * list belongs to the work. A grant arrives with a policy that already
   * allows the site. Explicit denials are cacheable; host or transport errors
   * still close the tab without caching.
   */
  private async judgeDestination(
    policy: BrowserPolicySnapshot,
    destination: NormalizedDestination,
  ): Promise<{ decision: 'grant' } | { decision: 'deny'; reason?: string; cacheable: boolean }> {
    const requestID = this.dependencies.randomID();
    const request: Record<string, unknown> = {
      schemaVersion: 'browser-host/1',
      requestId: requestID,
      type: 'judge_destination',
      sessionId: policy.sessionID,
      destination,
      ...(this.dependencies.profileKey === undefined
        ? {}
        : { profileKey: await this.dependencies.profileKey() }),
    };
    try {
      const response = readNativeResponse(
        await this.dependencies.native.send(this.dependencies.nativeHostName, request),
        requestID,
        'judge_destination',
      );
      if (response.error !== undefined || response.result === undefined) {
        return { decision: 'deny', reason: response.error, cacheable: false };
      }
      if (response.result.decision !== 'grant') {
        return { decision: 'deny', reason: response.result.reason, cacheable: true };
      }
      if (
        response.policy === undefined ||
        response.policy.sessionID !== policy.sessionID ||
        !policyAllows(response.policy, destination, this.dependencies.now())
      ) {
        return { decision: 'deny', reason: response.result.reason, cacheable: false };
      }
      await this.serializePolicyOperation(() => this.cachePolicy(response.policy!));
      return { decision: 'grant' };
    } catch {
      return { decision: 'deny', cacheable: false };
    }
  }

  async handleTabClosed(tabId: number): Promise<void> {
    const owner: NavigationOwnership = {};
    this.navigationOwners.set(tabId, owner);
    try {
      await this.dependencies.storage.remove(`${blockerTabKeyPrefix}${tabId}`);
      await this.discardStoredRequestsForTab(tabId, undefined, owner);
      await this.scheduleNextExpiry(await this.readPolicy(), this.dependencies.now());
    } finally {
      if (this.navigationOwners.get(tabId) === owner) {
        this.navigationOwners.delete(tabId);
      }
    }
  }

  async handleTabURLChanged(tabId: number, url: string): Promise<void> {
    const pending = this.navigationOwners.get(tabId);
    // A page may rewrite its own address while it is judged, as YouTube does.
    // The verdict covers the site, so it still applies. Loading another page
    // commits and starts its own judgment.
    if (pending?.judgedOrigin !== undefined && isOnOrigin(url, pending.judgedOrigin)) {
      return;
    }
    const owner: NavigationOwnership = pending?.url === url ? pending : {};
    this.navigationOwners.set(tabId, owner);
    const discarded = await this.discardStoredRequestsForTab(tabId, url, owner);
    if (discarded) {
      await this.scheduleNextExpiry(await this.readPolicy(), this.dependencies.now());
    }
  }

  async getBlockerContext(requestID: string): Promise<{
    taskTitle: string;
    hostname: string;
    url: string;
    siteName?: string;
    question: string;
    challengeQuestion?: string;
    workBlock?: BrowserWorkBlock;
    judgeReason?: string;
  } | null> {
    const request = await this.readStoredRequest(requestID);
    if (request === null) {
      return null;
    }
    const hostname = new URL(request.destination.origin).hostname;
    const siteName = (await this.dependencies.siteName?.(request.destination.origin)) ?? null;
    const named = siteName === null ? {} : { siteName };
    if (request.workBlock !== undefined) {
      return {
        taskTitle: request.workBlock.title,
        hostname,
        url: linkToCopy(request.originalURL),
        ...named,
        question: '',
        workBlock: request.workBlock,
        ...(request.judgeReason === undefined ? {} : { judgeReason: request.judgeReason }),
      };
    }
    return {
      taskTitle: request.task.title,
      hostname,
      url: linkToCopy(request.originalURL),
      ...named,
      question: `What will you do on ${siteName ?? hostname}, and what will you produce for ${request.task.title}?`,
      ...(request.challengeQuestion === undefined
        ? {}
        : { challengeQuestion: request.challengeQuestion }),
    };
  }

  async reviewDestination(input: {
    requestID: string;
    justification?: string;
    challengeAnswer?: string;
  }): Promise<BrowserReviewOutcome> {
    const prepared = await this.serializePolicyOperation<
      PreparedBrowserReview | BrowserReviewOutcome
    >(async () => {
      const request = await this.readStoredRequest(input.requestID);
      if (request === null) {
        return { status: 'expired' } as const;
      }
      const policy = await this.readPolicy();
      if (policy === null || policy.sessionID !== request.sessionID) {
        await this.removeStoredRequest(input.requestID, policy);
        return { status: 'stale_session' } as const;
      }
      let justification: string;
      let challengeAnswer: string | undefined;
      if (request.challengeIssued) {
        challengeAnswer =
          input.challengeAnswer === undefined
            ? undefined
            : (normalizedAnswer(input.challengeAnswer, 1) ?? undefined);
        if (challengeAnswer === undefined) {
          return {
            status: 'invalid_answer',
            reason: invalidChallengeAnswerReason,
          } as const;
        }
        justification = request.originalJustification!;
      } else {
        justification =
          input.justification === undefined
            ? ''
            : (normalizedAnswer(input.justification, 20) ?? '');
        if (justification.length === 0 || input.challengeAnswer !== undefined) {
          return {
            status: 'invalid_answer',
            reason: invalidJustificationReason,
          } as const;
        }
      }

      const nativeRequestID = this.dependencies.randomID();
      const nativeRequest: Record<string, unknown> = {
        schemaVersion: 'browser-host/1',
        requestId: nativeRequestID,
        type: 'review_destination',
        sessionId: request.sessionID,
        destination: request.destination,
        justification,
      };
      if (challengeAnswer !== undefined && request.challengeIssued) {
        nativeRequest.challengeAnswer = challengeAnswer;
      }
      return {
        request,
        nativeRequestID,
        nativeRequest,
        justification,
      } satisfies PreparedBrowserReview;
    });
    if ('status' in prepared) {
      return prepared;
    }

    let response: NativeResponse;
    try {
      response = readNativeResponse(
        await this.dependencies.native.send(
          this.dependencies.nativeHostName,
          prepared.nativeRequest,
        ),
        prepared.nativeRequestID,
        'review_destination',
      );
    } catch {
      return { status: 'host_failure' };
    }
    return this.serializePolicyOperation(() =>
      this.applyReviewResponse(input.requestID, prepared.request, prepared.justification, response),
    );
  }

  private async applyReviewResponse(
    requestID: string,
    request: StoredBrowserRequest,
    justification: string,
    response: NativeResponse,
  ): Promise<BrowserReviewOutcome> {
    const currentPolicy = await this.readPolicy();
    if (currentPolicy === null || currentPolicy.sessionID !== request.sessionID) {
      await this.removeStoredRequest(requestID, currentPolicy);
      return { status: 'stale_session' };
    }
    const storedRequest = await this.readStoredRequest(requestID);
    if (storedRequest === null) {
      return { status: 'expired' };
    }
    if (response.policy !== undefined && response.policy.sessionID !== request.sessionID) {
      await this.cachePolicy(response.policy);
      await this.removeStoredRequest(requestID, response.policy);
      return { status: 'stale_session' };
    }
    if (response.policy !== undefined) {
      await this.cachePolicy(response.policy);
    }
    if (response.error !== undefined || response.result === undefined) {
      return { status: 'host_failure' };
    }
    if (response.result.decision === 'challenge') {
      if (!response.result.question) {
        return { status: 'host_failure' };
      }
      if (storedRequest.challengeIssued) {
        await this.removeStoredRequest(requestID, response.policy ?? currentPolicy);
        return { status: 'deny', reason: response.result.reason };
      }
      await this.dependencies.storage.set({
        [`${requestKeyPrefix}${requestID}`]: {
          ...storedRequest,
          challengeIssued: true,
          challengeQuestion: response.result.question,
          originalJustification: justification,
        },
      });
      return { status: 'challenge', question: response.result.question };
    }
    if (response.result.decision === 'deny') {
      await this.removeStoredRequest(requestID, response.policy ?? currentPolicy);
      return { status: 'deny', reason: response.result.reason };
    }
    if (
      response.policy === undefined ||
      response.result.scope === undefined ||
      !scopeAllows(response.result.scope, storedRequest.destination) ||
      !policyAllows(response.policy, storedRequest.destination, this.dependencies.now())
    ) {
      return { status: 'host_failure' };
    }

    await this.removeStoredRequest(requestID, response.policy);
    await this.reopen(storedRequest);
    return { status: 'grant' };
  }

  /**
   * Spends the running work block's one break from its blocked page. Curfew
   * answers with a policy whose break opens every site, so the tab returns to
   * the page that was blocked.
   */
  /** Asks Curfew to open its Settings on Work blocks; false when Curfew did not answer. */
  async openSettings(): Promise<boolean> {
    const nativeRequestID = this.dependencies.randomID();
    try {
      const response = readNativeResponse(
        await this.dependencies.native.send(this.dependencies.nativeHostName, {
          schemaVersion: 'browser-host/1',
          requestId: nativeRequestID,
          type: 'open_settings',
        }),
        nativeRequestID,
        'open_settings',
      );
      return response.error === undefined && response.result?.decision === 'grant';
    } catch {
      return false;
    }
  }

  async takeBreak(requestID: string): Promise<BrowserReviewOutcome> {
    const prepared = await this.serializePolicyOperation<
      Omit<PreparedBrowserReview, 'justification'> | BrowserReviewOutcome
    >(async () => {
      const request = await this.readStoredRequest(requestID);
      if (request === null) {
        return { status: 'expired' } as const;
      }
      const policy = await this.readPolicy();
      if (policy === null || policy.sessionID !== request.sessionID) {
        await this.removeStoredRequest(requestID, policy);
        return { status: 'stale_session' } as const;
      }
      if (request.workBlock === undefined) {
        return { status: 'deny', reason: 'Only a work block has a break.' } as const;
      }
      const nativeRequestID = this.dependencies.randomID();
      return {
        request,
        nativeRequestID,
        nativeRequest: {
          schemaVersion: 'browser-host/1',
          requestId: nativeRequestID,
          type: 'take_break',
          sessionId: request.sessionID,
        },
      };
    });
    if ('status' in prepared) {
      return prepared;
    }
    let response: NativeResponse;
    try {
      response = readNativeResponse(
        await this.dependencies.native.send(
          this.dependencies.nativeHostName,
          prepared.nativeRequest,
        ),
        prepared.nativeRequestID,
        'take_break',
      );
    } catch {
      return { status: 'host_failure' };
    }
    return this.serializePolicyOperation(async () => {
      if (response.policy !== undefined) {
        await this.cachePolicy(response.policy);
      }
      if (response.error !== undefined || response.result === undefined) {
        return { status: 'host_failure' } as const;
      }
      if (response.result.decision !== 'grant') {
        return { status: 'deny', reason: response.result.reason } as const;
      }
      const stored = await this.readStoredRequest(requestID);
      if (
        stored === null ||
        response.policy === undefined ||
        !policyAllows(response.policy, stored.destination, this.dependencies.now())
      ) {
        return { status: 'host_failure' } as const;
      }
      await this.removeStoredRequest(requestID, response.policy);
      await this.reopen(stored);
      return { status: 'grant' } as const;
    });
  }

  private async readPolicy(): Promise<BrowserPolicySnapshot | null> {
    const stored = (await this.dependencies.storage.get(policyKey))[policyKey];
    return isPolicy(stored) ? stored : null;
  }

  private async recoverInterruptedPolicyTransition(): Promise<boolean> {
    const stored = await this.dependencies.storage.get(policyTransitionKey);
    if (stored[policyTransitionKey] !== true) {
      return false;
    }
    const dynamicRules = await this.dependencies.dynamicRules.get();
    await this.dependencies.dynamicRules.replace({
      removeRuleIds: dynamicRules.map((rule) => rule.id),
      addRules: buildFailClosedRules(),
    });
    await this.dependencies.storage.remove([
      policyKey,
      policyRevisionKey,
      workBlockDeniedScopesKey,
    ]);
    await this.dependencies.storage.remove(policyTransitionKey);
    return true;
  }

  async waitForPolicyChange(): Promise<boolean> {
    const prepared = await this.serializePolicyOperation(async () => {
      const stored = (await this.dependencies.storage.get(policyRevisionKey))[policyRevisionKey];
      return typeof stored === 'string' && stored.length > 0 && stored.length <= 128
        ? stored
        : null;
    });
    if (prepared === null) {
      return false;
    }
    const requestID = this.dependencies.randomID();
    let response: NativeResponse;
    try {
      response = readNativeResponse(
        await this.dependencies.native.send(this.dependencies.nativeHostName, {
          schemaVersion: 'browser-host/1',
          requestId: requestID,
          type: 'get_policy',
          knownPolicyRevision: prepared,
        }),
        requestID,
        'get_policy',
      );
    } catch {
      return false;
    }
    if (response.error !== undefined || response.policyRevision === undefined) {
      return false;
    }
    await this.serializePolicyOperation(async () => {
      const current = (await this.dependencies.storage.get(policyRevisionKey))[policyRevisionKey];
      if (current !== prepared) {
        return;
      }
      await this.cachePolicy(
        response.policy ?? null,
        this.dependencies.now(),
        response.policyRevision,
      );
    });
    try {
      await this.sendHeartbeat();
    } catch {
      return false;
    }
    return true;
  }

  private async readStoredRequest(requestID: string): Promise<StoredBrowserRequest | null> {
    const key = `${requestKeyPrefix}${requestID}`;
    const stored = (await this.dependencies.storage.get(key))[key];
    if (
      !isStoredRequest(stored) ||
      Date.parse(stored.expiresAt) <= this.dependencies.now().getTime()
    ) {
      await this.dependencies.storage.remove(key);
      return null;
    }
    return stored;
  }

  private async pruneStoredRequests(
    sessionID?: string,
    at = this.dependencies.now(),
  ): Promise<void> {
    const stored = await this.dependencies.storage.get(null);
    const now = at.getTime();
    const expired = Object.entries(stored)
      .filter(([key]) => key.startsWith(requestKeyPrefix))
      .filter(
        ([, value]) =>
          !isStoredRequest(value) ||
          Date.parse(value.expiresAt) <= now ||
          sessionID === undefined ||
          value.sessionID !== sessionID,
      )
      .map(([key]) => key);
    if (expired.length > 0) {
      await this.dependencies.storage.remove(expired);
    }
  }

  private blockerURL(requestID: string): string {
    const page = new URL(this.dependencies.extensionURL('blocker.html'));
    page.searchParams.set('request', requestID);
    return page.toString();
  }

  private async discardStoredRequestsForTab(
    tabId: number,
    currentURL?: string,
    owner?: NavigationOwnership,
  ): Promise<boolean> {
    const stored = await this.dependencies.storage.get(null);
    if (owner !== undefined && this.navigationOwners.get(tabId) !== owner) {
      return false;
    }
    const abandoned = Object.entries(stored)
      .filter(
        ([key, value]) =>
          key.startsWith(requestKeyPrefix) &&
          isStoredRequest(value) &&
          value.tabId === tabId &&
          value.id !== owner?.requestID &&
          (currentURL === undefined || currentURL !== this.blockerURL(value.id)),
      )
      .map(([key]) => key);
    if (abandoned.length > 0) {
      await this.dependencies.storage.remove(abandoned);
    }
    return abandoned.length > 0;
  }

  private async scheduleNextExpiry(policy: BrowserPolicySnapshot | null, at: Date): Promise<void> {
    const policyExpiry = nextExpiry(policy, at)?.getTime();
    const stored = await this.dependencies.storage.get(null);
    const requestExpiries = Object.entries(stored)
      .filter(([key]) => key.startsWith(requestKeyPrefix))
      .map(([, value]) => value)
      .filter(
        (value): value is StoredBrowserRequest =>
          isStoredRequest(value) && policy !== null && value.sessionID === policy.sessionID,
      )
      .map((value) => Date.parse(value.expiresAt))
      .filter((value) => value > at.getTime());
    const expiries =
      policyExpiry === undefined ? requestExpiries : [policyExpiry, ...requestExpiries];
    await this.dependencies.expiry.schedule(
      expiries.length === 0 ? null : new Date(Math.min(...expiries)),
    );
  }

  private async removeStoredRequest(
    requestID: string,
    policy: BrowserPolicySnapshot | null,
  ): Promise<void> {
    await this.dependencies.storage.remove(`${requestKeyPrefix}${requestID}`);
    await this.scheduleNextExpiry(policy, this.dependencies.now());
  }

  private async serializePolicyOperation<T>(operation: () => Promise<T>): Promise<T> {
    const result = this.policyOperations.then(operation, operation);
    this.policyOperations = result.then(
      () => undefined,
      () => undefined,
    );
    return result;
  }

  private async supportsEveryRegex(rules: DynamicRule[]): Promise<boolean> {
    try {
      for (const rule of rules) {
        const support = await this.dependencies.dynamicRules.isRegexSupported({
          regex: rule.condition.regexFilter,
          isCaseSensitive: true,
        });
        if (!support.isSupported) {
          return false;
        }
      }
    } catch {
      return false;
    }
    return true;
  }

  private async sendHeartbeat(): Promise<void> {
    const requestID = this.dependencies.randomID();
    const response = await this.dependencies.native.send(this.dependencies.nativeHostName, {
      schemaVersion: 'browser-host/1',
      requestId: requestID,
      type: 'heartbeat',
      ...(this.dependencies.profileKey === undefined
        ? {}
        : { profileKey: await this.dependencies.profileKey() }),
    });
    readNativeResponse(response, requestID, 'heartbeat');
  }
}

interface StoredBrowserRequest {
  id: string;
  tabId: number;
  /** The tab that holds the page, when it was left open and `tabId` shows the blocked page. */
  keptTabId?: number;
  originalURL: string;
  destination: NormalizedDestination;
  sessionID: string;
  task: BrowserPolicySnapshot['task'];
  workBlock?: BrowserWorkBlock;
  challengeIssued: boolean;
  /** Why the on-device judge kept this site closed, when it decided. */
  judgeReason?: string;
  challengeQuestion?: string;
  originalJustification?: string;
  createdAt: string;
  expiresAt: string;
}

interface PreparedBrowserReview {
  request: StoredBrowserRequest;
  nativeRequestID: string;
  nativeRequest: Record<string, unknown>;
  justification: string;
}

interface StoredWorkBlockDenial {
  scope: BrowserDestinationScope;
  reason?: string;
}

interface StoredWorkBlockDenials {
  sessionID: string;
  entries: StoredWorkBlockDenial[];
}

interface NavigationOwnership {
  url?: string;
  /** The site of a loaded page that is still being judged. */
  judgedOrigin?: string;
  requestID?: string;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

function hasValidDate(value: unknown): value is string {
  return typeof value === 'string' && Number.isFinite(Date.parse(value));
}

function normalizedAnswer(value: string, minimumCharacters: number): string | null {
  const answer = value.trim();
  if (
    answer.length < minimumCharacters ||
    answer.length > maximumAnswerCharacters ||
    textEncoder.encode(answer).byteLength > answerLimitBytes
  ) {
    return null;
  }
  return answer;
}

function isScope(value: unknown): value is BrowserDestinationScope {
  if (!isRecord(value) || typeof value.origin !== 'string') {
    return false;
  }
  let destination: NormalizedDestination;
  try {
    destination = normalizeDestination(value.origin);
  } catch {
    return false;
  }
  if (destination.origin !== value.origin || destination.path !== '/') {
    return false;
  }
  if (value.kind === 'origin') {
    return !('path' in value);
  }
  if (
    value.kind !== 'path_prefix' ||
    typeof value.path !== 'string' ||
    !value.path.startsWith('/')
  ) {
    return false;
  }
  try {
    const normalized = normalizeDestination(value.origin + value.path);
    return normalized.origin === value.origin && normalized.path === value.path;
  } catch {
    return false;
  }
}

function isWorkBlock(value: unknown): value is BrowserWorkBlock {
  return (
    isRecord(value) &&
    typeof value.title === 'string' &&
    (value.endsAt === undefined || hasValidDate(value.endsAt)) &&
    (value.startedAt === undefined || hasValidDate(value.startedAt)) &&
    (value.canTakeBreak === undefined || typeof value.canTakeBreak === 'boolean')
  );
}

function isPolicy(value: unknown): value is BrowserPolicySnapshot {
  if (
    !isRecord(value) ||
    value.schemaVersion !== 'browser-policy/1' ||
    typeof value.sessionID !== 'string' ||
    !isRecord(value.task) ||
    typeof value.task.id !== 'string' ||
    typeof value.task.title !== 'string' ||
    !['running', 'paused', 'idle'].includes(String(value.tracking)) ||
    !Array.isArray(value.scopes) ||
    !value.scopes.every(isScope) ||
    !Array.isArray(value.grants) ||
    typeof value.connectionIsHealthy !== 'boolean' ||
    !hasValidDate(value.generatedAt)
  ) {
    return false;
  }
  if (value.breakEndsAt !== null && !hasValidDate(value.breakEndsAt)) {
    return false;
  }
  if (value.workBlock !== undefined && !isWorkBlock(value.workBlock)) {
    return false;
  }
  return value.grants.every(
    (grant) => isRecord(grant) && isScope(grant.scope) && hasValidDate(grant.expiresAt),
  );
}

function isStoredWorkBlockDenials(value: unknown): value is StoredWorkBlockDenials {
  if (!isRecord(value) || typeof value.sessionID !== 'string' || !Array.isArray(value.entries)) {
    return false;
  }
  return value.entries.every(
    (entry) =>
      isRecord(entry) &&
      isScope(entry.scope) &&
      (entry.reason === undefined || typeof entry.reason === 'string'),
  );
}

function isStoredRequest(value: unknown): value is StoredBrowserRequest {
  if (
    !isRecord(value) ||
    typeof value.id !== 'string' ||
    !Number.isInteger(value.tabId) ||
    (value.keptTabId !== undefined && !Number.isInteger(value.keptTabId)) ||
    typeof value.originalURL !== 'string' ||
    !isRecord(value.destination) ||
    typeof value.destination.origin !== 'string' ||
    typeof value.destination.path !== 'string' ||
    typeof value.sessionID !== 'string' ||
    !isRecord(value.task) ||
    typeof value.task.id !== 'string' ||
    typeof value.task.title !== 'string' ||
    typeof value.challengeIssued !== 'boolean' ||
    (value.workBlock !== undefined && !isWorkBlock(value.workBlock)) ||
    !hasValidDate(value.createdAt) ||
    !hasValidDate(value.expiresAt)
  ) {
    return false;
  }
  if (value.challengeIssued) {
    return (
      typeof value.challengeQuestion === 'string' &&
      value.challengeQuestion.trim().length > 0 &&
      typeof value.originalJustification === 'string' &&
      normalizedAnswer(value.originalJustification, 20) === value.originalJustification
    );
  }
  return value.challengeQuestion === undefined && value.originalJustification === undefined;
}

function scopeAllows(scope: BrowserDestinationScope, destination: NormalizedDestination): boolean {
  if (scope.origin !== destination.origin) {
    return false;
  }
  if (scope.kind === 'origin' || scope.path === '/') {
    return true;
  }
  if (scope.path.endsWith('/')) {
    return destination.path.startsWith(scope.path);
  }
  return destination.path === scope.path || destination.path.startsWith(`${scope.path}/`);
}

function policyAllows(
  policy: BrowserPolicySnapshot,
  destination: NormalizedDestination,
  now: Date,
): boolean {
  if (workBlockHasEnded(policy, now)) {
    return true;
  }
  if (policy.breakEndsAt !== null && Date.parse(policy.breakEndsAt) > now.getTime()) {
    return true;
  }
  if (policy.scopes.some((scope) => scopeAllows(scope, destination))) {
    return true;
  }
  return policy.grants.some(
    (grant) => Date.parse(grant.expiresAt) > now.getTime() && scopeAllows(grant.scope, destination),
  );
}

function nextExpiry(policy: BrowserPolicySnapshot | null, now: Date): Date | null {
  if (policy === null) {
    return null;
  }
  const candidates = [
    policy.breakEndsAt,
    policy.workBlock?.endsAt,
    ...policy.grants.map((grant) => grant.expiresAt),
  ]
    .filter((value): value is string => typeof value === 'string')
    .map((value) => Date.parse(value))
    .filter((value) => value > now.getTime());
  return candidates.length === 0 ? null : new Date(Math.min(...candidates));
}

function isOnOrigin(url: string, origin: string): boolean {
  try {
    return normalizeDestination(url).origin === origin;
  } catch {
    return false;
  }
}

/** The blocked address without a sign-in name or password, which nobody means to share. */
function linkToCopy(originalURL: string): string {
  const url = new URL(originalURL);
  url.username = '';
  url.password = '';
  return url.href;
}
