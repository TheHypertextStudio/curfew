import { describe, expect, it, vi } from 'vitest';

import {
  BrowserPolicyController,
  type BrowserControllerDependencies,
  type BrowserReviewOutcome,
  type OpenTab,
} from '../src/controller';
import type { BrowserPolicySnapshot, BrowserWorkBlock, NativeResponse } from '../src/protocol';
import type { DynamicRule } from '../src/rules';

const now = new Date('2026-09-08T18:00:00.000Z');

function policy(overrides: Partial<BrowserPolicySnapshot> = {}): BrowserPolicySnapshot {
  return {
    schemaVersion: 'browser-policy/1',
    sessionID: '334838bd-3160-4a2f-bb28-8b2d61a32f37',
    task: { id: 'task-1', title: 'Ship the Chrome gate' },
    tracking: 'running',
    scopes: [{ kind: 'origin', origin: 'https://docket.example' }],
    grants: [],
    breakEndsAt: null,
    connectionIsHealthy: true,
    generatedAt: now.toISOString(),
    ...overrides,
  };
}

function response(
  request: Record<string, unknown>,
  fields: Partial<NativeResponse>,
): NativeResponse {
  return {
    schemaVersion: 'browser-host/1',
    requestId: request.requestId as string,
    type: request.type as NativeResponse['type'],
    generatedAt: now.toISOString(),
    ...fields,
  };
}

function harness(
  options: {
    stored?: Record<string, unknown>;
    storageGet?: (keys: string | string[] | null) => Promise<void>;
    native?: (request: Record<string, unknown>) => Promise<NativeResponse>;
    dynamicRulesGet?: () => Promise<Array<{ id: number }>>;
    dynamicRulesReplace?: (
      update: { removeRuleIds: number[]; addRules: unknown[] },
      call: number,
    ) => Promise<void>;
    regexSupport?: (regex: string) => Promise<boolean>;
    storageSet?: (items: Record<string, unknown>, call: number) => Promise<void>;
    siteName?: (origin: string) => Promise<string | null>;
    openTabs?: OpenTab[];
  } = {},
) {
  const data: Record<string, unknown> = { ...options.stored };
  const calls: string[] = [];
  const storageWrites: Record<string, unknown>[] = [];
  const nativeRequests: Record<string, unknown>[] = [];
  const ruleUpdates: Array<{ removeRuleIds: number[]; addRules: unknown[] }> = [];
  const ruleEvents: string[] = [];
  const regexChecks: string[] = [];
  const openTabs = new Map((options.openTabs ?? []).map((tab) => [tab.id, tab]));
  const activate = (tabId: number) => {
    for (const tab of openTabs.values()) {
      tab.active = tab.id === tabId;
    }
  };
  const tabUpdates: Array<{ tabId: number; url: string }> = [];
  const scheduledExpirations: Array<Date | null> = [];
  const scheduledRefreshes: number[] = [];
  const policyEvents: string[] = [];
  let storageSetCount = 0;
  let nextID = 0;
  const dependencies: BrowserControllerDependencies = {
    storage: {
      async get(keys) {
        if (options.storageGet) await options.storageGet(keys);
        if (keys === null) {
          return { ...data };
        }
        const names = typeof keys === 'string' ? [keys] : keys;
        return Object.fromEntries(
          names.filter((name) => name in data).map((name) => [name, data[name]]),
        );
      },
      async set(items) {
        storageWrites.push(structuredClone(items));
        storageSetCount += 1;
        await options.storageSet?.(items, storageSetCount);
        if ('browserPolicy' in items || 'browserPolicyRevision' in items) {
          policyEvents.push('storage');
        }
        Object.assign(data, items);
      },
      async remove(keys) {
        for (const key of typeof keys === 'string' ? [keys] : keys) {
          if (key === 'browserPolicy' || key === 'browserPolicyRevision') {
            policyEvents.push('storage');
          }
          delete data[key];
        }
      },
    },
    dynamicRules: {
      async get() {
        if (options.dynamicRulesGet) {
          return options.dynamicRulesGet();
        }
        return [{ id: 1 }, { id: 1_000 }];
      },
      async replace(update) {
        calls.push('rules');
        policyEvents.push('rules');
        ruleUpdates.push(structuredClone(update));
        ruleEvents.push(`replace:${update.addRules.length}`);
        await options.dynamicRulesReplace?.(update, ruleUpdates.length);
      },
      async isRegexSupported({ regex }) {
        regexChecks.push(regex);
        ruleEvents.push('validate');
        return { isSupported: await (options.regexSupport?.(regex) ?? true) };
      },
    },
    tabs: {
      async update(tabId, update) {
        calls.push('tab');
        tabUpdates.push({ tabId, url: update.url });
        const tab = openTabs.get(tabId);
        if (tab !== undefined) {
          tab.url = update.url;
        }
      },
      async get(tabId) {
        const tab = openTabs.get(tabId);
        return tab === undefined ? null : { ...tab };
      },
      async active() {
        return [...openTabs.values()].filter((tab) => tab.active);
      },
      async openAfter(tab, url) {
        const id = 900 + openTabs.size;
        openTabs.set(id, { ...tab, id, index: tab.index + 1, url });
        activate(id);
        return id;
      },
      async activate(tabId) {
        activate(tabId);
      },
      async close(tabId) {
        openTabs.delete(tabId);
      },
    },
    native: {
      async send(hostName, request) {
        expect(hostName).toBe('studio.hypertext.curfew.dev.browser');
        nativeRequests.push(structuredClone(request));
        if (request.type === 'heartbeat') {
          calls.push('heartbeat');
        }
        if (options.native) {
          return options.native(request);
        }
        throw new Error('native host unavailable');
      },
    },
    expiry: {
      async schedule(date) {
        scheduledExpirations.push(date);
      },
    },
    refresh: {
      async scheduleRecurring(periodMinutes) {
        scheduledRefreshes.push(periodMinutes);
      },
    },
    extensionURL: (path) => `chrome-extension://extension-id/${path}`,
    now: () => new Date(now),
    randomID: () => `request-${++nextID}`,
    nativeHostName: 'studio.hypertext.curfew.dev.browser',
    ...(options.siteName === undefined ? {} : { siteName: options.siteName }),
  };
  return {
    controller: new BrowserPolicyController(dependencies),
    data,
    calls,
    nativeRequests,
    regexChecks,
    ruleEvents,
    ruleUpdates,
    scheduledRefreshes,
    storageWrites,
    scheduledExpirations,
    tabUpdates,
    openTabs,
    activate,
    policyEvents,
  };
}

async function routeBlockedPage(
  testHarness: ReturnType<typeof harness>,
  url = 'https://alice:secret@Research.Example:443/private/../notes?q=secret#fragment',
) {
  await testHarness.controller.cachePolicy(policy());
  testHarness.calls.length = 0;
  testHarness.ruleUpdates.length = 0;
  await testHarness.controller.handleNavigationError({
    tabId: 14,
    frameId: 0,
    error: 'net::ERR_BLOCKED_BY_CLIENT',
    url,
  });
}

function pauseStorage() {
  let entered!: () => void;
  let resume!: () => void;
  const started = new Promise<void>((resolve) => {
    entered = resolve;
  });
  const pending = new Promise<void>((resolve) => {
    resume = resolve;
  });
  return {
    started,
    resume,
    hold: async () => {
      entered();
      await pending;
    },
  };
}

const blockedResearch = {
  tabId: 14,
  frameId: 0,
  error: 'net::ERR_BLOCKED_BY_CLIENT',
  url: 'https://research.example/notes',
};

function workBlockPolicy(
  workBlock: BrowserWorkBlock,
  scopes: BrowserPolicySnapshot['scopes'] = [{ kind: 'origin', origin: 'https://app.snorkel.ai' }],
): BrowserPolicySnapshot {
  return policy({ task: { id: 'work-block', title: workBlock.title }, scopes, workBlock });
}

describe('BrowserPolicyController', () => {
  it('does not replace a newer work navigation after an old request write resumes', async () => {
    const pause = pauseStorage();
    const testHarness = harness({
      storageSet: async (items) => {
        if ('browserRequest:request-1' in items) await pause.hold();
      },
    });
    await testHarness.controller.cachePolicy(policy());
    const routing = testHarness.controller.handleNavigationError(blockedResearch);
    await pause.started;
    await testHarness.controller.handleTabURLChanged(14, 'https://docket.example/tasks/2');
    pause.resume();
    await routing;
    expect(testHarness.tabUpdates).toEqual([]);
    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
  });

  it("does not recreate a closed tab's request after a pending write resumes", async () => {
    const pause = pauseStorage();
    const testHarness = harness({
      storageSet: async (items) => {
        if ('browserRequest:request-1' in items) await pause.hold();
      },
    });
    await testHarness.controller.cachePolicy(policy());
    const routing = testHarness.controller.handleNavigationError(blockedResearch);
    await pause.started;
    await testHarness.controller.handleTabClosed(14);
    pause.resume();
    await routing;
    expect(testHarness.tabUpdates).toEqual([]);
    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
  });

  it.each(['policy', 'request-scan'])(
    'keeps the newer blocker when an older %s read resumes',
    async (boundary) => {
      const pause = pauseStorage();
      let armed = false;
      const testHarness = harness({
        storageGet: async (keys) => {
          if (armed && (boundary === 'policy' ? keys === 'browserPolicy' : keys === null)) {
            armed = false;
            await pause.hold();
          }
        },
      });
      await testHarness.controller.cachePolicy(policy());
      armed = true;
      const oldRouting = testHarness.controller.handleNavigationError(blockedResearch);
      await pause.started;
      const newerURL = 'https://newer.example/work';
      await testHarness.controller.handleNavigationError({ ...blockedResearch, url: newerURL });
      pause.resume();
      await oldRouting;
      expect(testHarness.tabUpdates).toEqual([
        { tabId: 14, url: 'chrome-extension://extension-id/blocker.html?request=request-1' },
      ]);
      expect(testHarness.data['browserRequest:request-1']).toMatchObject({ originalURL: newerURL });
      expect(testHarness.data['browserRequest:request-2']).toBeUndefined();
    },
  );

  it.each(['same-navigation', 'other-tab'])(
    'keeps a legitimate pending blocker after a %s URL event',
    async (event) => {
      const pause = pauseStorage();
      const testHarness = harness({
        storageSet: async (items) => {
          if ('browserRequest:request-1' in items) await pause.hold();
        },
      });
      await testHarness.controller.cachePolicy(policy());
      const routing = testHarness.controller.handleNavigationError(blockedResearch);
      await pause.started;
      await testHarness.controller.handleTabURLChanged(
        event === 'same-navigation' ? 14 : 15,
        event === 'same-navigation' ? blockedResearch.url : 'https://docket.example/tasks/2',
      );
      pause.resume();
      await routing;
      expect(testHarness.tabUpdates).toHaveLength(1);
      expect(testHarness.data['browserRequest:request-1']).toMatchObject({
        originalURL: blockedResearch.url,
      });
    },
  );

  it.each(['session-ended', 'destination-now-allowed'])(
    'does not route a pending blocker after its %s',
    async (change) => {
      const pause = pauseStorage();
      const testHarness = harness({
        storageSet: async (items) => {
          if ('browserRequest:request-1' in items) await pause.hold();
        },
      });
      await testHarness.controller.cachePolicy(policy());
      const routing = testHarness.controller.handleNavigationError(blockedResearch);
      await pause.started;
      await testHarness.controller.cachePolicy(
        change === 'session-ended'
          ? null
          : policy({
              scopes: [{ kind: 'origin', origin: 'https://research.example' }],
            }),
      );
      pause.resume();
      await routing;
      expect(testHarness.tabUpdates).toEqual([]);
      expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
    },
  );

  it('installs the base block before validating a first active policy', async () => {
    const testHarness = harness({ dynamicRulesGet: async () => [] });

    await testHarness.controller.cachePolicy(policy());

    expect(testHarness.ruleEvents.slice(0, 2)).toEqual(['replace:1', 'validate']);
    expect(testHarness.ruleUpdates[0].addRules).toEqual([
      expect.objectContaining({ id: 1, action: { type: 'block' } }),
    ]);
    expect(testHarness.ruleUpdates.at(-1)?.addRules.length).toBeGreaterThan(1);
  });

  it("falls back to block-only when policy exceeds Chrome's regex-rule limit", async () => {
    const scopes = Array.from({ length: 1_000 }, (_, index) => ({
      kind: 'origin' as const,
      origin: `https://scope-${index}.example`,
    }));
    const oversizedPolicy = policy({ scopes });
    const testHarness = harness();

    await testHarness.controller.cachePolicy(oversizedPolicy);

    expect(testHarness.ruleUpdates).toHaveLength(1);
    expect(testHarness.ruleUpdates[0].addRules).toEqual([
      expect.objectContaining({ id: 1, action: { type: 'block' } }),
    ]);
    expect(testHarness.regexChecks).toHaveLength(0);
    expect(testHarness.data.browserPolicy).toEqual(oversizedPolicy);
  });

  it('falls back to block-only when Chrome rejects one allow regex', async () => {
    const testHarness = harness({
      regexSupport: async (regex) => !regex.includes('docket'),
    });

    await testHarness.controller.cachePolicy(policy());

    expect(testHarness.ruleUpdates).toHaveLength(1);
    expect(testHarness.ruleUpdates[0].addRules).toEqual([
      expect.objectContaining({ id: 1, action: { type: 'block' } }),
    ]);
    expect(testHarness.regexChecks.some((regex) => regex.includes('docket'))).toBe(true);
    expect(testHarness.ruleEvents.slice(0, 2)).toEqual(['validate', 'replace:1']);
    expect(testHarness.data.browserPolicy).toEqual(policy());
  });

  it("falls back to block-only when Chrome's regex validation rejects", async () => {
    const testHarness = harness({
      regexSupport: async () => {
        throw new Error('Chrome regex validation failed');
      },
    });

    await expect(testHarness.controller.cachePolicy(policy())).resolves.toBeUndefined();

    expect(testHarness.ruleEvents).toEqual(['validate', 'replace:1']);
    expect(testHarness.ruleUpdates).toHaveLength(1);
    expect(testHarness.ruleUpdates[0].addRules).toEqual([
      expect.objectContaining({ id: 1, action: { type: 'block' } }),
    ]);
  });

  it('keeps block-only when Chrome rejects the validated allow update', async () => {
    const testHarness = harness({
      dynamicRulesReplace: async (_update, call) => {
        if (call === 1) {
          throw new Error('Chrome rejected the complete allow ruleset');
        }
      },
    });

    await testHarness.controller.cachePolicy(policy());

    expect(testHarness.ruleUpdates).toHaveLength(2);
    expect(testHarness.ruleUpdates.at(-1)?.addRules).toEqual([
      expect.objectContaining({ id: 1, action: { type: 'block' } }),
    ]);
    expect(testHarness.data.browserPolicy).toEqual(policy());
  });

  it("schedules Chrome's minimum reliable 30-second policy refresh", async () => {
    const testHarness = harness();

    await testHarness.controller.initialize();

    expect(testHarness.scheduledRefreshes).toEqual([0.5]);
  });

  it('recovers when cached-rule restoration fails during worker startup', async () => {
    const refreshed = policy({
      sessionID: '39f9fbe2-3c34-487d-ad75-c954237c3184',
      task: { id: 'task-2', title: 'Write the release runbook' },
      scopes: [{ kind: 'origin', origin: 'https://release.example' }],
    });
    let ruleReadCount = 0;
    const testHarness = harness({
      stored: { browserPolicy: policy() },
      dynamicRulesGet: async () => {
        ruleReadCount += 1;
        if (ruleReadCount === 1) {
          throw new Error('Chrome could not read cached dynamic rules');
        }
        return [{ id: 1 }, { id: 1_000 }];
      },
      native: async (request) =>
        response(request, {
          ...(request.type === 'get_policy'
            ? { policy: refreshed, policyRevision: 'revision-fresh' }
            : {}),
        }),
    });

    await expect(testHarness.controller.initialize()).resolves.toBeUndefined();

    expect(testHarness.scheduledRefreshes).toEqual([0.5]);
    expect(testHarness.ruleUpdates[0].addRules).toEqual([
      expect.objectContaining({ id: 1, action: { type: 'block' } }),
    ]);
    expect(testHarness.nativeRequests.map((request) => request.type)).toEqual([
      'get_policy',
      'heartbeat',
    ]);
    expect(testHarness.data.browserPolicy).toEqual(refreshed);
    expect(testHarness.data.browserPolicyRevision).toBe('revision-fresh');
    expect(JSON.stringify(testHarness.ruleUpdates.at(-1))).toContain('release');
  });

  it('restores cached policy with one complete update when the base block persists', async () => {
    const testHarness = harness({ stored: { browserPolicy: policy() } });

    await testHarness.controller.initialize();

    expect(testHarness.ruleUpdates).toHaveLength(1);
    expect(testHarness.ruleUpdates[0].removeRuleIds).toEqual([1, 1_000]);
    expect(testHarness.ruleUpdates[0].addRules).toEqual(
      expect.arrayContaining([expect.objectContaining({ action: { type: 'block' } })]),
    );
    expect(testHarness.ruleUpdates[0].addRules).toHaveLength(2);
    expect(testHarness.data.browserPolicy).toEqual(policy());
  });

  it('removes expired grants and breaks when the one expiry alarm rebuilds policy', async () => {
    const expiringPolicy = policy({
      grants: [
        {
          scope: { kind: 'origin', origin: 'https://temporary.example' },
          expiresAt: '2026-09-08T18:00:01.000Z',
        },
      ],
      breakEndsAt: '2026-09-08T18:00:02.000Z',
    });
    const testHarness = harness({ stored: { browserPolicy: expiringPolicy } });

    await testHarness.controller.rebuildForExpiry(new Date('2026-09-08T18:00:03.000Z'));

    expect(testHarness.ruleUpdates).toHaveLength(1);
    expect(JSON.stringify(testHarness.ruleUpdates.at(-1)?.addRules)).not.toContain('temporary');
    expect(testHarness.ruleUpdates.at(-1)?.addRules).toHaveLength(2);
    expect(testHarness.scheduledExpirations.at(-1)).toBeNull();
  });

  it('replaces prior-task allows before heartbeat after a recurring refresh', async () => {
    const previous = policy({
      grants: [
        {
          scope: { kind: 'origin', origin: 'https://previous.example' },
          expiresAt: '2026-09-08T18:30:00.000Z',
        },
      ],
    });
    const switched = policy({
      sessionID: '39f9fbe2-3c34-487d-ad75-c954237c3184',
      task: { id: 'task-2', title: 'Write the release runbook' },
      scopes: [{ kind: 'origin', origin: 'https://release.example' }],
    });
    const testHarness = harness({
      stored: { browserPolicy: previous },
      native: async (request) =>
        response(request, {
          ...(request.type === 'get_policy' ? { policy: switched } : {}),
        }),
    });

    await testHarness.controller.refreshPolicy();

    expect(testHarness.calls).toEqual(['rules', 'heartbeat']);
    expect(testHarness.data.browserPolicy).toEqual(switched);
    expect(JSON.stringify(testHarness.ruleUpdates.at(-1))).not.toContain('previous');
    expect(JSON.stringify(testHarness.ruleUpdates.at(-1))).toContain('release');
  });

  it.each([
    {
      name: 'task switch',
      nextPolicy: policy({
        sessionID: '39f9fbe2-3c34-487d-ad75-c954237c3184',
        task: { id: 'task-2', title: 'Write the release runbook' },
        scopes: [{ kind: 'origin' as const, origin: 'https://release.example' }],
      }),
    },
    { name: 'task completion', nextPolicy: undefined },
  ])('revokes an old grant from a $name long poll without an alarm', async ({ nextPolicy }) => {
    const previous = policy({
      grants: [
        {
          scope: { kind: 'origin', origin: 'https://previous.example' },
          expiresAt: '2026-09-08T18:30:00.000Z',
        },
      ],
    });
    const testHarness = harness({
      stored: {
        browserPolicy: previous,
        browserPolicyRevision: 'revision-old',
      },
      native: async (request) =>
        response(request, {
          policyRevision: 'revision-new',
          ...(nextPolicy === undefined ? {} : { policy: nextPolicy }),
        }),
    });

    await testHarness.controller.waitForPolicyChange();

    expect(testHarness.nativeRequests[0]).toMatchObject({
      type: 'get_policy',
      knownPolicyRevision: 'revision-old',
    });
    expect(JSON.stringify(testHarness.ruleUpdates.at(-1))).not.toContain('previous');
    expect(testHarness.policyEvents[0]).toBe('rules');
    expect(testHarness.data.browserPolicy).toEqual(nextPolicy);
    expect(testHarness.data.browserPolicyRevision).toBe('revision-new');
    expect(testHarness.scheduledRefreshes).toHaveLength(0);
  });

  it('keeps cached rules when the native host drops a policy long poll', async () => {
    const previous = policy({
      grants: [
        {
          scope: { kind: 'origin', origin: 'https://previous.example' },
          expiresAt: '2026-09-08T18:30:00.000Z',
        },
      ],
    });
    const testHarness = harness({
      stored: {
        browserPolicy: previous,
        browserPolicyRevision: 'revision-old',
      },
    });

    await expect(testHarness.controller.waitForPolicyChange()).resolves.toBe(false);

    expect(testHarness.ruleUpdates).toHaveLength(0);
    expect(testHarness.data.browserPolicy).toEqual(previous);
    expect(testHarness.data.browserPolicyRevision).toBe('revision-old');
  });

  it('sends one heartbeat after each successful policy refresh', async () => {
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          ...(request.type === 'get_policy' ? { policy: policy() } : {}),
        }),
    });

    await testHarness.controller.refreshPolicy();

    expect(testHarness.nativeRequests.map((request) => request.type)).toEqual([
      'get_policy',
      'heartbeat',
    ]);
  });

  it('retains cached block rules when the recurring host refresh fails', async () => {
    const testHarness = harness({ stored: { browserPolicy: policy() } });

    await testHarness.controller.initialize();

    expect(testHarness.ruleUpdates).toHaveLength(1);
    expect(testHarness.ruleUpdates[0].addRules).toEqual(
      expect.arrayContaining([expect.objectContaining({ action: { type: 'block' } })]),
    );
    expect(testHarness.data.browserPolicy).toEqual(policy());
    expect(testHarness.nativeRequests.map((request) => request.type)).toEqual(['get_policy']);
  });

  it('cannot restore an old startup snapshot over a switched-session review', async () => {
    const previous = policy({
      grants: [
        {
          scope: { kind: 'origin', origin: 'https://previous.example' },
          expiresAt: '2026-09-08T18:30:00.000Z',
        },
      ],
    });
    const switched = policy({
      sessionID: '39f9fbe2-3c34-487d-ad75-c954237c3184',
      task: { id: 'task-2', title: 'Write the release runbook' },
      scopes: [{ kind: 'origin', origin: 'https://release.example' }],
    });
    let releaseFirstRuleRead!: () => void;
    let signalFirstRuleRead!: () => void;
    const firstRuleRead = new Promise<void>((resolve) => {
      signalFirstRuleRead = resolve;
    });
    const firstRuleReadRelease = new Promise<void>((resolve) => {
      releaseFirstRuleRead = resolve;
    });
    let ruleReadCount = 0;
    const pending = {
      id: 'pending',
      tabId: 14,
      originalURL: 'https://previous.example/notes',
      destination: { origin: 'https://previous.example', path: '/notes' },
      sessionID: previous.sessionID,
      task: previous.task,
      challengeIssued: false,
      createdAt: now.toISOString(),
      expiresAt: '2026-09-08T18:02:00.000Z',
    };
    const testHarness = harness({
      stored: { browserPolicy: previous, 'browserRequest:pending': pending },
      dynamicRulesGet: async () => {
        ruleReadCount += 1;
        if (ruleReadCount === 1) {
          signalFirstRuleRead();
          await firstRuleReadRelease;
        }
        return [{ id: 76 }, { id: 77 }];
      },
      native: async (request) => {
        if (request.type === 'get_policy') {
          throw new Error('host unavailable after startup');
        }
        return response(request, {
          policy: switched,
          result: {
            decision: 'grant',
            reason: 'The old review is stale.',
            scope: { kind: 'origin', origin: 'https://previous.example' },
          },
        });
      },
    });

    const initialization = testHarness.controller.initialize();
    await firstRuleRead;
    const review = testHarness.controller.reviewDestination({
      requestID: 'pending',
      justification: 'This belongs to the prior task.',
    });
    for (let step = 0; step < 10; step += 1) {
      await Promise.resolve();
    }
    const reviewStartedBeforeRestore = ruleReadCount > 1;
    releaseFirstRuleRead();
    await Promise.all([initialization, review]);

    expect(reviewStartedBeforeRestore).toBe(false);
    expect(testHarness.data.browserPolicy).toEqual(switched);
    expect(JSON.stringify(testHarness.ruleUpdates.at(-1))).not.toContain('previous');
  });

  it('lets a task-switch refresh run while a native review is waiting', async () => {
    const switched = policy({
      sessionID: '39f9fbe2-3c34-487d-ad75-c954237c3184',
      task: { id: 'task-2', title: 'Write the release runbook' },
      scopes: [{ kind: 'origin', origin: 'https://release.example' }],
    });
    let signalReviewStarted!: () => void;
    let releaseReview!: () => void;
    const reviewStarted = new Promise<void>((resolve) => {
      signalReviewStarted = resolve;
    });
    const reviewRelease = new Promise<void>((resolve) => {
      releaseReview = resolve;
    });
    const testHarness = harness({
      native: async (request) => {
        if (request.type === 'review_destination') {
          signalReviewStarted();
          await reviewRelease;
          return response(request, {
            policy: policy({
              grants: [
                {
                  scope: { kind: 'origin', origin: 'https://research.example' },
                  expiresAt: '2026-09-08T18:30:00.000Z',
                },
              ],
            }),
            result: {
              decision: 'grant',
              reason: 'This response belongs to the prior task.',
              scope: { kind: 'origin', origin: 'https://research.example' },
            },
          });
        }
        return response(request, {
          ...(request.type === 'get_policy' ? { policy: switched } : {}),
        });
      },
    });
    await routeBlockedPage(testHarness, 'https://research.example/notes');

    const review = testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'This request is waiting on Athena.',
    });
    await reviewStarted;
    const refresh = testHarness.controller.refreshPolicy();
    for (let step = 0; step < 10; step += 1) {
      await Promise.resolve();
    }
    const refreshStartedBeforeReviewReturned = testHarness.nativeRequests.some(
      (request) => request.type === 'get_policy',
    );
    releaseReview();
    const [reviewOutcome] = await Promise.all([review, refresh]);

    expect(refreshStartedBeforeReviewReturned).toBe(true);
    expect(reviewOutcome).toEqual({ status: 'stale_session' });
    expect(testHarness.data.browserPolicy).toEqual(switched);
    expect(testHarness.tabUpdates).toHaveLength(1);
  });

  it('routes only blocked top-level HTTP navigation through an opaque request ID', async () => {
    const testHarness = harness();
    await routeBlockedPage(testHarness);
    await testHarness.controller.handleNavigationError({
      tabId: 15,
      frameId: 2,
      error: 'net::ERR_BLOCKED_BY_CLIENT',
      url: 'https://ignored.example/private',
    });

    expect(testHarness.tabUpdates).toEqual([
      {
        tabId: 14,
        url: 'chrome-extension://extension-id/blocker.html?request=request-1',
      },
    ]);
    expect(testHarness.tabUpdates[0].url).not.toContain('Research.Example');
    expect(testHarness.data['browserRequest:request-1']).toEqual({
      id: 'request-1',
      tabId: 14,
      originalURL: 'https://alice:secret@Research.Example:443/private/../notes?q=secret#fragment',
      destination: { origin: 'https://research.example', path: '/notes' },
      sessionID: policy().sessionID,
      task: policy().task,
      challengeIssued: false,
      createdAt: now.toISOString(),
      expiresAt: '2026-09-08T18:02:00.000Z',
    });
    expect(testHarness.scheduledExpirations.at(-1)?.toISOString()).toBe('2026-09-08T18:02:00.000Z');
  });

  it('restarts block-only after rules change but matching policy storage fails', async () => {
    const previous = policy({
      grants: [
        {
          scope: { kind: 'origin', origin: 'https://previous.example' },
          expiresAt: '2026-09-08T18:30:00.000Z',
        },
      ],
    });
    const switched = policy({
      sessionID: '39f9fbe2-3c34-487d-ad75-c954237c3184',
      task: { id: 'task-2', title: 'Write the release runbook' },
      scopes: [{ kind: 'origin', origin: 'https://release.example' }],
    });
    const interrupted = harness({
      stored: {
        browserPolicy: previous,
        browserPolicyRevision: 'revision-a',
      },
      storageSet: async (items) => {
        if ('browserPolicy' in items) {
          throw new Error('Chrome failed to store the switched policy');
        }
      },
    });

    await expect(interrupted.controller.cachePolicy(switched, now, 'revision-b')).rejects.toThrow(
      'Chrome failed to store the switched policy',
    );
    expect(interrupted.data.browserPolicy).toEqual(previous);
    expect(interrupted.data.browserPolicyTransition).toBe(true);
    const interruptedRuleText = JSON.stringify(interrupted.ruleUpdates.at(-1)?.addRules);
    expect(interruptedRuleText).toContain('release');
    expect(interruptedRuleText).not.toContain('previous');

    const restarted = harness({
      stored: structuredClone(interrupted.data),
      dynamicRulesGet: async () => [{ id: 1 }, { id: 1_000 }],
    });
    await restarted.controller.initialize();

    expect(restarted.ruleUpdates[0].addRules).toEqual([
      expect.objectContaining({ id: 1, action: { type: 'block' } }),
    ]);
    expect(JSON.stringify(restarted.ruleUpdates)).not.toContain('previous');
    expect(restarted.data.browserPolicy).toBeUndefined();
    expect(restarted.data.browserPolicyRevision).toBeUndefined();
    expect(restarted.data.browserPolicyTransition).toBeUndefined();
  });

  it('routes a slashless parent through the blocker for a trailing-slash scope', async () => {
    const testHarness = harness();
    await testHarness.controller.cachePolicy(
      policy({
        scopes: [
          {
            kind: 'path_prefix',
            origin: 'https://research.example',
            path: '/notes/',
          },
        ],
      }),
    );
    testHarness.tabUpdates.length = 0;

    await testHarness.controller.handleNavigationError({
      tabId: 14,
      frameId: 0,
      error: 'net::ERR_BLOCKED_BY_CLIENT',
      url: 'https://research.example/notes',
    });

    expect(testHarness.tabUpdates).toEqual([
      {
        tabId: 14,
        url: 'chrome-extension://extension-id/blocker.html?request=request-1',
      },
    ]);
    expect(testHarness.data['browserRequest:request-1']).toMatchObject({
      destination: { origin: 'https://research.example', path: '/notes' },
    });
  });

  it("does not claim another extension's error during first activation", async () => {
    let signalValidationStarted!: () => void;
    let releaseValidation!: () => void;
    const validationStarted = new Promise<void>((resolve) => {
      signalValidationStarted = resolve;
    });
    const validationRelease = new Promise<void>((resolve) => {
      releaseValidation = resolve;
    });
    const testHarness = harness({
      dynamicRulesGet: async () => [],
      regexSupport: async () => {
        signalValidationStarted();
        await validationRelease;
        return true;
      },
    });
    const activation = testHarness.controller.cachePolicy(policy());
    await validationStarted;

    await testHarness.controller.handleNavigationError({
      tabId: 14,
      frameId: 0,
      error: 'net::ERR_BLOCKED_BY_CLIENT',
      url: 'https://docket.example/allowed',
    });
    releaseValidation();
    await activation;

    expect(testHarness.tabUpdates).toHaveLength(0);
    expect(
      Object.keys(testHarness.data).filter((key) => key.startsWith('browserRequest:')),
    ).toHaveLength(0);
  });

  it('preserves an unexpired blocker request for the cached session across restart', async () => {
    const pending = {
      id: 'pending',
      tabId: 14,
      originalURL: 'https://research.example/notes?q=private',
      destination: { origin: 'https://research.example', path: '/notes' },
      sessionID: policy().sessionID,
      task: policy().task,
      challengeIssued: false,
      createdAt: now.toISOString(),
      expiresAt: '2026-09-08T18:02:00.000Z',
    };
    const testHarness = harness({
      stored: { browserPolicy: policy(), 'browserRequest:pending': pending },
    });

    await testHarness.controller.initialize();

    expect(testHarness.data['browserRequest:pending']).toEqual(pending);
  });

  it('shows only the task, host, and required justification question', async () => {
    const testHarness = harness();
    await routeBlockedPage(testHarness);

    await expect(testHarness.controller.getBlockerContext('request-1')).resolves.toEqual({
      taskTitle: 'Ship the Chrome gate',
      hostname: 'research.example',
      url: 'https://research.example/notes?q=secret#fragment',
      question:
        'What will you do on research.example, and what will you produce for Ship the Chrome gate?',
    });
  });

  it('names the work block on its blocked page', async () => {
    const workBlock = {
      title: 'Snorkel',
      endsAt: '2026-09-08T18:50:00.000Z',
      startedAt: '2026-09-08T17:50:00.000Z',
      canTakeBreak: true,
    };
    const testHarness = harness();
    await testHarness.controller.cachePolicy(workBlockPolicy(workBlock));
    await testHarness.controller.handleNavigationError(blockedResearch);

    await expect(testHarness.controller.getBlockerContext('request-1')).resolves.toEqual({
      taskTitle: 'Snorkel',
      hostname: 'research.example',
      url: blockedResearch.url,
      question: '',
      workBlock,
    });
  });

  it('leaves a site open without reloading when the judge says it belongs to the work block', async () => {
    const opened = workBlockPolicy({ title: 'Snorkel' }, [
      { kind: 'origin', origin: 'https://app.snorkel.ai' },
      { kind: 'origin', origin: 'https://research.example' },
    ]);
    const testHarness = harness({
      native: async (request) => ({
        schemaVersion: 'browser-host/1',
        requestId: String(request.requestId),
        type: 'judge_destination',
        policy: opened,
        result: { decision: 'grant', reason: 'Research for the report.' },
        generatedAt: '2026-09-08T17:50:00.000Z',
      }),
    });
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
    await testHarness.controller.handleNavigationCommitted({
      tabId: blockedResearch.tabId,
      frameId: 0,
      url: blockedResearch.url,
    });

    expect(testHarness.nativeRequests.at(-1)).toMatchObject({
      type: 'judge_destination',
      destination: { origin: 'https://research.example', path: '/notes' },
    });
    expect(testHarness.tabUpdates).toEqual([]);
    expect(testHarness.data.workBlockDeniedScopes).toBeUndefined();
    await expect(testHarness.controller.getBlockerContext('request-1')).resolves.toBeNull();
  });

  it('blocks after commit, caches the deny rule, and uses the cached reason before render next time', async () => {
    const testHarness = harness({
      native: async (request) => ({
        schemaVersion: 'browser-host/1',
        requestId: String(request.requestId),
        type: 'judge_destination',
        result: { decision: 'deny', reason: 'Not part of: Snorkel' },
        generatedAt: '2026-09-08T17:50:00.000Z',
      }),
    });
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
    expect(
      ((testHarness.ruleUpdates.at(-1)?.addRules ?? []) as DynamicRule[]).some(
        (rule) => rule.id === 1,
      ),
    ).toBe(false);

    await testHarness.controller.handleNavigationCommitted({
      tabId: blockedResearch.tabId,
      frameId: 0,
      url: blockedResearch.url,
    });

    expect(testHarness.tabUpdates.at(-1)?.url).toContain('blocker.html');
    expect(testHarness.ruleUpdates.at(-1)?.addRules ?? []).toContainEqual(
      expect.objectContaining({
        priority: 50,
        action: { type: 'block' },
        condition: expect.objectContaining({
          regexFilter: '^https://research\\.example(/|$)',
        }),
      }),
    );
    const firstRequestID = new URL(testHarness.tabUpdates.at(-1)!.url).searchParams.get('request')!;
    await expect(testHarness.controller.getBlockerContext(firstRequestID)).resolves.toMatchObject({
      judgeReason: 'Not part of: Snorkel',
    });

    const judgeCallsBefore = testHarness.nativeRequests.filter(
      (request) => request.type === 'judge_destination',
    ).length;
    await testHarness.controller.handleNavigationError(blockedResearch);

    const judgeCallsAfter = testHarness.nativeRequests.filter(
      (request) => request.type === 'judge_destination',
    ).length;
    expect(judgeCallsAfter).toBe(judgeCallsBefore);
    const secondRequestID = new URL(testHarness.tabUpdates.at(-1)!.url).searchParams.get(
      'request',
    )!;
    await expect(testHarness.controller.getBlockerContext(secondRequestID)).resolves.toMatchObject({
      judgeReason: 'Not part of: Snorkel',
    });
  });

  it.each([
    ['the same site', 'https://research.example/notes?t=5s', true],
    ['another site', 'https://docket.example/tasks/1', false],
  ])(
    'judges the tab correctly when its address changes to %s before the answer',
    async (_, changedURL, blocks) => {
      let answer = () => {};
      const judged = new Promise<void>((resolve) => (answer = resolve));
      const testHarness = harness({
        native: async (request) => {
          await judged;
          return response(request, { result: { decision: 'deny', reason: 'Off task.' } });
        },
      });
      await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
      const judging = testHarness.controller.handleNavigationCommitted({
        tabId: blockedResearch.tabId,
        frameId: 0,
        url: blockedResearch.url,
      });
      await vi.waitFor(() => expect(testHarness.nativeRequests).toHaveLength(1));
      await testHarness.controller.handleTabURLChanged(blockedResearch.tabId, changedURL);
      answer();
      await judging;

      expect(testHarness.tabUpdates).toHaveLength(blocks ? 1 : 0);
    },
  );

  it('lifts the limits at the planned end even when Curfew is gone', async () => {
    const testHarness = harness();
    const ended = new Date(now.getTime() - 1000).toISOString();
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel', endsAt: ended }));
    await testHarness.controller.handleNavigationCommitted({ ...blockedResearch, frameId: 0 });

    expect(testHarness.ruleUpdates.at(-1)?.addRules).toEqual([]);
    expect(testHarness.tabUpdates).toEqual([]);
    expect((await testHarness.controller.getStatus()).limits).toBeNull();
  });

  describe('a tab that was open before the block', () => {
    const openPage = { id: 7, windowId: 1, index: 0, active: true, url: blockedResearch.url };

    async function blockOpenPage(tab: OpenTab = openPage) {
      const testHarness = harness({
        openTabs: [{ ...tab }],
        native: async (request) =>
          request.type === 'take_break'
            ? response(request, {
                result: { decision: 'grant', reason: 'Break.' },
                policy: {
                  ...workBlockPolicy({ title: 'Snorkel' }),
                  breakEndsAt: new Date(now.getTime() + 900_000).toISOString(),
                },
              })
            : response(request, { result: { decision: 'deny', reason: 'Off task.' } }),
      });
      await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
      await testHarness.controller.checkActiveTabs();
      return testHarness;
    }

    it('gets the blocked page in a tab beside it and is never navigated', async () => {
      const { openTabs, tabUpdates } = await blockOpenPage();

      expect(openTabs.get(7)).toMatchObject({ url: blockedResearch.url, active: false });
      expect([...openTabs.values()].find((tab) => tab.active)).toMatchObject({
        index: 1,
        url: expect.stringContaining('blocker.html'),
      });
      expect(tabUpdates).toEqual([]);
    });

    it('is blocked again by the same blocked page when it is brought back', async () => {
      const { controller, openTabs, activate, nativeRequests } = await blockOpenPage();
      activate(7);
      await controller.checkOpenTab(7);

      expect(openTabs.size).toBe(2);
      expect(openTabs.get(7)?.active).toBe(false);
      expect(nativeRequests.filter((r) => r.type === 'judge_destination')).toHaveLength(1);
    });

    it('comes back as it was, and the blocked page closes, once a break starts', async () => {
      const { controller, openTabs, tabUpdates } = await blockOpenPage();
      const page = [...openTabs.values()].find((tab) => tab.active)!;
      const requestID = new URL(page.url!).searchParams.get('request')!;

      expect(await controller.takeBreak(requestID)).toEqual({ status: 'grant' });
      expect([...openTabs.values()]).toEqual([openPage]);
      expect(tabUpdates).toEqual([]);
    });

    it('is left alone when it is behind another tab or still loading', async () => {
      const behind = await blockOpenPage({ ...openPage, active: false });
      const loading = await blockOpenPage({ ...openPage, pendingUrl: 'https://docket.example/' });

      expect(behind.openTabs.size).toBe(1);
      expect(loading.openTabs.size).toBe(1);
    });
  });

  it('closes the tab without caching a deny rule when the judge cannot answer', async () => {
    const testHarness = harness();
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
    await testHarness.controller.handleNavigationCommitted({
      tabId: blockedResearch.tabId,
      frameId: 0,
      url: blockedResearch.url,
    });

    expect(testHarness.tabUpdates.at(-1)?.url).toContain('blocker.html');
    expect(testHarness.data.workBlockDeniedScopes).toBeUndefined();
    expect(
      ((testHarness.ruleUpdates.at(-1)?.addRules ?? []) as DynamicRule[]).some(
        (rule) => rule.action.type === 'block',
      ),
    ).toBe(false);
  });

  it('never asks the judge during a Docket task', async () => {
    const testHarness = harness();
    await routeBlockedPage(testHarness);

    expect(testHarness.nativeRequests.some((r) => r.type === 'judge_destination')).toBe(false);
  });

  it('names the blocked site the way the site names itself', async () => {
    const lookedUp: string[] = [];
    const testHarness = harness({
      siteName: async (origin) => {
        lookedUp.push(origin);
        return 'Research Example';
      },
    });
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
    await testHarness.controller.handleNavigationError(blockedResearch);

    await expect(testHarness.controller.getBlockerContext('request-1')).resolves.toMatchObject({
      hostname: 'research.example',
      siteName: 'Research Example',
    });
    expect(lookedUp).toEqual(['https://research.example']);
  });

  it('asks about the site by its name during a task', async () => {
    const testHarness = harness({ siteName: async () => 'Research Example' });
    await routeBlockedPage(testHarness);

    await expect(testHarness.controller.getBlockerContext('request-1')).resolves.toMatchObject({
      siteName: 'Research Example',
      question:
        'What will you do on Research Example, and what will you produce for Ship the Chrome gate?',
    });
  });

  it('keeps the domain when the site names nothing', async () => {
    const testHarness = harness({ siteName: async () => null });
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
    await testHarness.controller.handleNavigationError(blockedResearch);

    const context = await testHarness.controller.getBlockerContext('request-1');
    expect(context).not.toHaveProperty('siteName');
    expect(context).toMatchObject({ hostname: 'research.example' });
  });

  it('asks Curfew to allow a site for the rest of the work block with a reason', async () => {
    const opened = workBlockPolicy({ title: 'Snorkel' }, [
      { kind: 'origin', origin: 'https://app.snorkel.ai' },
      { kind: 'origin', origin: 'https://research.example' },
    ]);
    const testHarness = harness({
      native: async (request) =>
        request.type === 'judge_destination'
          ? response(request, { result: { decision: 'deny', reason: 'Off task.' } })
          : response(request, {
              policy: opened,
              result: {
                decision: 'grant',
                reason: 'Allowed until this block ends.',
                scope: { kind: 'origin', origin: 'https://research.example' },
              },
            }),
    });
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
    await testHarness.controller.handleNavigationError(blockedResearch);

    await expect(
      testHarness.controller.reviewDestination({
        requestID: 'request-1',
        justification: 'I need these notes for the labeling guide.',
      }),
    ).resolves.toEqual({ status: 'grant' });
    expect(testHarness.nativeRequests.at(-1)).toMatchObject({
      type: 'review_destination',
      sessionId: policy().sessionID,
      destination: { origin: 'https://research.example', path: '/notes' },
    });
    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
  });

  it('asks Curfew to open Work blocks settings', async () => {
    const testHarness = harness({
      native: async (request) =>
        response(request, { result: { decision: 'grant', reason: 'Curfew Settings is open.' } }),
    });

    await expect(testHarness.controller.openSettings()).resolves.toBe(true);
    expect(testHarness.nativeRequests.at(-1)).toEqual({
      schemaVersion: 'browser-host/1',
      requestId: expect.any(String),
      type: 'open_settings',
    });
  });

  it('reports when Curfew cannot open its settings', async () => {
    const testHarness = harness();

    await expect(testHarness.controller.openSettings()).resolves.toBe(false);
  });

  it('takes the work block break and reopens the blocked page', async () => {
    const onBreak = {
      ...workBlockPolicy({ title: 'Snorkel', canTakeBreak: false }),
      breakEndsAt: '2026-09-08T18:15:00.000Z',
    };
    const testHarness = harness({
      native: async (request) =>
        request.type === 'judge_destination'
          ? response(request, { result: { decision: 'deny', reason: 'Off task.' } })
          : response(request, {
              policy: onBreak,
              result: { decision: 'grant', reason: 'Your break has started.' },
            }),
    });
    await testHarness.controller.cachePolicy(
      workBlockPolicy({ title: 'Snorkel', canTakeBreak: true }),
    );
    await testHarness.controller.handleNavigationError(blockedResearch);

    await expect(testHarness.controller.takeBreak('request-1')).resolves.toEqual({
      status: 'grant',
    });
    expect(testHarness.nativeRequests.at(-1)).toEqual({
      schemaVersion: 'browser-host/1',
      requestId: expect.any(String),
      type: 'take_break',
      sessionId: policy().sessionID,
    });
    expect(testHarness.tabUpdates.at(-1)?.url).toContain('research.example');
  });

  it('keeps the page blocked when the break is already used', async () => {
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          result: { decision: 'deny', reason: "This block's break is already used." },
        }),
    });
    await testHarness.controller.cachePolicy(workBlockPolicy({ title: 'Snorkel' }));
    await testHarness.controller.handleNavigationError(blockedResearch);
    const updates = testHarness.tabUpdates.length;

    await expect(testHarness.controller.takeBreak('request-1')).resolves.toEqual({
      status: 'deny',
      reason: "This block's break is already used.",
    });
    expect(testHarness.tabUpdates).toHaveLength(updates);
  });

  it('offers no break outside a work block', async () => {
    const testHarness = harness();
    await routeBlockedPage(testHarness);

    await expect(testHarness.controller.takeBreak('request-1')).resolves.toEqual({
      status: 'deny',
      reason: 'Only a work block has a break.',
    });
    expect(testHarness.nativeRequests.filter((r) => r.type === 'take_break')).toHaveLength(0);
  });

  it('treats a stored work block without a title as no policy', async () => {
    const broken = { ...policy(), workBlock: { endsAt: now.toISOString() } };
    const testHarness = harness({ stored: { browserPolicy: broken } });

    await testHarness.controller.handleNavigationError(blockedResearch);

    expect(testHarness.tabUpdates).toHaveLength(0);
  });

  it('installs a bounded grant before reopening the exact original URL', async () => {
    const grantedPolicy = policy({
      grants: [
        {
          scope: {
            kind: 'path_prefix',
            origin: 'https://research.example',
            path: '/notes',
          },
          expiresAt: '2026-09-08T18:30:00.000Z',
        },
      ],
    });
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: grantedPolicy,
          result: {
            decision: 'grant',
            reason: 'The destination is bounded to the task.',
            scope: grantedPolicy.grants[0].scope,
          },
        }),
    });
    await routeBlockedPage(testHarness);
    testHarness.calls.length = 0;
    testHarness.ruleUpdates.length = 0;

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I need the release notes for the implementation.',
    });

    expect(outcome).toEqual({ status: 'grant' });
    expect(testHarness.calls).toEqual(['rules', 'tab']);
    expect(testHarness.tabUpdates.at(-1)?.url).toBe(
      'https://alice:secret@Research.Example:443/private/../notes?q=secret#fragment',
    );
    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
    expect(testHarness.nativeRequests.at(-1)).toMatchObject({
      schemaVersion: 'browser-host/1',
      type: 'review_destination',
      sessionId: policy().sessionID,
      destination: { origin: 'https://research.example', path: '/notes' },
      justification: 'I need the release notes for the implementation.',
    });
  });

  it('rejects a trailing-slash grant for its slashless parent', async () => {
    const mismatchedPolicy = policy({
      grants: [
        {
          scope: {
            kind: 'path_prefix',
            origin: 'https://research.example',
            path: '/notes/',
          },
          expiresAt: '2026-09-08T18:30:00.000Z',
        },
      ],
    });
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: mismatchedPolicy,
          result: {
            decision: 'grant',
            reason: 'The scope does not contain the requested path.',
            scope: mismatchedPolicy.grants[0].scope,
          },
        }),
    });
    await routeBlockedPage(testHarness, 'https://research.example/notes');

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I will compare the release notes for the task.',
    });

    expect(outcome).toEqual({ status: 'host_failure' });
    expect(testHarness.data['browserRequest:request-1']).toBeDefined();
    expect(testHarness.tabUpdates).toHaveLength(1);
  });

  it('retains the original justification only until one targeted challenge resolves', async () => {
    const question = 'Which release section do you need?';
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: policy(),
          result: { decision: 'challenge', reason: 'Narrow the request.', question },
        }),
    });
    await routeBlockedPage(testHarness);

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I need this for work.',
    });

    expect(outcome).toEqual({ status: 'challenge', question });
    expect(testHarness.tabUpdates).toHaveLength(1);
    expect(testHarness.data['browserRequest:request-1']).toMatchObject({
      challengeIssued: true,
      challengeQuestion: question,
    });
    expect(testHarness.data['browserRequest:request-1']).toMatchObject({
      originalJustification: 'I need this for work.',
    });
    const reloadedHarness = harness({
      stored: structuredClone(testHarness.data),
      native: async (request) =>
        response(request, {
          policy: policy(),
          result: { decision: 'deny', reason: 'Narrow the request.' },
        }),
    });
    await expect(reloadedHarness.controller.getBlockerContext('request-1')).resolves.toEqual({
      taskTitle: 'Ship the Chrome gate',
      hostname: 'research.example',
      url: 'https://research.example/notes?q=secret#fragment',
      question:
        'What will you do on research.example, and what will you produce for Ship the Chrome gate?',
      challengeQuestion: question,
    });

    const missingChallengeAnswer = await reloadedHarness.controller.reviewDestination({
      requestID: 'request-1',
    });
    expect(missingChallengeAnswer).toEqual({
      status: 'invalid_answer',
      reason: 'Challenge answer must contain 1 to 1,000 characters.',
    });
    expect(reloadedHarness.nativeRequests).toHaveLength(0);

    const secondOutcome = await reloadedHarness.controller.reviewDestination({
      requestID: 'request-1',
      challengeAnswer: 'The packaging section.',
    });
    expect(secondOutcome).toEqual({ status: 'deny', reason: 'Narrow the request.' });
    expect(reloadedHarness.nativeRequests.at(-1)).toMatchObject({
      type: 'review_destination',
      justification: 'I need this for work.',
      challengeAnswer: 'The packaging section.',
    });
    expect(reloadedHarness.data['browserRequest:request-1']).toBeUndefined();
    expect(JSON.stringify(reloadedHarness.storageWrites)).not.toContain('The packaging section.');
  });

  it('discards a challenged request when the tab moves to another destination', async () => {
    const question = 'Which release section do you need?';
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: policy(),
          result: { decision: 'challenge', reason: 'Narrow the request.', question },
        }),
    });
    await routeBlockedPage(testHarness, 'https://research.example/notes');
    await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I need the packaging release notes.',
    });

    await testHarness.controller.handleNavigationError({
      tabId: 14,
      frameId: 0,
      error: 'net::ERR_BLOCKED_BY_CLIENT',
      url: 'https://another.example/reference',
    });

    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
    expect(testHarness.data['browserRequest:request-3']).toMatchObject({
      destination: { origin: 'https://another.example', path: '/reference' },
      challengeIssued: false,
    });
    expect(JSON.stringify(testHarness.data)).not.toContain('I need the packaging release notes.');
  });

  it('discards a challenged request when its tab closes', async () => {
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: policy(),
          result: {
            decision: 'challenge',
            reason: 'Narrow the request.',
            question: 'Which release section do you need?',
          },
        }),
    });
    await routeBlockedPage(testHarness, 'https://research.example/notes');
    await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I need the packaging release notes.',
    });

    await testHarness.controller.handleTabClosed(14);

    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
    expect(JSON.stringify(testHarness.data)).not.toContain('I need the packaging release notes.');
  });

  it('discards a challenged request when its tab leaves the blocker page', async () => {
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: policy(),
          result: {
            decision: 'challenge',
            reason: 'Narrow the request.',
            question: 'Which release section do you need?',
          },
        }),
    });
    await routeBlockedPage(testHarness, 'https://research.example/notes');
    await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I need the packaging release notes.',
    });

    await testHarness.controller.handleTabURLChanged(14, 'https://docket.example/tasks/1');

    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
    expect(JSON.stringify(testHarness.data)).not.toContain('I need the packaging release notes.');
  });

  it('rejects a short initial justification with a specific client error', async () => {
    const testHarness = harness();
    await routeBlockedPage(testHarness);

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'Too short',
    });

    expect(outcome).toEqual({
      status: 'invalid_answer',
      reason: 'Justification must contain 20 to 1,000 characters.',
    });
    expect(testHarness.nativeRequests).toHaveLength(0);
    expect(testHarness.data['browserRequest:request-1']).toBeDefined();
  });

  it("uses Docket's UTF-16 character ceiling before native messaging", async () => {
    const testHarness = harness();
    await routeBlockedPage(testHarness);

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: '😀'.repeat(501),
    });

    expect(outcome).toEqual({
      status: 'invalid_answer',
      reason: 'Justification must contain 20 to 1,000 characters.',
    });
    expect(testHarness.nativeRequests).toHaveLength(0);
  });

  it('keeps a denied destination blocked and removes its resolved request', async () => {
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: policy(),
          result: { decision: 'deny', reason: 'The destination is in cooldown.' },
        }),
    });
    await routeBlockedPage(testHarness);

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I will check this source for the task.',
    });

    expect(outcome).toEqual({
      status: 'deny',
      reason: 'The destination is in cooldown.',
    } satisfies BrowserReviewOutcome);
    expect(testHarness.tabUpdates).toHaveLength(1);
    expect(testHarness.data['browserRequest:request-1']).toBeUndefined();
  });

  it('applies a switched task policy before rejecting a stale review', async () => {
    const switched = policy({
      sessionID: '39f9fbe2-3c34-487d-ad75-c954237c3184',
      task: { id: 'task-2', title: 'Write the release runbook' },
      scopes: [{ kind: 'origin', origin: 'https://release.example' }],
    });
    const testHarness = harness({
      native: async (request) =>
        response(request, {
          policy: switched,
          result: {
            decision: 'grant',
            reason: 'Late result.',
            scope: { kind: 'origin', origin: 'https://research.example' },
          },
        }),
    });
    await routeBlockedPage(testHarness);
    testHarness.calls.length = 0;

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'This result belongs to the old task.',
    });

    expect(outcome).toEqual({ status: 'stale_session' });
    expect(testHarness.calls).toEqual(['rules']);
    expect(testHarness.data.browserPolicy).toEqual(switched);
    expect(JSON.stringify(testHarness.ruleUpdates.at(-1))).not.toContain('research\\.example');
  });

  it('keeps the cached policy and pending destination blocked after host failure', async () => {
    const testHarness = harness();
    await routeBlockedPage(testHarness);
    const beforePolicy = structuredClone(testHarness.data.browserPolicy);

    const outcome = await testHarness.controller.reviewDestination({
      requestID: 'request-1',
      justification: 'I will use this source for the task.',
    });

    expect(outcome).toEqual({ status: 'host_failure' });
    expect(testHarness.data.browserPolicy).toEqual(beforePolicy);
    expect(testHarness.data['browserRequest:request-1']).toBeDefined();
    expect(testHarness.tabUpdates).toHaveLength(1);
  });

  it('expires an original URL before returning blocker context', async () => {
    const testHarness = harness({
      stored: {
        'browserRequest:expired': {
          id: 'expired',
          tabId: 14,
          originalURL: 'https://private.example/?secret=one',
          destination: { origin: 'https://private.example', path: '/' },
          sessionID: policy().sessionID,
          task: policy().task,
          challengeIssued: false,
          createdAt: '2026-09-08T17:57:00.000Z',
          expiresAt: '2026-09-08T17:59:00.000Z',
        },
      },
    });

    await expect(testHarness.controller.getBlockerContext('expired')).resolves.toBeNull();
    expect(testHarness.data['browserRequest:expired']).toBeUndefined();
  });

  it('deletes an expired original URL when the shared expiry alarm fires', async () => {
    const testHarness = harness({
      stored: {
        browserPolicy: policy(),
        'browserRequest:expired': {
          id: 'expired',
          tabId: 14,
          originalURL: 'https://private.example/?secret=one',
          destination: { origin: 'https://private.example', path: '/' },
          sessionID: policy().sessionID,
          task: policy().task,
          challengeIssued: false,
          createdAt: '2026-09-08T17:58:00.000Z',
          expiresAt: '2026-09-08T18:00:02.000Z',
        },
      },
    });

    await testHarness.controller.rebuildForExpiry(new Date('2026-09-08T18:00:03.000Z'));

    expect(testHarness.data['browserRequest:expired']).toBeUndefined();
    expect(testHarness.scheduledExpirations.at(-1)).toBeNull();
  });
});
