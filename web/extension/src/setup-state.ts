import type { AppConnection } from './connection';

export type SetupAction = 'download' | 'open_app' | 'example' | 'remove';

export interface SetupScreen {
  title: string;
  body: string;
  /** What happens next, listed once there is nothing left to set up. */
  points?: string[];
  primary: { label: string; action: SetupAction };
  secondary?: { label: string; action: SetupAction };
  /** Shown while the page keeps looking for Curfew by itself. */
  waiting?: string;
}

export function setupScreen(connection: AppConnection, isMac: boolean): SetupScreen {
  if (!isMac) {
    return {
      title: 'Curfew needs a Mac',
      body: 'This extension only works with Curfew for Mac, and this computer isn’t a Mac. It does nothing here, so you can remove it.',
      primary: { label: 'Remove from Chrome', action: 'remove' },
    };
  }
  if (connection === 'connected') {
    return {
      title: 'Chrome is connected',
      body: 'You can browse as usual until a work block starts. Then:',
      points: [
        'Websites in the block’s profile stay open.',
        'Curfew checks any other website and blocks it if it doesn’t fit the work.',
        'If you need a blocked website, say why to open it, or take the block’s one break.',
      ],
      primary: { label: 'Set up work blocks', action: 'open_app' },
      secondary: { label: 'See an example', action: 'example' },
    };
  }
  if (connection === 'outdated') {
    return {
      title: 'Update Curfew for Mac',
      body: 'The version of Curfew on this Mac can’t connect to Chrome yet. Install the latest one, then open it.',
      primary: { label: 'Get the latest version', action: 'download' },
      waiting: 'This page continues when Curfew connects.',
    };
  }
  if (connection === 'unanswered') {
    return {
      title: 'Open Curfew to finish',
      body: 'Curfew is on this Mac, but it isn’t answering Chrome. Open it from your Applications folder.',
      primary: { label: 'Try again', action: 'open_app' },
      waiting: 'This page continues when Curfew answers.',
    };
  }
  return {
    title: 'First, get Curfew for Mac',
    body: 'Curfew for Mac runs your work blocks and decides which websites fit them. This extension brings those limits to Chrome, so it does nothing without the app.',
    primary: { label: 'Get Curfew for Mac', action: 'download' },
    waiting: 'Already installed it? Open Curfew, and this page continues by itself.',
  };
}
