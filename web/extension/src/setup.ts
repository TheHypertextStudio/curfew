import type { ExtensionStatus } from './connection';
import { setupScreen, type SetupAction } from './setup-state';

interface SetupManifest {
  homepage_url: string;
}

interface SetupPlatformInfo {
  os: string;
}

interface SetupRuntimeAPI {
  sendMessage(message: Record<string, unknown>): Promise<unknown>;
  getManifest(): SetupManifest;
  getPlatformInfo(): Promise<SetupPlatformInfo>;
  getURL(path: string): string;
}

interface SetupUninstallOptions {
  showConfirmDialog: boolean;
}

interface SetupManagementAPI {
  uninstallSelf(options: SetupUninstallOptions): Promise<void>;
}

interface SetupChromeAPI {
  runtime: SetupRuntimeAPI;
  management: SetupManagementAPI;
}

const chromeAPI = chrome as SetupChromeAPI;
const lookAgainMilliseconds = 2000;
const card = document.querySelector<HTMLElement>('#card')!;
const title = document.querySelector<HTMLElement>('#title')!;
const body = document.querySelector<HTMLElement>('#body')!;
const points = document.querySelector<HTMLUListElement>('#points')!;
const primary = document.querySelector<HTMLButtonElement>('#primary')!;
const secondary = document.querySelector<HTMLButtonElement>('#secondary')!;
const waiting = document.querySelector<HTMLElement>('#waiting')!;
const statusMessage = document.querySelector<HTMLElement>('#status')!;

let shown = '';

async function run(action: SetupAction): Promise<void> {
  statusMessage.textContent = '';
  if (action === 'download') {
    window.open(new URL('/download', chromeAPI.runtime.getManifest().homepage_url));
  } else if (action === 'example') {
    window.open(chromeAPI.runtime.getURL('blocker.html?example=1'));
  } else if (action === 'remove') {
    // Choosing to keep it rejects, and then there is nothing left to do.
    await chromeAPI.management.uninstallSelf({ showConfirmDialog: true }).catch(() => undefined);
  } else if ((await chromeAPI.runtime.sendMessage({ type: 'open_settings' })) !== true) {
    statusMessage.textContent =
      'Couldn’t open Curfew. Open it from your Applications folder, then try again.';
  }
}

function show(status: ExtensionStatus, isMac: boolean): void {
  const state = isMac ? status.connection : 'other-computer';
  if (state === shown) {
    return;
  }
  shown = state;
  const screen = setupScreen(status.connection, isMac);
  document.title = `${screen.title} · Curfew`;
  document.documentElement.dataset.connection = state;
  title.textContent = screen.title;
  body.textContent = screen.body;
  points.replaceChildren(
    ...(screen.points ?? []).map((text) => {
      const point = document.createElement('li');
      point.textContent = text;
      return point;
    }),
  );
  points.hidden = screen.points === undefined;
  primary.textContent = screen.primary.label;
  primary.onclick = () => void run(screen.primary.action);
  secondary.hidden = screen.secondary === undefined;
  if (screen.secondary !== undefined) {
    const { label, action } = screen.secondary;
    secondary.textContent = label;
    secondary.onclick = () => void run(action);
  }
  const note = screen.waiting ?? screen.privacy;
  waiting.textContent = note ?? '';
  waiting.hidden = note === undefined;
  statusMessage.textContent = '';
  card.hidden = false;
}

async function look(isMac: boolean): Promise<void> {
  // Each look starts Curfew's helper, so a page nobody is looking at waits.
  if (document.visibilityState === 'visible') {
    const status = (await chromeAPI.runtime.sendMessage({ type: 'get_status' })) as ExtensionStatus;
    show(status, isMac);
    if (!isMac || status.connection === 'connected') {
      return;
    }
  }
  setTimeout(() => void look(isMac), lookAgainMilliseconds);
}

void chromeAPI.runtime.getPlatformInfo().then(({ os }) => look(os === 'mac'));
