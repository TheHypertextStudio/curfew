import { createHash, createPublicKey } from 'node:crypto';
import { readFile } from 'node:fs/promises';

export const DEVELOPMENT_EXTENSION_ID = 'loammdknmfbkjnckaeeagnmakinknbck';
export const DEVELOPMENT_PUBLIC_KEY =
  'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAnkryYyqIa7WjKAl8AMW9WssGLFlpm7HD7ThzyVexN7/Udrqdra5KpUPzXodE78gPCHMb9wPpguwgF/vD1impEdDEsDkzpIxN4aDWGxZxTDkxxWtmOntOS2YKWwGnbpz5myGO7gC/SSkc9zWOwSH8q6HbzWys0gaSJFNparL6kk+2COd/MUXwG88FYfqDgehlPn61LLvBOtNHjI8k8f2OxZL0P9VjF4DospQpDTLzq40kSRQAlV6iEnQEYWeKtaR0XgWtfDYM8x6phmprONuAE1xhbWAtZ+xZYB2HwOsE2zTwKBMUqOgcZRBoq1ShYvYLWv9rAF6MjjSsk8TOwVVnrwIDAQAB';

/** The one file that says which Chrome Web Store item this extension is. */
export const STORE_IDENTITY_URL = new URL(
  '../../../deployment/chrome-extension.json',
  import.meta.url,
);

const extensionIDAlphabet = 'abcdefghijklmnop';

/** @param {string} publicKey */
export function extensionIDFromPublicKey(publicKey) {
  const keyBytes = Buffer.from(publicKey, 'base64');
  if (
    keyBytes.length === 0 ||
    keyBytes.toString('base64').replace(/=+$/, '') !== publicKey.replace(/=+$/, '')
  ) {
    throw new Error('The Chrome extension public key must be valid base64');
  }
  try {
    const key = createPublicKey({ key: keyBytes, format: 'der', type: 'spki' });
    if (key.asymmetricKeyType !== 'rsa') {
      throw new Error('not RSA');
    }
  } catch {
    throw new Error(
      'The Chrome extension public key must be a valid RSA public key in DER SPKI format',
    );
  }
  const prefix = createHash('sha256').update(keyBytes).digest().subarray(0, 16);
  return [...prefix]
    .flatMap((byte) => [extensionIDAlphabet[byte >> 4], extensionIDAlphabet[byte & 0x0f]])
    .join('');
}

/**
 * The store shows the key between PEM header lines, but a manifest takes only
 * the text between them.
 * @param {string} text
 */
export function publicKeyFromStoreText(text) {
  return text.replace(/-----(BEGIN|END) PUBLIC KEY-----/g, '').replace(/\s+/g, '');
}

/**
 * @param {{itemID?: string, publicKey?: string}} identity
 * @returns {{itemID: string, publicKey: string} | null} null until the store
 *   has given the extension an identity.
 */
export function validatedStoreIdentity({ itemID = '', publicKey = '' }) {
  if (!itemID && !publicKey) return null;
  if (!itemID || !publicKey) {
    throw new Error('The store item ID and the public key must be set together');
  }
  if (!/^[a-p]{32}$/.test(itemID)) {
    throw new Error('The store item ID must be 32 characters in the range a-p');
  }
  if (publicKey === DEVELOPMENT_PUBLIC_KEY || itemID === DEVELOPMENT_EXTENSION_ID) {
    throw new Error('The store identity cannot be the development identity');
  }
  const derivedID = extensionIDFromPublicKey(publicKey);
  if (derivedID !== itemID) {
    throw new Error(`The public key belongs to item ${derivedID}, which does not match ${itemID}`);
  }
  return { itemID, publicKey };
}

/** @param {string | URL} [file] */
export async function readStoreIdentity(file = STORE_IDENTITY_URL) {
  return validatedStoreIdentity(JSON.parse(await readFile(file, 'utf8')));
}
