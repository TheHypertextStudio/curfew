import { describe, expect, it } from 'vitest';

import { connectionFromError, type ExtensionStatus } from '../src/connection';
import { popupView } from '../src/popup-state';
import { setupScreen } from '../src/setup-state';

describe('connectionFromError', () => {
  it.each([
    ['Specified native messaging host not found.', 'missing'],
    ['Failed to start native messaging host.', 'missing'],
    ['Access to the specified native messaging host is forbidden.', 'outdated'],
    ['Native host has exited.', 'unanswered'],
  ])('reads "%s" as %s', (message, connection) => {
    expect(connectionFromError(new Error(message))).toBe(connection);
  });
});

describe('setupScreen', () => {
  it('sends people without Curfew to the download and keeps looking for it', () => {
    const screen = setupScreen('missing', true);
    expect(screen.primary.action).toBe('download');
    expect(screen.waiting).toContain('next step');
  });

  it('explains what happens next only once Chrome is connected', () => {
    expect(setupScreen('connected', true).points).toHaveLength(3);
    expect(setupScreen('missing', true).points).toBeUndefined();
    expect(setupScreen('connected', true).privacy).toContain('checked on this Mac');
  });

  it('offers only removal on a computer that cannot run Curfew', () => {
    const screen = setupScreen('missing', false);
    expect(screen.primary.action).toBe('remove');
    expect(screen.waiting).toBeUndefined();
  });
});

describe('popupView', () => {
  const block: ExtensionStatus = {
    connection: 'connected',
    limits: { title: 'Launch plan', kind: 'block', endsAt: '2026-09-08T18:30:00.000Z' },
  };

  it('names the running block', () => {
    expect(popupView(block, 'en-US').title).toBe('Launch plan');
  });

  it('says a lost connection leaves the block in force', () => {
    const view = popupView({ ...block, connection: 'unanswered' });
    expect(view.detail).toBe('The current block’s website limits still apply.');
    expect(view.action.opens).toBe('setup');
  });

  it('says nothing is limited when Curfew is missing and no block runs', () => {
    expect(popupView({ connection: 'missing', limits: null }).detail).toContain('any website');
  });
});
