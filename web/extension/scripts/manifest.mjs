import deployment from '../../../deployment/generated/environments.mjs';
import { DEVELOPMENT_PUBLIC_KEY } from './identity.mjs';

/**
 * @param {"development" | "draft" | "production"} flavor
 * @param {{itemID: string, publicKey: string} | null} [storeIdentity]
 */
export function buildManifest(flavor, storeIdentity = null) {
  if (flavor === 'production' && !storeIdentity) {
    throw new Error(
      'A production build needs the Chrome Web Store identity. Set it with ' +
        'node scripts/deployment-config.mjs chrome-extension <item ID> <public key file>.',
    );
  }
  const publicKey =
    flavor === 'development'
      ? DEVELOPMENT_PUBLIC_KEY
      : flavor === 'production'
        ? storeIdentity?.publicKey
        : undefined;
  return {
    manifest_version: 3,
    minimum_chrome_version: '120',
    name: flavor === 'development' ? 'Curfew Browser (Development)' : 'Curfew Browser',
    description: 'Limits Chrome to the websites you choose during a Curfew work block.',
    version: '0.1.0',
    ...(publicKey ? { key: publicKey } : {}),
    homepage_url: deployment.production.siteOrigin,
    icons: {
      16: 'icons/icon-16.png',
      32: 'icons/icon-32.png',
      48: 'icons/icon-48.png',
      128: 'icons/icon-128.png',
    },
    action: {
      default_popup: 'popup.html',
      default_title: 'Curfew',
    },
    permissions: [
      'declarativeNetRequest',
      'storage',
      'tabs',
      'webNavigation',
      'nativeMessaging',
      'alarms',
    ],
    host_permissions: ['http://*/*', 'https://*/*'],
    background: { service_worker: 'background.js', type: 'module' },
  };
}
