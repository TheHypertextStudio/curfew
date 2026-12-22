import {
  BrowserPolicyController,
  type NavigationCommitted,
  type NavigationError,
  type OpenTab,
} from './controller';
import { nativeHostName } from './config';
import { PolicyChangeWatcher } from './policy-watch';
import { ProfileFocusReporter } from './profile-focus';
import type { DynamicRule } from './rules';
import { createSiteNameLookup } from './site-name';

const expiryAlarmName = 'curfew-policy-expiry';
const refreshAlarmName = 'curfew-policy-refresh';

type ChromeTab = Omit<OpenTab, 'id'> & { id?: number };

interface ChromeAPI {
  storage: {
    local: {
      get(keys: string | string[] | null): Promise<Record<string, unknown>>;
      set(items: Record<string, unknown>): Promise<void>;
      remove(keys: string | string[]): Promise<void>;
    };
  };
  declarativeNetRequest: {
    getDynamicRules(): Promise<Array<{ id: number }>>;
    isRegexSupported(options: {
      regex: string;
      isCaseSensitive: boolean;
    }): Promise<{ isSupported: boolean }>;
    updateDynamicRules(update: { removeRuleIds: number[]; addRules: DynamicRule[] }): Promise<void>;
  };
  tabs: {
    update(tabId: number, update: { url?: string; active?: boolean }): Promise<unknown>;
    get(tabId: number): Promise<ChromeTab>;
    query(query: { active: boolean }): Promise<ChromeTab[]>;
    create(tab: {
      url: string;
      windowId?: number;
      index?: number;
      active?: boolean;
    }): Promise<ChromeTab>;
    remove(tabId: number): Promise<void>;
    onActivated: {
      addListener(listener: (activeInfo: { tabId: number }) => void): void;
    };
    onUpdated: {
      addListener(listener: (tabId: number, changeInfo: { url?: string }) => void): void;
    };
    onRemoved: {
      addListener(listener: (tabId: number) => void): void;
    };
  };
  action: {
    setBadgeText(details: { text: string }): Promise<void>;
    setTitle(details: { title: string }): Promise<void>;
  };
  runtime: {
    onInstalled: { addListener(listener: (details: { reason: string }) => void): void };
    getURL(path: string): string;
    sendNativeMessage(hostName: string, request: Record<string, unknown>): Promise<unknown>;
    onMessage: {
      addListener(
        listener: (
          message: unknown,
          sender: unknown,
          sendResponse: (response: unknown) => void,
        ) => boolean,
      ): void;
    };
  };
  windows: {
    WINDOW_ID_NONE: number;
    onFocusChanged: {
      addListener(listener: (windowId: number) => void): void;
    };
  };
  webNavigation: {
    onCommitted: {
      addListener(listener: (details: NavigationCommitted) => void): void;
    };
    onErrorOccurred: {
      addListener(listener: (details: NavigationError) => void): void;
    };
  };
  alarms: {
    clear(name: string): Promise<boolean>;
    create(
      name: string,
      info: {
        when?: number;
        delayInMinutes?: number;
        periodInMinutes?: number;
      },
    ): Promise<void>;
    onAlarm: {
      addListener(listener: (alarm: { name: string }) => void): void;
    };
  };
}

const chromeAPI = chrome as ChromeAPI;

function hasID(tab: ChromeTab): tab is OpenTab {
  return tab.id !== undefined;
}

const profileFocus = new ProfileFocusReporter({
  storage: chromeAPI.storage.local,
  send: (request) => chromeAPI.runtime.sendNativeMessage(nativeHostName, request),
  randomBytes: () => crypto.getRandomValues(new Uint8Array(16)),
  randomID: () => crypto.randomUUID(),
});
const siteName = createSiteNameLookup({
  storage: chromeAPI.storage.local,
  // No cookies go with the request, so reading the name never signs in to or
  // changes anything on the site; Chrome's block rules cover only tab loads.
  fetchHomePage: async (origin, signal) => {
    const response = await fetch(`${origin}/`, { credentials: 'omit', signal });
    if (!response.ok || !(response.headers.get('content-type') ?? '').includes('text/html')) {
      throw new Error('The home page is not HTML.');
    }
    return response.text();
  },
  now: () => new Date(),
});

const controller = new BrowserPolicyController({
  storage: chromeAPI.storage.local,
  dynamicRules: {
    get: () => chromeAPI.declarativeNetRequest.getDynamicRules(),
    replace: (update) => chromeAPI.declarativeNetRequest.updateDynamicRules(update),
    isRegexSupported: (options) => chromeAPI.declarativeNetRequest.isRegexSupported(options),
  },
  tabs: {
    update: async (tabId, update) => {
      await chromeAPI.tabs.update(tabId, update);
    },
    get: async (tabId) => {
      try {
        const tab = await chromeAPI.tabs.get(tabId);
        return hasID(tab) ? tab : null;
      } catch {
        return null;
      }
    },
    active: async () => (await chromeAPI.tabs.query({ active: true })).filter(hasID),
    openAfter: async (tab, url) => {
      const opened = await chromeAPI.tabs.create({
        url,
        windowId: tab.windowId,
        index: tab.index + 1,
        active: true,
      });
      if (opened.id === undefined) {
        throw new Error('Chrome did not open the blocked page.');
      }
      return opened.id;
    },
    activate: async (tabId) => {
      await chromeAPI.tabs.update(tabId, { active: true });
    },
    close: (tabId) => chromeAPI.tabs.remove(tabId),
  },
  native: {
    send: (hostName, request) => chromeAPI.runtime.sendNativeMessage(hostName, request),
  },
  expiry: {
    schedule: async (date) => {
      await chromeAPI.alarms.clear(expiryAlarmName);
      if (date !== null) {
        await chromeAPI.alarms.create(expiryAlarmName, { when: date.getTime() });
      }
    },
  },
  refresh: {
    scheduleRecurring: async (periodMinutes) => {
      await chromeAPI.alarms.create(refreshAlarmName, {
        delayInMinutes: periodMinutes,
        periodInMinutes: periodMinutes,
      });
    },
  },
  extensionURL: (path) => chromeAPI.runtime.getURL(path),
  now: () => new Date(),
  randomID: () => crypto.randomUUID(),
  profileKey: () => profileFocus.profileKey(),
  nativeHostName,
  siteName,
});
const policyWatcher = new PolicyChangeWatcher(async () => {
  const changed = await controller.waitForPolicyChange();
  void controller.checkActiveTabs();
  return changed;
});

/** Marks the toolbar icon while Chrome cannot reach Curfew, since nothing else shows it. */
function showConnection(): void {
  void chromeAPI.action.setBadgeText({ text: controller.isConnected ? '' : '!' });
  void chromeAPI.action.setTitle({
    title: controller.isConnected ? 'Curfew' : 'Curfew for Mac isn’t connected',
  });
}

chromeAPI.runtime.onInstalled.addListener(({ reason }) => {
  if (reason === 'install') {
    void chromeAPI.tabs.create({ url: chromeAPI.runtime.getURL('setup.html') });
  }
});

chromeAPI.windows.onFocusChanged.addListener((windowId) => {
  void profileFocus.report(windowId !== chromeAPI.windows.WINDOW_ID_NONE);
});

chromeAPI.webNavigation.onCommitted.addListener((details) => {
  void controller.handleNavigationCommitted(details);
});

chromeAPI.webNavigation.onErrorOccurred.addListener((details) => {
  void controller.handleNavigationError(details);
});

chromeAPI.tabs.onActivated.addListener(({ tabId }) => {
  void controller.checkOpenTab(tabId);
});

chromeAPI.tabs.onRemoved.addListener((tabId) => {
  void controller.handleTabClosed(tabId);
});

chromeAPI.tabs.onUpdated.addListener((tabId, changeInfo) => {
  if (changeInfo.url !== undefined) {
    void controller.handleTabURLChanged(tabId, changeInfo.url);
  }
});

chromeAPI.alarms.onAlarm.addListener((alarm) => {
  if (alarm.name === expiryAlarmName) {
    void controller.rebuildForExpiry().then(() => controller.checkActiveTabs());
  } else if (alarm.name === refreshAlarmName) {
    void controller.refreshPolicy().then(() => {
      showConnection();
      policyWatcher.start();
      return controller.checkActiveTabs();
    });
  }
});

chromeAPI.runtime.onMessage.addListener((message, _sender, sendResponse) => {
  if (typeof message !== 'object' || message === null) {
    return false;
  }
  const request = message as Record<string, unknown>;
  if (request.type === 'get_blocker_context' && typeof request.requestID === 'string') {
    void controller.getBlockerContext(request.requestID).then(sendResponse);
    return true;
  }
  if (request.type === 'get_status') {
    void controller.getStatus().then((status) => {
      sendResponse(status);
      showConnection();
      if (controller.isConnected) {
        policyWatcher.start();
      }
    });
    return true;
  }
  if (request.type === 'open_settings') {
    void controller.openSettings().then(sendResponse);
    return true;
  }
  if (request.type === 'take_break' && typeof request.requestID === 'string') {
    void controller.takeBreak(request.requestID).then(sendResponse);
    return true;
  }
  if (
    request.type === 'review_destination' &&
    typeof request.requestID === 'string' &&
    (request.justification === undefined || typeof request.justification === 'string') &&
    (request.challengeAnswer === undefined || typeof request.challengeAnswer === 'string')
  ) {
    void controller
      .reviewDestination({
        requestID: request.requestID,
        justification: request.justification,
        challengeAnswer: request.challengeAnswer,
      })
      .then(sendResponse);
    return true;
  }
  return false;
});

void controller.initialize().then(() => {
  showConnection();
  policyWatcher.start();
  return controller.checkActiveTabs();
});
