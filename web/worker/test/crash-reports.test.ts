import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import worker from '../src/index.js';
import type { Env } from '../src/types.js';

const PRIVATE = 'person@example.com bought Curfew Plus';

const failing = (error: Error): Env => {
  const fail = () => {
    throw error;
  };
  return {
    STUDIO_VERSION: '2.1.0',
    STUDIO_BUILD: '31',
    LICENSE_DB: { prepare: fail, batch: fail } as unknown as D1Database,
  } as Env;
};
const request = () => new Request('https://license.example/activate', { method: 'POST' });

describe('crash reports', () => {
  let sent: string[];
  let now = Date.now();

  beforeEach(() => {
    sent = [];
    vi.stubGlobal('fetch', async (_url: string, init: RequestInit) => {
      sent.push(String(init.body));
      return new Response(null, { status: 202 });
    });
    // A crash is sent at most once a minute, so each test starts in a later one.
    now += 120_000;
    vi.useFakeTimers({ toFake: ['Date'], now });
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it('reports an unexpected failure without its message and answers as before', async () => {
    const response = await worker.fetch(request(), failing(new RangeError(PRIVATE)));

    expect(response.status).toBe(503);
    expect(sent).toHaveLength(1);
    expect(JSON.parse(sent[0]!)).toMatchObject({
      component: 'curfew.license',
      version: '2.1.0',
      build: '31',
      exception: 'RangeError',
    });
    expect(sent[0]).not.toContain(PRIVATE);
  });

  it('reports failed mail delivery work and still fails the run', async () => {
    const run = worker.scheduled({} as ScheduledController, failing(new RangeError(PRIVATE)));
    await expect(run).rejects.toThrow(RangeError);
    expect(sent).toHaveLength(1);
  });

  it.each([
    ['D1_ERROR: Network connection lost.', 0],
    ['D1_ERROR: no such column: owner: SQLITE_ERROR', 1],
  ])('tells a D1 outage from a wrong query: %s', async (message, reports) => {
    const response = await worker.fetch(request(), failing(new Error(message)));
    expect(response.status).toBe(503);
    expect(sent).toHaveLength(reports);
  });
});
