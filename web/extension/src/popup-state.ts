import type { ExtensionStatus } from './connection';

export interface PopupView {
  title: string;
  detail: string;
  action: { label: string; opens: 'setup' | 'app' };
}

function clock(date: string, locale?: string): string {
  return new Date(date).toLocaleTimeString(locale, { hour: 'numeric', minute: '2-digit' });
}

export function popupView(status: ExtensionStatus, locale?: string): PopupView {
  const { connection, limits } = status;
  if (connection !== 'connected') {
    const stillLimited = 'The current block’s rules still apply.';
    const title =
      connection === 'outdated'
        ? 'Curfew for Mac needs an update'
        : connection === 'missing'
          ? 'Curfew for Mac isn’t connected'
          : 'Curfew for Mac isn’t answering';
    return {
      title,
      detail: limits === null ? 'Websites aren’t limited until it connects.' : stillLimited,
      action: { label: 'Connect Curfew', opens: 'setup' },
    };
  }
  const action = { label: 'Open Curfew for Mac', opens: 'app' } as const;
  if (limits === null) {
    return {
      title: 'No website limits right now',
      detail: 'They start with your next work block.',
      action,
    };
  }
  if (limits.breakEndsAt !== undefined) {
    return {
      title: 'You’re on a break',
      detail: `Website limits return at ${clock(limits.breakEndsAt, locale)}.`,
      action,
    };
  }
  return {
    title: limits.title,
    detail:
      limits.endsAt === undefined
        ? 'Website limits last until the task is done.'
        : `Website limits end at ${clock(limits.endsAt, locale)}.`,
    action,
  };
}
