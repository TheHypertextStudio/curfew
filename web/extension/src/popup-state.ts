import type { ExtensionStatus } from './connection';

export interface PopupAction {
  label: string;
  opens: 'setup' | 'app';
}

export interface PopupView {
  title: string;
  detail: string;
  action: PopupAction;
}

export function popupView(status: ExtensionStatus, locale?: string): PopupView {
  const { connection, limits } = status;
  if (connection !== 'connected') {
    const stillLimited = 'The current block’s website limits still apply.';
    const title =
      connection === 'outdated'
        ? 'Update Curfew for Mac'
        : connection === 'missing'
          ? 'Curfew for Mac isn’t connected'
          : 'Can’t connect to Curfew for Mac';
    return {
      title,
      detail: limits === null ? 'You can open any website until it’s connected.' : stillLimited,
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
      detail: `Your break ends at ${clock(limits.breakEndsAt, locale)}.`,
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

function clock(date: string, locale?: string): string {
  return new Date(date).toLocaleTimeString(locale, { hour: 'numeric', minute: '2-digit' });
}
