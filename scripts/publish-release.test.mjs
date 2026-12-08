import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import test from 'node:test';
import { releaseNotesMarkdown as convert } from './release-notes-markdown.mjs';

const origin = 'https://site.example';
const releaseNotesMarkdown = (html) => convert(html, origin);

const workflow = await readFile('.github/workflows/publish-release.yml', 'utf8');

test('a signed candidate run publishes its release without a manual dispatch', () => {
  assert.match(workflow, /^on:\s*\n\s+workflow_run:\s*\n\s+workflows: \['Signed release candidate'\]\s*\n\s+types: \[completed\]/m);
  assert.doesNotMatch(workflow, /workflow_dispatch/);
  assert.match(workflow, /github\.event\.workflow_run\.conclusion == 'success'/);
  assert.match(workflow, /github\.event\.workflow_run\.event == 'push'/);
  assert.match(workflow, /startsWith\(github\.event\.workflow_run\.head_branch, 'v0\.0\.'\)/);
});

test('publication verifies the retained bytes against the sealed candidate before upload', () => {
  assert.match(workflow, /name: curfew-signed-candidate/);
  assert.match(workflow, /run-id: \$\{\{ github\.event\.workflow_run\.id \}\}/);
  for (const field of ['dmgSHA256', 'appcastSHA256', 'sourceCommit', 'version'])
    assert.ok(workflow.includes(field), `candidate field ${field} must be checked`);
  assert.match(workflow, /--verify-tag/);
  assert.match(workflow, /Curfew-\$TAG\.dmg/);
  assert.match(workflow, /appcast\.xml/);
  assert.match(workflow, /candidate\.json/);
});

test('publication is idempotent and holds no secrets beyond the repository token', () => {
  assert.match(workflow, /gh release view "\$TAG"/);
  assert.doesNotMatch(workflow, /secrets\.(?!GITHUB_TOKEN)/);
  assert.match(workflow, /permissions:\s*\n\s+contents: write\s*\n\s+actions: read/);
});

test('the tag name reaches shell steps only through the environment', () => {
  assert.doesNotMatch(workflow, /run:[^\n]*\$\{\{ github\.event\.workflow_run\.head_branch/);
});

test('release notes become Markdown without the page heading or any markup', () => {
  const html = [
    '<h1>Curfew 0.0.23</h1>',
    '<p class="lede">',
    '  This update fixes the lock &amp; Sunrise.',
    '</p>',
    '<h2>Lockouts</h2>',
    '<ul>',
    '  <li>Fixed full-screen apps staying usable.</li>',
    '  <li>Fixed lock times after a time zone change.</li>',
    '</ul>',
  ].join('\n');
  assert.equal(
    releaseNotesMarkdown(html),
    [
      'This update fixes the lock & Sunrise.',
      '',
      '## Lockouts',
      '',
      '- Fixed full-screen apps staying usable.',
      '- Fixed lock times after a time zone change.',
      '',
    ].join('\n'),
  );
});

test('inline code, emphasis, and site links keep their meaning', () => {
  assert.equal(
    releaseNotesMarkdown(
      '<h1>x</h1><p>Run <code>curfew-ctl status</code>, then <strong>read</strong> <a href="/docs/cli">the guide</a> for &lt;path&gt;.</p>',
    ),
    'Run `curfew-ctl status`, then **read** [the guide](https://site.example/docs/cli) for <path>.\n',
  );
});

test('links need a site origin from the caller', () => {
  assert.throws(() => convert('<h1>x</h1><p>y</p>'), /site origin/);
});

test('the release origin comes from the deployment configuration', () => {
  assert.match(workflow, /node scripts\/deployment-config\.mjs generate/);
  assert.match(workflow, /manifest\.environments\.production\.siteOrigin/);
  assert.match(workflow, /release-notes-markdown\.mjs "landing\/releases\/\$\{TAG#v\}\.html" "\$SITE_ORIGIN"/);
});

test('release notes with markup outside the known structure are refused', () => {
  assert.throws(() => releaseNotesMarkdown('<h1>Curfew 0.0.1</h1><div>x</div>'), /markup/);
});

test('every shipped page of release notes converts', async () => {
  const { readdir } = await import('node:fs/promises');
  for (const name of await readdir('landing/releases')) {
    if (!name.endsWith('.html')) continue;
    const markdown = releaseNotesMarkdown(await readFile(`landing/releases/${name}`, 'utf8'));
    assert.ok(markdown.trim().length > 0, `${name} produced no notes`);
  }
});
