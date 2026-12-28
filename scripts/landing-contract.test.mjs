import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const landing = path.join(root, 'landing');

async function html(name) {
  return readFile(path.join(landing, 'src/pages', name.replace(/\.html$/, '.astro')), 'utf8');
}

function compact(source) {
  return source.replace(/\s+/g, ' ');
}

test('every public page header offers the same account entry point', async () => {
  const sharedHeader = await readFile(
    path.join(landing, 'public/site-assets/design/components.mjs'),
    'utf8',
  );
  assert.ok(sharedHeader.includes('href="/account"'));
  const names = (await readdir(path.join(landing, 'src/pages')))
    .filter((name) => name.endsWith('.astro'))
    .map((name) => name.replace(/\.astro$/, '.html'));
  for (const name of names) {
    const source = await html(name);
    if (!source.includes('<header class="site-header">')) continue;
    assert.match(
      source,
      /<a class="nav-account" href="\/account">\s*Open Account\s*<\/a>/,
      `${name} must link to the same-origin account portal`,
    );
  }
});

test('the product story describes current Mac support and future cross-platform sync', async () => {
  const source = compact(await readFile(path.join(landing, 'src/content/home.html'), 'utf8'));
  assert.match(source, /Curfew runs on Macs with macOS 26 or later/);
  assert.match(
    source,
    /End-to-end encrypted sync across your Macs and Android phone \(beta\), plus widgets\. Coming soon\./,
  );
  assert.match(source, /Android beta on GitHub/);
  assert.doesNotMatch(source, /play\.google\.com/i);
});

test('account-era legal pages state the privacy, security, recovery, and purchase boundaries', async () => {
  const policy = async (name) =>
    compact(await readFile(path.join(landing, 'src/content', name + '.html'), 'utf8'));
  const privacy = await policy('privacy');
  const terms = await policy('terms');
  const security = await policy('security');
  const retention = await policy('retention');

  assert.match(privacy, /Accounts are optional\./);
  assert.match(privacy, /end-to-end encrypted/i);
  assert.match(
    privacy,
    /account identity, purchase records, device connections, and security activity/i,
  );
  assert.match(privacy, /Cloudflare forwards support email to Google Workspace/i);
  assert.match(privacy, /remote unlock/i);
  assert.match(terms, /lifetime license or subscription/i);
  assert.match(terms, /Stripe handles payment details and receipts/i);
  assert.doesNotMatch(terms, /merchant of record/i);
  assert.match(security, /You sign in with a passkey/);
  assert.match(security, /Use a recovery code to regain access to your account sign-in/);
  assert.match(security, /For those you need your Curfew Recovery Key/);
  assert.match(security, /can’t read your settings/);
  for (const detail of [
    /end-to-end encrypted/,
    /random 256-bit account key/,
    /AES-256-GCM/,
    /HKDF-SHA256/,
    /P-256 signing key/,
    /HPKE/,
    /OAuth 2\.1 with PKCE/,
    /We can see your account email/,
  ]) {
    assert.match(security, detail);
  }
  assert.match(security, /must ask you each time unless/i);
  assert.match(security, /lasts 5 to 60 minutes, and is recorded/i);
  assert.doesNotMatch(security, /AAL2|Better Auth|namespace key|coordinator|audience-bound/i);
  assert.match(retention, /delete your Curfew account/i);
  assert.match(retention, /export/i);
});
