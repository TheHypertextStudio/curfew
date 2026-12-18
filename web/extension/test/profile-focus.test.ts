import { describe, expect, it } from 'vitest';

import { ProfileFocusReporter } from '../src/profile-focus';

function harness(stored: Record<string, unknown> = {}) {
  const data: Record<string, unknown> = { ...stored };
  const sent: Record<string, unknown>[] = [];
  const reporter = new ProfileFocusReporter({
    storage: {
      get: async (key) => ({ [key]: data[key] }),
      set: async (items) => {
        Object.assign(data, items);
      },
    },
    send: async (request) => {
      sent.push(request);
      return {
        schemaVersion: 'browser-host/1',
        requestId: request.requestId,
        type: 'focus',
        generatedAt: '2026-12-18T00:00:00.000Z',
      };
    },
    randomBytes: () => new Uint8Array(16).fill(171),
    randomID: () => 'req-1',
  });
  return { reporter, data, sent };
}

describe('ProfileFocusReporter', () => {
  it('creates one random key per profile and keeps it', async () => {
    const { reporter, data } = harness();
    const first = await reporter.profileKey();
    expect(first).toBe('ab'.repeat(16));
    expect(data.curfewProfileKey).toBe(first);
    expect(await reporter.profileKey()).toBe(first);
  });

  it('reports focus and blur with the profile key', async () => {
    const { reporter, sent } = harness({ curfewProfileKey: 'cd'.repeat(16) });
    await reporter.report(true);
    await reporter.report(false);
    expect(sent).toEqual([
      {
        schemaVersion: 'browser-host/1',
        requestId: 'req-1',
        type: 'focus',
        profileKey: 'cd'.repeat(16),
        focused: true,
      },
      {
        schemaVersion: 'browser-host/1',
        requestId: 'req-1',
        type: 'focus',
        profileKey: 'cd'.repeat(16),
        focused: false,
      },
    ]);
  });

  it('replaces a stored key that is not 32 hex characters', async () => {
    const { reporter } = harness({ curfewProfileKey: 'nope' });
    expect(await reporter.profileKey()).toBe('ab'.repeat(16));
  });

  it('swallows a failed send so a missing Curfew never breaks the browser', async () => {
    const { reporter } = harness();
    const failing = new ProfileFocusReporter({
      storage: { get: async () => ({}), set: async () => {} },
      send: async () => {
        throw new Error('host missing');
      },
      randomBytes: () => new Uint8Array(16),
      randomID: () => 'x',
    });
    await expect(failing.report(true)).resolves.toBeUndefined();
    expect(await reporter.profileKey()).toHaveLength(32);
  });
});
