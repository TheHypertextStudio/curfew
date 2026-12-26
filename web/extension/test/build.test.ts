import { execFile } from 'node:child_process';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { resolve } from 'node:path';
import { promisify } from 'node:util';

import { afterEach, describe, expect, it } from 'vitest';

import { DEVELOPMENT_PUBLIC_KEY } from '../scripts/identity.mjs';
import { identityArguments, TEST_PRODUCTION_PUBLIC_KEY } from './production-identity';

const run = promisify(execFile);
const temporaryDirectories: string[] = [];

afterEach(async () => {
  await Promise.all(
    temporaryDirectories
      .splice(0)
      .map((directory) => rm(directory, { recursive: true, force: true })),
  );
});

async function build(
  flavor: 'development' | 'draft' | 'production',
  identity?: { itemID: string; publicKey: string },
) {
  const output = await mkdtemp(resolve(tmpdir(), `curfew-extension-${flavor}-`));
  temporaryDirectories.push(output);
  const identityDirectory = await mkdtemp(resolve(tmpdir(), 'curfew-extension-identity-'));
  temporaryDirectories.push(identityDirectory);
  await run(process.execPath, [
    resolve('scripts/build.mjs'),
    flavor,
    '--outdir',
    output,
    ...(await identityArguments(identityDirectory, identity)),
  ]);
  return {
    background: await readFile(resolve(output, 'background.js'), 'utf8'),
    blocker: await readFile(resolve(output, 'blocker.html'), 'utf8'),
    blockerScript: await readFile(resolve(output, 'blocker.js'), 'utf8'),
    manifest: JSON.parse(await readFile(resolve(output, 'manifest.json'), 'utf8')) as {
      key?: string;
      name: string;
      homepage_url: string;
      icons: Record<string, string>;
    },
    output,
  };
}

describe('extension build', () => {
  it('pins the development identity and development native host', async () => {
    const output = await build('development');

    expect(output.manifest.key).toBe(DEVELOPMENT_PUBLIC_KEY);
    expect(output.background).toContain('studio.hypertext.curfew.dev.browser');
    expect(output.background).not.toContain('"studio.hypertext.curfew.browser"');
  });

  it('uses the explicit production identity and only the production native host', async () => {
    const output = await build('production');

    expect(output.manifest.key).toBe(TEST_PRODUCTION_PUBLIC_KEY);
    expect(output.background).toContain('studio.hypertext.curfew.browser');
    expect(output.background).not.toContain('studio.hypertext.curfew.dev.browser');
  });

  it('builds a keyless first-upload draft against the production native host', async () => {
    const output = await build('draft');

    expect(output.manifest.name).toBe('Curfew Browser');
    expect(output.manifest.key).toBeUndefined();
    expect(output.background).toContain('studio.hypertext.curfew.browser');
    expect(output.background).not.toContain('studio.hypertext.curfew.dev.browser');
    expect(output.blockerScript).not.toContain('Complete LVBT social strategy');
  });

  it('packages the blocker as an extension-local justification form', async () => {
    const output = await build('production');

    expect(output.blocker).toContain('<form id="review-form"');
    expect(output.blocker).toContain('id="justification"');
    expect(output.blocker.match(/<textarea/g)).toHaveLength(1);
    expect(output.blocker).not.toContain('challenge-answer');
    expect(output.blocker).not.toContain('http://');
    expect(output.blocker).not.toContain('https://');
  });

  it('builds one focused access request without self-narrating chrome', async () => {
    const output = await build('production');

    expect(output.blocker).toContain('<svg class="brand-mark" viewBox="0 0 48 36"');
    expect(output.blocker).toContain('id="domain"');
    expect(output.blocker).toContain('id="task-title"');
    expect(output.blocker).toContain('<h1 class="host" id="target-host"');
    expect(output.blocker).toContain('id="target-host"');
    expect(output.blocker).toContain('id="question"');
    expect(output.blocker).toContain('id="justification"');
    expect(output.blocker).toContain('>Request access</button>');

    for (const narration of [
      'DESTINATION HELD',
      'ACTIVE TASK',
      'Stop. Name the work.',
      'Your plan and deliverable',
      'Unknown destinations stay blocked',
    ]) {
      expect(output.blocker).not.toContain(narration);
    }
  });

  it('draws the blocked page with the Curfew design system and its fonts', async () => {
    const output = await build('production');

    expect(output.blocker).toContain('<link rel="stylesheet" href="tokens.css" />');
    expect(output.blocker).toContain('<script src="theme-init.js"></script>');
    const tokens = await readFile(resolve(output.output, 'tokens.css'), 'utf8');
    expect(tokens).toContain("font-family: 'Calistoga'");
    for (const font of ['fonts/Calistoga-Regular.ttf', 'fonts/HankenGrotesk.ttf']) {
      expect(tokens).toContain(`url('${font}')`);
      expect((await readFile(resolve(output.output, font))).byteLength).toBeGreaterThan(0);
    }
  });

  it('removes the screenshot fixture from production blocker code', async () => {
    const development = await build('development');
    const production = await build('production');

    expect(development.blockerScript).toContain('Complete LVBT social strategy');
    expect(production.blockerScript).not.toContain('Complete LVBT social strategy');
  });

  it('fails production builds when the release identity is absent', async () => {
    await expect(build('production', { itemID: '', publicKey: '' })).rejects.toThrow(
      /needs the Chrome Web Store identity/,
    );
  });

  it('copies the complete Chrome icon package', async () => {
    const output = await build('development');

    expect(output.manifest.homepage_url).toBe('https://thecurfew.app');
    for (const size of [16, 32, 48, 128]) {
      const icon = await readFile(resolve(output.output, `icons/icon-${size}.png`));
      expect(icon.subarray(1, 4).toString()).toBe('PNG');
      expect(icon.readUInt32BE(16)).toBe(size);
      expect(icon.readUInt32BE(20)).toBe(size);
    }
  });
});
