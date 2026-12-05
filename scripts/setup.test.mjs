import test from "node:test";
import assert from "node:assert/strict";
import {
  mkdtemp,
  mkdir,
  copyFile,
  writeFile,
  readFile,
  rm,
} from "node:fs/promises";
import { join, delimiter } from "node:path";
import { tmpdir } from "node:os";
import { spawnSync } from "node:child_process";

async function setupFixture(t, key, args, { embeddedKey = "", skipKeypair = true } = {}) {
  const root = await mkdtemp(join(tmpdir(), "curfew-setup-plan-"));
  t.after(() => rm(root, { recursive: true, force: true }));
  for (const path of ["scripts", "deployment/generated", "web/worker", "bin", "Curfew/Core/Features"]) {
    await mkdir(join(root, path), { recursive: true });
  }
  await copyFile(
    new URL("./setup.mjs", import.meta.url),
    join(root, "scripts/setup.mjs"),
  );
  await writeFile(
    join(root, "deployment/generated/environments.mjs"),
    `export default { production: { siteOrigin: 'https://account.example.net', purchasePortalOrigin: 'https://website.example.net', licenseOrigin: 'https://license.example.net' } };`,
  );
  await writeFile(
    join(root, "Curfew/Core/Features/LicenseGate.swift"),
    `static let configuredPublicKeyBase64 = "${embeddedKey}"\n`,
  );
  await writeFile(
    join(root, "bin/pnpm"),
    `#!/usr/bin/env node
import { appendFileSync } from 'node:fs';
appendFileSync(${JSON.stringify(join(root, "provider-commands"))}, JSON.stringify(process.argv.slice(2)) + '\\n');
console.log('Hypertext Studio 00000000000000000000000000000000');
`,
    { mode: 0o755 },
  );
  const result = spawnSync(
    process.execPath,
    [join(root, "scripts/setup.mjs"), ...args],
    {
      cwd: root,
      encoding: "utf8",
      env: {
        PATH: join(root, "bin") + delimiter + process.env.PATH,
        STRIPE_API_KEY: key,
        SKIP_WORKER: "1",
        SKIP_KEYPAIR: skipKeypair ? "1" : "",
        SKIP_STRIPE: "1",
      },
    },
  );
  return { result, root };
}

test("production setup review names the purchase website's checkout confirmation", async (t) => {
  const { result } = await setupFixture(t, "sk_live_fixture", ["--live"]);
  assert.equal(result.status, 0, result.stderr);
  assert.ok(
    result.stdout.includes(
      "https://website.example.net/success.html?session_id={CHECKOUT_SESSION_ID}",
    ),
  );
  assert.ok(
    !result.stdout.includes("https://account.example.net/success.html"),
  );
});

test("the legacy production bootstrap rejects test payment credentials before provider access", async (t) => {
  const { result, root } = await setupFixture(t, "sk_test_fixture", ["--yes"]);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /production.*test|test.*production/i);
  await assert.rejects(readFile(join(root, "provider-commands")), {
    code: "ENOENT",
  });
});

test("the bootstrap never replaces the signing key that shipped apps trust", async (t) => {
  const { result, root } = await setupFixture(t, "sk_live_fixture", ["--yes", "--live"], {
    embeddedKey: "fixture-public-key",
    skipKeypair: false,
  });
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /already embeds a license key/);
  await assert.rejects(readFile(join(root, "provider-commands")), {
    code: "ENOENT",
  });
});

test("the bootstrap sets a signing key only where the app has none", async (t) => {
  const { result, root } = await setupFixture(t, "sk_live_fixture", ["--yes", "--live"], {
    skipKeypair: false,
  });
  assert.equal(result.status, 0, result.stderr);
  const commands = await readFile(join(root, "provider-commands"), "utf8");
  assert.match(commands, /LICENSE_PRIVATE_KEY/);
  const gate = await readFile(join(root, "Curfew/Core/Features/LicenseGate.swift"), "utf8");
  assert.match(gate, /configuredPublicKeyBase64 = "[A-Za-z0-9+/]{43}="/);
});

test("the bootstrap finds the key and subscribes to every event the issuer handles", async () => {
  const gate = await readFile(
    new URL("../Curfew/Core/Features/LicenseGate.swift", import.meta.url), "utf8",
  );
  assert.match(gate, /configuredPublicKeyBase64 = "[^"]+"/);

  const core = await readFile(new URL("../web/worker/src/core.ts", import.meta.url), "utf8");
  const setup = await readFile(new URL("./setup.mjs", import.meta.url), "utf8");
  const dispatch = core.slice(core.indexOf("switch (event.type)"));
  const handled = [...dispatch.slice(0, dispatch.indexOf("default:")).matchAll(/case '([^']+)'/g)];
  assert.ok(handled.length >= 7);
  for (const [, name] of handled) assert.ok(setup.includes(`"${name}"`), name);
});
