/** Whether this Chrome profile can reach Curfew for Mac. */
export type AppConnection = 'connected' | 'missing' | 'outdated' | 'unanswered';

/** The limits currently active in Curfew. */
export interface ExtensionLimits {
  title: string;
  kind: 'block' | 'task';
  startedAt?: string;
  endsAt?: string;
  breakEndsAt?: string;
}

/** What the toolbar popup and the setup page show. */
export interface ExtensionStatus {
  connection: AppConnection;
  /** The limits in force now, or null when every site opens. */
  limits: ExtensionLimits | null;
}

/**
 * Chrome reports a missing helper only as text. Curfew installs its helper the
 * first time it opens, so a missing helper means Curfew is not on this Mac or
 * has never been opened, and a refused one belongs to a version of Curfew that
 * does not know this extension.
 */
export function connectionFromError(error: unknown): AppConnection {
  const message = error instanceof Error ? error.message : String(error);
  if (/host not found|failed to start native messaging host/i.test(message)) {
    return 'missing';
  }
  return /forbidden/i.test(message) ? 'outdated' : 'unanswered';
}
