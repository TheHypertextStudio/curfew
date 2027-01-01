import { readNativeResponse } from './controller';

const profileKeyStorageKey = 'curfewProfileKey';
const profileKeyPattern = /^[0-9a-f]{32}$/;

export interface ProfileFocusStorage {
  get(key: string): Promise<Record<string, unknown>>;
  set(items: Record<string, unknown>): Promise<void>;
}

export interface ProfileFocusDependencies {
  storage: ProfileFocusStorage;
  send(request: Record<string, unknown>): Promise<unknown>;
  randomBytes(): Uint8Array;
  randomID(): string;
}

/**
 * Tells Curfew when a window in this Chrome profile gains or loses focus.
 * During a work block Curfew treats a focused Chrome window that no profile
 * claims as a profile without the extension, so these reports are what keep
 * the work profile usable. The key is random and never names the profile.
 */
export class ProfileFocusReporter {
  constructor(private readonly dependencies: ProfileFocusDependencies) {}

  async profileKey(): Promise<string> {
    const stored = (await this.dependencies.storage.get(profileKeyStorageKey))[
      profileKeyStorageKey
    ];
    if (typeof stored === 'string' && profileKeyPattern.test(stored)) {
      return stored;
    }
    const key = Array.from(this.dependencies.randomBytes(), (byte) =>
      byte.toString(16).padStart(2, '0'),
    ).join('');
    await this.dependencies.storage.set({ [profileKeyStorageKey]: key });
    return key;
  }

  async report(focused: boolean): Promise<void> {
    try {
      const requestID = this.dependencies.randomID();
      const response = await this.dependencies.send({
        schemaVersion: 'browser-host/1',
        requestId: requestID,
        type: 'focus',
        profileKey: await this.profileKey(),
        focused,
      });
      readNativeResponse(response, requestID, 'focus');
    } catch {
      // Without Curfew there is nothing to report to; the browser keeps working.
    }
  }
}
