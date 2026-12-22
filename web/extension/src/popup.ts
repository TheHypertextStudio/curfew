import { workBlockProgress, workBlockTimeLeft } from './blocker-state';
import type { ExtensionStatus } from './connection';
import { popupView } from './popup-state';

interface PopupChromeAPI {
  runtime: {
    sendMessage(message: Record<string, unknown>): Promise<unknown>;
    getURL(path: string): string;
  };
  tabs: { create(tab: { url: string }): Promise<unknown> };
}

const chromeAPI = chrome as PopupChromeAPI;
const title = document.querySelector<HTMLElement>('#title')!;
const detail = document.querySelector<HTMLElement>('#detail')!;
const timeLeft = document.querySelector<HTMLElement>('#time-left')!;
const action = document.querySelector<HTMLButtonElement>('#action')!;
const statusMessage = document.querySelector<HTMLElement>('#status')!;

function tick(status: ExtensionStatus): void {
  const { limits } = status;
  const now = new Date();
  // During a break the clock that matters is the break's.
  const endsAt = limits?.breakEndsAt ?? limits?.endsAt;
  const left =
    limits === null || endsAt === undefined
      ? null
      : workBlockTimeLeft({ title: limits.title, endsAt }, now);
  timeLeft.textContent = left ?? '';
  timeLeft.hidden = left === null;
  const progress = limits === null ? null : workBlockProgress(limits, now);
  document.documentElement.style.setProperty('--block-progress', String(progress ?? 0.35));
}

async function load(): Promise<void> {
  const status = (await chromeAPI.runtime.sendMessage({ type: 'get_status' })) as ExtensionStatus;
  const view = popupView(status);
  document.documentElement.dataset.connection = status.connection;
  title.textContent = view.title;
  detail.textContent = view.detail;
  action.textContent = view.action.label;
  // Only a missing connection needs doing something about.
  action.classList.toggle('secondary', view.action.opens === 'app');
  action.hidden = false;
  action.onclick = async () => {
    if (view.action.opens === 'setup') {
      await chromeAPI.tabs.create({ url: chromeAPI.runtime.getURL('setup.html') });
      window.close();
      return;
    }
    if ((await chromeAPI.runtime.sendMessage({ type: 'open_settings' })) === true) {
      window.close();
      return;
    }
    statusMessage.textContent = 'Curfew did not answer. Open it from your Applications folder.';
  };
  tick(status);
  setInterval(() => tick(status), 1000);
}

void load();
