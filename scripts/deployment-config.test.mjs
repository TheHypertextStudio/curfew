import './repository-root.mjs';
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile, mkdtemp, writeFile, rm, mkdir, copyFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { createHash, generateKeyPairSync } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import {
  extensionIDFromPublicKey,
  publicKeyFromStoreText,
  readStoreIdentity,
} from '../web/extension/scripts/identity.mjs';
const implementation = new URL('./deployment-config.mjs', import.meta.url);
async function config() {
  await assert.doesNotReject(
    () => readFile(implementation),
    'deployment configuration loader must exist',
  );
  return import(implementation.href);
}
const fixture = {
  siteOrigin: 'https://example.net',
  accountOrigin: 'https://account.example.net',
  syncOrigin: 'https://sync.example.net',
  licenseOrigin: 'https://license.example.net',
  passkeyRPID: 'example.net',
  recoveryEmailFrom: 'accounts@example.net',
};
test('local license tooling uses its canonical sender and purchase portal', async () => {
  const manifest = JSON.parse(await readFile('deployment/environments.json', 'utf8'));
  const local = JSON.parse(await readFile('web/worker/wrangler.local.json', 'utf8'));
  assert.equal(local.vars.RESTORE_EMAIL_FROM, manifest.environments.local.recoveryEmailFrom);
  assert.deepEqual(
    local.send_email.find((binding) => binding.name === 'EMAIL').allowed_sender_addresses,
    [manifest.environments.local.recoveryEmailFrom],
  );
  assert.equal(
    local.vars.PURCHASE_PORTAL_URL,
    manifest.environments.local.purchasePortalOrigin ?? manifest.environments.local.siteOrigin,
  );
  assert.equal(local.vars.STRIPE_MODE, 'test');
  assert.equal(local.workers_dev, false);
});
test('Curfew staging uses its product domain while keeping production isolated', async () => {
  const { createArtifact, resolveEnvironment } = await config();
  const manifest = JSON.parse(await readFile('deployment/environments.json', 'utf8'));
  const production = resolveEnvironment(manifest.environments.production, 'production');
  const staging = resolveEnvironment(manifest.environments.staging, 'staging');
  assert.deepEqual(
    [staging.siteOrigin, staging.accountOrigin, staging.syncOrigin, staging.licenseOrigin],
    [
      'https://staging.thecurfew.app',
      'https://account-staging.thecurfew.app',
      'https://sync-staging.thecurfew.app',
      'https://license-staging.thecurfew.app',
    ],
  );
  assert.equal(staging.passkeyRPID, 'staging.thecurfew.app');
  assert.ok(
    staging.retiredServiceOrigins.includes(staging.legacySiteOrigin),
    'The old portal also served authenticated requests and must remain attached only as a retired authority',
  );
  assert.equal(staging.purchasePortalOrigin, staging.siteOrigin);
  assert.equal(staging.recoveryEmailFrom, 'accounts@thecurfew.app');
  assert.deepEqual(
    [
      production.siteOrigin,
      production.accountOrigin,
      production.syncOrigin,
      production.licenseOrigin,
    ],
    [
      'https://thecurfew.app',
      'https://account.thecurfew.app',
      'https://sync.thecurfew.app',
      'https://license.thecurfew.app',
    ],
  );
  assert.doesNotThrow(() => createArtifact(manifest, 'a'.repeat(40)));
});
test('derives all endpoint consumers from a different approved deployment', async () => {
  const { resolveEnvironment } = await config();
  const result = resolveEnvironment(fixture, 'production');
  assert.equal(result.accountPortal, 'https://example.net/account');
  assert.equal(result.mcpResource, 'https://sync.example.net/mcp');
  assert.equal(
    result.remoteCommandJWKS,
    'https://sync.example.net/.well-known/curfew-command-jwks.json',
  );
  assert.equal(result.nativeCallback, 'https://account.example.net/oauth/callback/native/macos');
  assert.equal(result.appcast, 'https://example.net/appcast.xml');
  assert.equal(result.pricing, 'https://example.net/#plus');
  assert.equal(result.purchasePortalOrigin, fixture.siteOrigin);
});
test('a separate purchase website preserves account and passkey identity', async () => {
  const { resolveEnvironment } = await config();
  const result = resolveEnvironment(
    { ...fixture, purchasePortalOrigin: 'https://website.example.net' },
    'staging',
  );
  assert.equal(result.purchasePortalOrigin, 'https://website.example.net');
  assert.equal(result.pricing, 'https://website.example.net/#plus');
  assert.equal(result.accountPortal, 'https://example.net/account');
  assert.equal(result.passkeyRPID, 'example.net');
  for (const purchasePortalOrigin of [
    'http://website.example.net',
    'https://website.example.net/restore',
    'https://user:password@website.example.net',
    'https://website.example.net?q=x',
  ]) {
    assert.throws(
      () => resolveEnvironment({ ...fixture, purchasePortalOrigin }, 'staging'),
      /purchasePortalOrigin/,
    );
  }
});
test('staging purchase websites cannot use a production service origin', async () => {
  const { createArtifact } = await config();
  for (const purchasePortalOrigin of [fixture.siteOrigin, fixture.licenseOrigin]) {
    assert.throws(
      () =>
        createArtifact(
          {
            version: 1,
            environments: {
              production: fixture,
              staging: {
                siteOrigin: 'https://staging.example.net',
                accountOrigin: 'https://account.staging.example.net',
                syncOrigin: 'https://sync.staging.example.net',
                licenseOrigin: 'https://license.staging.example.net',
                passkeyRPID: 'staging.example.net',
                recoveryEmailFrom: 'accounts@staging.example.net',
                purchasePortalOrigin,
              },
            },
          },
          'a'.repeat(40),
        ),
      /isolated/,
    );
  }
});
test('rejects insecure or ambiguous trust configuration', async () => {
  const { resolveEnvironment } = await config();
  for (const siteOrigin of [
    'http://example.net',
    'https://user:secret@example.net',
    'https://example.net/path',
    'https://example.net?q=x',
    'https://example.net#x',
    'https://example.net:8443',
  ]) {
    assert.throws(() => resolveEnvironment({ ...fixture, siteOrigin }, 'production'));
  }
  assert.throws(() => resolveEnvironment({ ...fixture, passkeyRPID: 'evil.net' }, 'production'));
  assert.throws(() => resolveEnvironment({ ...fixture, syncOrigin: undefined }, 'production'));
});
test('permits HTTP only on loopback in the explicit local profile', async () => {
  const { resolveEnvironment } = await config();
  const local = {
    ...fixture,
    siteOrigin: 'http://localhost:4321',
    accountOrigin: 'http://localhost:8787',
    syncOrigin: 'http://localhost:8787',
    licenseOrigin: 'http://localhost:8788',
    passkeyRPID: 'localhost',
  };
  assert.equal(resolveEnvironment(local, 'local').mcpResource, 'http://localhost:8787/mcp');
  assert.throws(() => resolveEnvironment({ ...local, syncOrigin: 'http://example.net' }, 'local'));
});
test('configuration artifacts are deterministic and bind content to source revision', async () => {
  const { createArtifact, verifyArtifact } = await config();
  const manifest = { version: 1, environments: { production: fixture } };
  const artifact = createArtifact(manifest, 'a'.repeat(40));
  assert.deepEqual(artifact, createArtifact(manifest, 'a'.repeat(40)));
  assert.equal(
    artifact.sha256,
    createHash('sha256').update(JSON.stringify(artifact.manifest)).digest('hex'),
  );
  verifyArtifact(artifact, artifact.sha256, artifact.sourceCommit);
  assert.throws(() =>
    verifyArtifact(
      { ...artifact, manifest: { version: 999 } },
      artifact.sha256,
      artifact.sourceCommit,
    ),
  );
  assert.throws(() => verifyArtifact(artifact, artifact.sha256, 'b'.repeat(40)));
});

test('artifact generation rejects production origins reused by staging', async () => {
  const { createArtifact } = await config();
  assert.throws(
    () =>
      createArtifact(
        {
          version: 1,
          environments: {
            production: fixture,
            staging: {
              ...fixture,
              siteOrigin: 'https://staging.example.net',
              passkeyRPID: 'staging.example.net',
            },
          },
        },
        'a'.repeat(40),
      ),
    /isolated/,
  );
});

test('native builds record the same immutable configuration identity as services', async () => {
  const { createArtifact, nativeBuildIdentity } = await config();
  const artifact = createArtifact(
    { version: 1, environments: { production: fixture } },
    'a'.repeat(40),
  );
  const identity = nativeBuildIdentity(artifact);
  assert.match(identity, new RegExp(`CURFEW_CONFIGURATION_COMMIT = ${artifact.sourceCommit}`));
  assert.match(identity, new RegExp(`CURFEW_CONFIGURATION_SHA256 = ${artifact.sha256}`));
});

test('service builds load only the independently approved artifact identity', async (t) => {
  const { createArtifact, loadDeploymentArtifact } = await config();
  const directory = await mkdtemp(join(tmpdir(), 'curfew-artifact-loader-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const artifact = createArtifact(
    { version: 1, environments: { production: fixture } },
    'a'.repeat(40),
  );
  const artifactPath = join(directory, 'environment.json');
  await writeFile(artifactPath, JSON.stringify(artifact));
  const identity = {
    artifactPath,
    expectedHash: artifact.sha256,
    expectedCommit: artifact.sourceCommit,
  };
  const result = await loadDeploymentArtifact('production', identity);
  assert.equal(result.licenseOrigin, fixture.licenseOrigin);
  assert.equal(result.sha256, artifact.sha256);
  assert.equal(result.sourceCommit, artifact.sourceCommit);
  assert.ok(Object.isFrozen(result));
  await assert.rejects(() =>
    loadDeploymentArtifact('production', {
      ...identity,
      expectedCommit: 'b'.repeat(40),
    }),
  );
  await assert.rejects(() =>
    loadDeploymentArtifact('production', {
      ...identity,
      expectedHash: 'b'.repeat(64),
    }),
  );
  await assert.rejects(() => loadDeploymentArtifact('staging', identity));
});

test('a build without a supplied artifact binds the manifest committed at HEAD', async (t) => {
  const { createArtifact, loadDeploymentArtifact } = await config();
  const root = await mkdtemp(join(tmpdir(), 'curfew-artifact-checkout-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const manifest = { version: 1, environments: { production: fixture } };
  await mkdir(join(root, 'deployment'));
  await writeFile(join(root, 'deployment/environments.json'), JSON.stringify(manifest));
  const git = (...args) => execFileSync('git', args, { cwd: root, encoding: 'utf8' }).trim();
  git('init', '-q');
  git('add', 'deployment/environments.json');
  git('-c', 'user.name=test', '-c', 'user.email=test@example.net', 'commit', '-qm', 'manifest');
  const head = git('rev-parse', 'HEAD');
  const checkout = { artifactPath: undefined, root };
  const result = await loadDeploymentArtifact('production', checkout);
  assert.equal(result.sourceCommit, head);
  assert.equal(result.sha256, createArtifact(manifest, head).sha256);
  assert.equal(result.licenseOrigin, fixture.licenseOrigin);
  await writeFile(
    join(root, 'deployment/environments.json'),
    JSON.stringify({
      version: 1,
      environments: { production: { ...fixture, licenseOrigin: 'https://other.example.net' } },
    }),
  );
  await assert.rejects(() => loadDeploymentArtifact('production', checkout), /committed/);
});

test('signed app flavors retain the default Keychain access group used by existing credentials', async () => {
  for (const [path, expected] of [
    ['Curfew/Curfew.entitlements', '$(AppIdentifierPrefix)studio.hypertext.curfew.studio.dev'],
    ['Curfew/Curfew-Release.entitlements', '$(AppIdentifierPrefix)studio.hypertext.curfew'],
  ]) {
    const entitlements = JSON.parse(
      execFileSync('plutil', ['-convert', 'json', '-o', '-', path], {
        encoding: 'utf8',
      }),
    );
    assert.deepEqual(entitlements['keychain-access-groups'], [expected], path);
  }
});

test('deployment generation preserves the retained Keychain group when rewriting account associations', async (t) => {
  const { generateDeployment } = await config();
  // Keep the fixture under the source checkout so provenance resolves from its real Git parent.
  const root = await mkdtemp(join(process.cwd(), '.keychain-generation-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  for (const folder of [
    'deployment',
    'Curfew',
    'landing/public',
    'CurfewKit/Sources/CurfewKit/Sync',
    'web/worker',
  ])
    await mkdir(join(root, folder), { recursive: true });
  const manifest = JSON.parse(await readFile('deployment/environments.json', 'utf8'));
  manifest.environments.production.accountOrigin = 'https://account.updated.example.net';
  manifest.environments.staging.accountOrigin = 'https://account-staging.updated.example.net';
  manifest.environments.local.siteOrigin = 'http://localhost:5432';
  manifest.environments.local.purchasePortalOrigin = 'http://localhost:5433';
  manifest.environments.local.recoveryEmailFrom = 'accounts@updated.example.net';
  await writeFile(join(root, 'deployment/environments.json'), JSON.stringify(manifest));
  for (const path of [
    'deployment/chrome-extension.json',
    'Curfew/Curfew-Release.entitlements',
    'Curfew/Curfew.entitlements',
    'landing/public/sitemap.xml',
    'landing/public/robots.txt',
    'web/worker/wrangler.local.json',
  ])
    await copyFile(path, join(root, path));
  await generateDeployment(root);
  const local = JSON.parse(await readFile(join(root, 'web/worker/wrangler.local.json'), 'utf8'));
  assert.equal(local.vars.RESTORE_EMAIL_FROM, 'accounts@updated.example.net');
  assert.deepEqual(local.send_email[0].allowed_sender_addresses, ['accounts@updated.example.net']);
  assert.equal(local.vars.PURCHASE_PORTAL_URL, 'http://localhost:5433');
  assert.equal(local.vars.STRIPE_MODE, 'test');
  assert.equal(local.name, 'curfew-license-local');
  assert.equal(local.kv_namespaces[0].id, '00000000000000000000000000000000');
  for (const [path, expected] of [
    ['Curfew/Curfew-Release.entitlements', '$(AppIdentifierPrefix)studio.hypertext.curfew'],
    ['Curfew/Curfew.entitlements', '$(AppIdentifierPrefix)studio.hypertext.curfew.studio.dev'],
  ]) {
    const entitlements = JSON.parse(
      execFileSync('plutil', ['-convert', 'json', '-o', '-', join(root, path)], {
        encoding: 'utf8',
      }),
    );
    assert.deepEqual(entitlements['keychain-access-groups'], [expected]);
    assert.ok(
      entitlements['com.apple.developer.associated-domains'].includes(
        path.includes('Release')
          ? 'applinks:account.updated.example.net'
          : 'applinks:account-staging.updated.example.net',
      ),
    );
  }
});

const plistAsJSON = (path) =>
  JSON.parse(execFileSync('plutil', ['-convert', 'json', '-o', '-', path], { encoding: 'utf8' }));

test('one command gives the store identity to both the Mac app and the extension', async (t) => {
  const { setChromeExtensionIdentity } = await config();
  const root = await mkdtemp(join(process.cwd(), '.store-identity-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  for (const path of [
    'deployment/environments.json',
    'Curfew/Curfew-Release.entitlements',
    'Curfew/Curfew.entitlements',
    'landing/public/sitemap.xml',
    'landing/public/robots.txt',
    'web/worker/wrangler.local.json',
  ]) {
    await mkdir(dirname(join(root, path)), { recursive: true });
    await copyFile(path, join(root, path));
  }
  await mkdir(join(root, 'CurfewKit/Sources/CurfewKit/Sync'), { recursive: true });

  const { publicKey } = generateKeyPairSync('rsa', {
    modulusLength: 2048,
    publicKeyEncoding: { type: 'spki', format: 'pem' },
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
  });
  const itemID = extensionIDFromPublicKey(publicKeyFromStoreText(publicKey));
  await assert.rejects(
    () => setChromeExtensionIdentity('a'.repeat(32), publicKey, root),
    /does not match/,
  );
  await setChromeExtensionIdentity(`${itemID}\n`, publicKey, root);

  assert.equal(
    (await readStoreIdentity(join(root, 'deployment/chrome-extension.json'))).itemID,
    itemID,
  );
  assert.match(
    await readFile(join(root, 'deployment/generated/CurfewEndpoints.xcconfig'), 'utf8'),
    new RegExp(`^CURFEW_BROWSER_EXTENSION_ID = ${itemID}$`, 'm'),
  );
});

test('the released Mac app carries the store item ID the extension is built with', async () => {
  const identity = await readStoreIdentity();
  const settings = await readFile('deployment/generated/CurfewEndpoints.xcconfig', 'utf8');
  assert.equal(
    settings.match(/^CURFEW_BROWSER_EXTENSION_ID =(.*)$/m)?.[1].trim(),
    identity?.itemID ?? '',
  );

  // Xcode ignores INFOPLIST_KEY settings for an app that has its own Info.plist,
  // so the ID reaches the app only through this entry.
  const key = 'INFOPLIST_KEY_CurfewBrowserExtensionID';
  assert.equal(plistAsJSON('Curfew/Info.plist').CurfewBrowserExtensionID, `$(${key})`);
  const { objects } = plistAsJSON('Curfew.xcodeproj/project.pbxproj');
  const builds = Object.values(objects).filter(
    ({ buildSettings }) => buildSettings && key in buildSettings,
  );
  assert.deepEqual(
    Object.fromEntries(builds.map(({ name, buildSettings }) => [name, buildSettings[key]])),
    { Debug: '', Release: '$(CURFEW_BROWSER_EXTENSION_ID)' },
  );
  // A value set on a target would hide the generated one.
  assert.ok(
    Object.values(objects).every(
      ({ buildSettings }) => !buildSettings || !('CURFEW_BROWSER_EXTENSION_ID' in buildSettings),
    ),
  );
});
