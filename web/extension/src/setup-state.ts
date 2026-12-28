import type { AppConnection } from './connection';

export type SetupAction = 'download' | 'open_app' | 'example' | 'remove';

export interface SetupScreenAction {
  label: string;
  action: SetupAction;
}

export interface SetupScreen {
  title: string;
  body: string;
  /** What happens next, listed once there is nothing left to set up. */
  points?: string[];
  primary: SetupScreenAction;
  secondary?: SetupScreenAction;
  /** What happens to people's browsing, said once they are about to rely on it. */
  privacy?: string;
  /** Shown while the page keeps looking for Curfew by itself. */
  waiting?: string;
}

export function setupScreen(connection: AppConnection, isMac: boolean): SetupScreen {
  if (!isMac) {
    return {
      title: 'You need a Mac for Curfew',
      body: 'You can only use this extension with Curfew for Mac. This computer isn’t a Mac, so you can remove the extension.',
      primary: { label: 'Remove from Chrome', action: 'remove' },
    };
  }
  if (connection === 'connected') {
    return {
      title: 'Chrome is connected',
      body: 'You can browse as usual until a work block starts. Then:',
      points: [
        'You can open every website in the block’s profile.',
        'Other websites are blocked unless they fit what you’re working on.',
        'To open a blocked website, type a reason or take the block’s one break.',
      ],
      privacy:
        'The websites you open are checked on this Mac. If you connect Docket and ask to open a website outside your task, its address and your reason are sent to Docket.',
      primary: { label: 'Set up work blocks', action: 'open_app' },
      secondary: { label: 'See an example', action: 'example' },
    };
  }
  if (connection === 'outdated') {
    return {
      title: 'Update Curfew for Mac',
      body: 'You need a newer version of Curfew to connect it to Chrome. Install the latest one, then open it.',
      primary: { label: 'Get the latest version', action: 'download' },
      waiting: 'After you open it, you’ll go to the next step automatically.',
    };
  }
  if (connection === 'unanswered') {
    return {
      title: 'Open Curfew to finish',
      body: 'Curfew is installed on this Mac, but it isn’t connected to Chrome. Open it from your Applications folder.',
      primary: { label: 'Try again', action: 'open_app' },
      waiting: 'After you open it, you’ll go to the next step automatically.',
    };
  }
  return {
    title: 'First, get Curfew for Mac',
    body: 'You start work blocks in Curfew for Mac and choose the websites for each one. You need the app to use this extension.',
    primary: { label: 'Get Curfew for Mac', action: 'download' },
    waiting: 'Already installed it? Open Curfew to go to the next step.',
  };
}
