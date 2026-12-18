import './repository-root.mjs';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { promisify } from 'node:util';

const run = promisify(execFile);

// Regenerating the icons needs actool and AppKit, so this check lives with the
// Mac tooling tests and the extension's own checks can run on Linux.
test('extension icons stay generated from the Curfew app icon', { timeout: 300_000 }, async () => {
  const output = await mkdtemp(join(tmpdir(), 'curfew-extension-icons-'));
  try {
    await run('/usr/bin/swift', ['scripts/generate-extension-icons.swift', output]);
    const result = await run('/usr/bin/swift', [
      'scripts/compare-extension-icons.swift',
      output,
      'web/extension/icons',
    ]).catch((error) => error);
    assert.equal(result.code ?? 0, 0, `${result.stdout ?? ''}${result.stderr ?? ''}`);
  } finally {
    await rm(output, { recursive: true, force: true });
  }
});
