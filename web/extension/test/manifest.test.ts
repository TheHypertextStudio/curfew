import { describe, expect, it } from 'vitest';

import {
  DEVELOPMENT_EXTENSION_ID,
  DEVELOPMENT_PUBLIC_KEY,
  extensionIDFromPublicKey,
  publicKeyFromStoreText,
  validatedStoreIdentity,
} from '../scripts/identity.mjs';
import { buildManifest } from '../scripts/manifest.mjs';
import {
  TEST_NON_RSA_PUBLIC_KEY,
  TEST_PRODUCTION_EXTENSION_ID,
  TEST_PRODUCTION_IDENTITY,
  TEST_PRODUCTION_PUBLIC_KEY,
} from './production-identity';

describe('buildManifest', () => {
  it('describes the blocked navigation and its work-session condition', () => {
    expect(buildManifest('development').description).toBe(
      'Limits Chrome to the websites you choose during a Curfew work block.',
    );
  });

  it('builds a least-privilege MV3 development manifest with its pinned identity', () => {
    const manifest = buildManifest('development');

    expect(manifest.manifest_version).toBe(3);
    expect(manifest.minimum_chrome_version).toBe('120');
    expect(manifest.permissions).toEqual([
      'declarativeNetRequest',
      'storage',
      'tabs',
      'webNavigation',
      'nativeMessaging',
      'alarms',
    ]);
    expect(manifest.host_permissions).toEqual(['http://*/*', 'https://*/*']);
    expect(manifest.key).toBe(DEVELOPMENT_PUBLIC_KEY);
    expect(manifest.background).toEqual({ service_worker: 'background.js', type: 'module' });
    expect(manifest.homepage_url).toBe('https://thecurfew.app');
    expect(manifest.icons).toEqual({
      16: 'icons/icon-16.png',
      32: 'icons/icon-32.png',
      48: 'icons/icon-48.png',
      128: 'icons/icon-128.png',
    });
    expect(DEVELOPMENT_EXTENSION_ID).toBe('loammdknmfbkjnckaeeagnmakinknbck');
    expect(extensionIDFromPublicKey(DEVELOPMENT_PUBLIC_KEY)).toBe(DEVELOPMENT_EXTENSION_ID);
  });

  it('puts the store key in a production build and refuses to build without one', () => {
    expect(() => buildManifest('production')).toThrowError(/needs the Chrome Web Store identity/);
    expect(buildManifest('production', TEST_PRODUCTION_IDENTITY).key).toBe(
      TEST_PRODUCTION_PUBLIC_KEY,
    );
  });

  it('requires a store item ID that belongs to the store key', () => {
    expect(validatedStoreIdentity({ itemID: '', publicKey: '' })).toBeNull();
    expect(validatedStoreIdentity(TEST_PRODUCTION_IDENTITY)).toEqual(TEST_PRODUCTION_IDENTITY);
    expect(() =>
      validatedStoreIdentity({ itemID: TEST_PRODUCTION_EXTENSION_ID, publicKey: '' }),
    ).toThrowError(/set together/);
    expect(() =>
      validatedStoreIdentity({ itemID: 'a'.repeat(32), publicKey: TEST_PRODUCTION_PUBLIC_KEY }),
    ).toThrowError(/does not match/);
    expect(() =>
      validatedStoreIdentity({ itemID: 'z'.repeat(32), publicKey: TEST_PRODUCTION_PUBLIC_KEY }),
    ).toThrowError(/range a-p/);
  });

  it('reads the key as the store shows it, between header lines', () => {
    const shown = `-----BEGIN PUBLIC KEY-----\r\n${TEST_PRODUCTION_PUBLIC_KEY.replace(/(.{64})/g, '$1\r\n')}\r\n-----END PUBLIC KEY-----\n`;
    expect(publicKeyFromStoreText(shown)).toBe(TEST_PRODUCTION_PUBLIC_KEY);
    expect(publicKeyFromStoreText(TEST_PRODUCTION_PUBLIC_KEY)).toBe(TEST_PRODUCTION_PUBLIC_KEY);
  });

  it('builds a keyless draft before the Web Store assigns its identity', () => {
    const manifest = buildManifest('draft');

    expect(manifest.name).toBe('Curfew Browser');
    expect(manifest).not.toHaveProperty('key');
  });

  it('rejects malformed keys and the development identity', () => {
    for (const publicKey of ['not base64', 'AQIDBA==']) {
      expect(() => validatedStoreIdentity({ itemID: 'a'.repeat(32), publicKey })).toThrowError(
        /public key/i,
      );
    }
    expect(() =>
      validatedStoreIdentity({
        itemID: DEVELOPMENT_EXTENSION_ID,
        publicKey: DEVELOPMENT_PUBLIC_KEY,
      }),
    ).toThrowError(/development identity/i);
    expect(() =>
      validatedStoreIdentity({ itemID: 'a'.repeat(32), publicKey: TEST_NON_RSA_PUBLIC_KEY }),
    ).toThrowError(/RSA public key/i);
  });
});
