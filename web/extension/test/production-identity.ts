import { writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';

// This key exists only to exercise production identity checks without using a
// real Chrome Web Store identity.
export const TEST_PRODUCTION_PUBLIC_KEY =
  'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAt85LO7WEKCiSZ+mYs0ayJs02dZ9cRsj62ffOpwycvXLVH68ThOuXTAR08Qy9y4Em4uVmpQiUgJZzPl8kEoEC/Nkdh+FxKsULsxvs3TYSj1+XRVM+k/pUjCbYCN56+lLyMJ18Ql84YytL5a0J4j/SpLkG5nXqUQbK8E4bJOxsHSKeKsK/ZXDcFKyAWrFvzBJ2E7VvZG9Fv6j8voeTofB20D9j8VHVQvNBV1Hq2uc1a2G1KAlM9VhqsEG9HzW/M8Nj5T0t+2LMmB6v8yLMDtBSyPxpPXXjn5djIbg4Ag5o4kx8lWsHZMT4M6x8PpZQiIsSNwywVBTmA2BYc9h8pujrvwIDAQAB';
export const TEST_PRODUCTION_EXTENSION_ID = 'phnghkpcfedclgdipjihllgcbknjbfdk';
export const TEST_NON_RSA_PUBLIC_KEY =
  'MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAETvNIkE5NIsMMsnUJ8mKz6iS1bLStO7Qu0WAWiZ7VyxzBKnJghTXySykMVEtFx26q0Jn8ws9hicoFVh4S0Fu7hw==';

export const TEST_PRODUCTION_IDENTITY = {
  itemID: TEST_PRODUCTION_EXTENSION_ID,
  publicKey: TEST_PRODUCTION_PUBLIC_KEY,
};

/** Writes an identity file, so no test depends on whether the store gave one yet. */
export async function identityArguments(
  directory: string,
  identity: { itemID: string; publicKey: string } = TEST_PRODUCTION_IDENTITY,
) {
  const file = resolve(directory, 'chrome-extension.json');
  await writeFile(file, JSON.stringify(identity));
  return ['--identity', file];
}
