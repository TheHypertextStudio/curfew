import './repository-root.mjs';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { readFile } from 'node:fs/promises';
import test from 'node:test';

const read = (path) => readFile(path, 'utf8');
const deployment = (await import('../deployment/generated/environments.mjs')).default;
const config = JSON.parse(await read('web/docs/docs.json'));
const pages = config.navigation.groups.flatMap((group) => group.pages);

test('documentation uses the homepage typefaces with local licensed font assets', async () => {
  const styles = await read('landing/public/site-assets/design/tokens.css');
  assert.equal(existsSync('web/docs/docs.site.json'), false, 'docs.site.json must stay deleted');
  assert.equal(config.$schema, 'https://mintlify.com/docs.json');
  const family = (role) => styles.match(new RegExp(`--${role}:\\s*['"]([^'"]+)['"]`))?.[1];
  assert.equal(
    config.fonts?.body?.family,
    family('body'),
    'Docs must select the homepage body font instead of the provider default',
  );
  assert.equal(config.fonts?.heading?.family, family('display'));
  assert.equal(
    Object.hasOwn(config.fonts, 'family'),
    false,
    'A global family makes the provider discard the heading/body overrides',
  );
  for (const face of [config.fonts.body, config.fonts.heading]) {
    assert.equal(face.format, 'woff2');
    const url = new URL(face.source);
    assert.equal(
      url.origin,
      'https://curfew.mintlify.site',
      'Font URLs must use the retained documentation host',
    );
    assert.match(
      url.pathname,
      /^\/docs\/fonts\/[A-Za-z]+\.woff2$/,
      'Local font URLs must retain the documentation mount',
    );
    const bytes = await readFile(`web${url.pathname}`);
    assert.equal(bytes.subarray(0, 4).toString(), 'wOF2');
    assert.ok(bytes.length > 1000);
  }
  for (const name of ['Calistoga', 'HankenGrotesk']) {
    assert.equal(
      await read(`web/docs/fonts/${name}-OFL.txt`),
      await read(`landing/public/site-assets/design/fonts/${name}-OFL.txt`),
    );
  }
});

test('documentation colors follow the homepage light and dark tokens', async () => {
  const styles = await read('landing/public/site-assets/design/tokens.css');
  const [light, dark] = styles.split(/:root\[data-theme=['"]dark['"]\]/);
  const token = (scope, role) => scope.match(new RegExp(`--${role}:\\s*([^;]+);`))?.[1];
  assert.equal(config.colors.primary, token(light, 'primary'));
  assert.equal(config.colors.dark, token(light, 'docs-control'));
  assert.equal(config.colors.light, token(dark, 'primary'));
  assert.equal(config.background?.color?.light, token(light, 'surface'));
  assert.equal(config.background?.color?.dark, token(dark, 'surface'));
});

test('documentation buttons remain visible in both themes with readable labels', () => {
  const luminance = (hex) => {
    const channels = hex
      .slice(1)
      .match(/../g)
      .map((value) => Number.parseInt(value, 16) / 255)
      .map((value) => (value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055) ** 2.4));
    return channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
  };
  const contrast = (first, second) => {
    const values = [luminance(first), luminance(second)].sort((a, b) => b - a);
    return (values[0] + 0.05) / (values[1] + 0.05);
  };
  for (const [theme, background] of Object.entries(config.background.color)) {
    assert.ok(
      contrast(config.colors.dark, background) >= 3,
      `Buttons need 3:1 contrast against the ${theme} background`,
    );
  }
  assert.ok(contrast(config.colors.dark, '#ffffff') >= 4.5, 'Button labels need 4.5:1 contrast');
});

test('public help covers setup, everyday use, Plus, integrations, and recovery', () => {
  for (const page of [
    'index',
    'install',
    'android',
    'schedules',
    'work-blocks',
    'lockout',
    'sunrise',
    'rest-screen',
    'protected-work',
    'exceptions',
    'reflections',
    'licensing',
    'sync',
    'widgets',
    'calendar',
    'mcp-guide',
    'mcp-tools',
    'cli',
    'troubleshooting',
    'privacy',
    'uninstall',
  ]) {
    assert.ok(pages.includes(page), `Missing user journey: ${page}`);
  }
  assert.equal(new Set(pages).size, pages.length, 'Navigation must not repeat pages');
});

test('every public page has reader metadata and working local page links', async () => {
  for (const page of pages) {
    const content = await read(`web/docs/${page}.mdx`);
    const metadata = content.match(/^---\n([\s\S]*?)\n---/);
    assert.ok(metadata, `${page} needs page metadata`);
    assert.match(metadata[1], /^title: .+$/m);
    assert.match(metadata[1], /^description: .+$/m);
    if (page === 'mcp-guide') {
      assert.equal(
        metadata[1].match(/^canonical: (.+)$/m)?.[1],
        new URL('/docs/mcp', deployment.production.siteOrigin).href,
      );
    }
    for (const match of content.matchAll(/(?:\]\(|href=")\/([^"\s)#]+)(?:#[^"\s)]+)?[)"]/g)) {
      const target = match[1];
      if (target.includes('.')) continue;
      assert.ok(pages.includes(target), `${page} links to missing page ${target}`);
    }
    assert.doesNotMatch(content, /curfew-license\.hypertext\.studio\/(?:reference|openapi\.json)/);
  }
});

test("activation help matches the app's About tab instead of the removed License tab", async () => {
  for (const path of ['web/docs/licensing.mdx', 'landing/src/components/PurchasePanel.astro']) {
    const content = await read(path);
    assert.match(content, /Settings → About/);
    assert.doesNotMatch(content, /Settings → License/);
  }
});

test('purchase help never claims a missing key is in the receipt or proves payment succeeded', async () => {
  const content = await read('landing/src/components/PurchasePanel.astro');
  assert.doesNotMatch(
    content,
    /key is also in your receipt email|check your receipt email|Your payment went through/,
  );
  assert.match(content, /Stripe emails your payment receipt/);
});

test('assistant help discloses provider processing instead of promising local-only reads', async () => {
  const content = await read('web/docs/mcp-guide.mdx');
  assert.match(content, /provider/);
  assert.doesNotMatch(content, /Reflections are \*\*read-only\*\* and never leave your Mac/);
});

test('upcoming Plus guides identify their launch status', async () => {
  for (const page of ['licensing', 'sync', 'widgets', 'calendar']) {
    assert.match(await read(`web/docs/${page}.mdx`), /not on sale yet|not available yet/);
  }
});

test('disconnect help names the switch that stops assistant access', async () => {
  for (const page of ['mcp-guide', 'privacy']) {
    const content = await read(`web/docs/${page}.mdx`);
    assert.match(content, /turn off\s+\*\*Allow assistants on this Mac\*\*/i);
    assert.doesNotMatch(content, /can still read|remain readable/i);
  }
});

test('journal and uninstall help protect older entries before deletion', async () => {
  assert.match(await read('web/docs/reflections.mdx'), /currently selected week, month, or year/);
  const cli = await read('web/docs/cli.mdx');
  assert.match(cli, /reflections --days 365 --json > /);
  assert.match(cli, /all entries you want to keep/);
  assert.match(await read('web/docs/uninstall.mdx'), /older entries/);
});

test('CLI help explains that legacy override requests are rejected', async () => {
  const content = await read('web/docs/cli.mdx');
  assert.match(content, /legacy.*`override` command returns an error/i);
  assert.match(content, /Need to get back in\?/);
});

test('assistant help says when the countdown is unavailable', async () => {
  const content = await read('web/docs/mcp-guide.mdx');
  assert.match(content, /When Curfew is closed[\s\S]*unknown/);
  assert.doesNotMatch(content, /countdown.*saved schedule/);
});

test('public help avoids self-narration and unnecessary contrast', async () => {
  const narration =
    /\b(?:this guide covers|this guide connects|the Plus guides cover|these policies govern|this page is where it lives|the key only lives here|rather than|as proof|does not confirm|does not promise|not a substitute|do not assume)\b/i;
  for (const path of [
    ...pages.map((page) => `web/docs/${page}.mdx`),
    'landing/src/components/PurchasePanel.astro',
  ]) {
    const content = await read(path);
    assert.equal(
      narration.test(content),
      false,
      `${path} contains editorial narration or unnecessary contrast`,
    );
  }
});

test('published help follows current Settings labels', async () => {
  for (const page of pages) {
    assert.doesNotMatch(
      await read(`web/docs/${page}.mdx`),
      /Settings\s+→\s+(?:Connections|Limits|Warnings(?!\s+and\s+limits)|Enforcement)|Show\s+Getting\s+Started|Enable\s+MCP\s+Control\s+Plane|Paste license key…/,
    );
  }
  for (const [page, category] of [
    ['mcp-guide', 'Integrations'],
    ['calendar', 'Work blocks'],
    ['accounts', 'Account'],
    ['sync', 'Account'],
    ['exceptions', 'Warnings and limits'],
  ]) {
    assert.ok(
      (await read(`web/docs/${page}.mdx`)).includes(`Settings → ${category}`),
      `${page} must name its Settings category`,
    );
  }
  const lockout = await read('web/docs/lockout.mdx');
  assert.match(lockout, /Settings → Warnings and limits → Warning times/);
  assert.match(lockout, /Settings → Shutdown/);
  assert.match(lockout, /Shut down this Mac after curfew/);
  assert.match(await read('web/docs/mcp-guide.mdx'), /Allow assistants on this Mac/);
});

test('work block help names the Settings page, the way through and the only early exit', async () => {
  const content = await read('web/docs/work-blocks.mdx');
  assert.match(content, /Settings → Work blocks/);
  assert.match(content, /Allow until block ends/);
  assert.match(content, /Take a 15-minute break/);
  assert.match(content, /sudo curfew-ctl break-glass --reason /);
  assert.match(content, /Chrome Web Store/);
  assert.doesNotMatch(content, /Add to this block|Load unpacked|Developer mode/);
});

test('installation help retains macOS requirements and the canonical download destination', async () => {
  const content = await read('web/docs/install.mdx');
  const deployment = JSON.parse(await read('deployment/environments.json'));
  assert.match(content, /\*\*macOS 26 or later\*\*/);
  assert.ok(
    content.includes(`[download page](${deployment.environments.production.siteOrigin}/download)`),
  );
});

test('setup help explains the explicit schedule choice and the choice to leave automatic locks off', async () => {
  const content = await read('web/docs/install.mdx');
  assert.match(content, /Use this schedule/);
  assert.match(content, /No schedule yet/);
  assert.match(content, /drag it into the list/);
  assert.match(content, /Settings → Protection/);
  assert.doesNotMatch(content, /Curfew starts enforcing your schedule\./);
});

test('purchase help explains app activation, inbox restoration, and manual fallback', async () => {
  const content = await read('web/docs/licensing.mdx');
  assert.match(content, /Activate in Curfew/);
  assert.match(content, /Restore purchase…/);
  assert.match(content, /Restore in Curfew/);
  assert.match(content, /Enter a license key/);
  assert.match(content, /Activation links and purchase restoration require an internet connection/);
  assert.match(content, /mailto:support@thecurfew\.app/);
  assert.doesNotMatch(
    content,
    /iCloud sync.*keeps your schedule in sync|Calendar.*shows today's events/,
  );
});

test('docs use current support email instead of retired hello@hypertext.studio', async () => {
  for (const page of pages) {
    assert.doesNotMatch(
      await read(`web/docs/${page}.mdx`),
      /hello@hypertext\.studio/,
      `${page} still references hello@hypertext.studio`,
    );
  }
});

test('release help requires the official app and retains restoration data sharing', async () => {
  const licensing = await read('web/docs/licensing.mdx');
  assert.match(licensing, /Activation and restore links require the\s+\[latest Curfew release\]/);
  assert.doesNotMatch(licensing, /next Curfew release adds activation and restore links/);
  for (const page of ['install', 'lockout', 'privacy', 'troubleshooting']) {
    assert.match(await read(`web/docs/${page}.mdx`), /General.*earlier versions/);
  }
  assert.match(await read('web/docs/privacy.mdx'), /purchase email.*license service/s);
  assert.match(licensing, /No restore email arrives/);
  assert.match(licensing, /The app does not open/);
});

test('release help uses public download and restore entry points without private checkout links', async () => {
  const licensing = await read('web/docs/licensing.mdx');
  assert.ok(licensing.includes(`](${deployment.production.siteOrigin}/download)`));
  assert.ok(licensing.includes(`](${deployment.production.siteOrigin}/restore)`));
  assert.match(licensing, /your\s+(?:purchase\s+)?confirmation page/);
  for (const page of pages) {
    const content = await read(`web/docs/${page}.mdx`);
    assert.doesNotMatch(
      content,
      /releases\/download\/untagged-|curfew-site-preview-|cs_(?:test|live)_|[?&]session_id=|#token=/,
    );
    assert.doesNotMatch(content, /\]\(https:\/\/thecurfew\.app\/success(?:[)#])/);
  }
});

test('CLI guidance no longer labels the released command line beta', async () => {
  for (const path of [
    'README.md',
    'web/docs/cli.mdx',
    'Documentation/cli.md',
    'Documentation/cli-installation.md',
  ]) {
    assert.doesNotMatch(
      await read(path),
      /CLI[^\n]*\b[Bb]eta\b|\b[Bb]eta\b[^\n]*CLI|curfew-ctl[^\n]*\b[Bb]eta\b|command line \(beta\)/,
      `${path} must not label the CLI beta`,
    );
  }
});

test('old guide pages only send visitors to a published guide', async () => {
  const published = JSON.parse(await read('web/docs/docs.json')).navigation.groups.flatMap(
    (group) => group.pages,
  );
  for (const [page, slug] of [
    ['docs', ''],
    ['mcp', 'mcp-guide'],
  ]) {
    const source = await read(`landing/src/pages/${page}.astro`);
    const guide = source.match(/https:\/\/curfew\.mintlify\.site\/docs\/?([^']*)'/);
    assert.equal(guide?.[1], slug);
    if (slug) assert.ok(published.includes(slug), `missing guide: ${slug}`);
    assert.doesNotMatch(source, /<h2|curfew-ctl|mcpServers/);
  }
});

test('CLI install and upgrade use the public Homebrew tap and retain schedule editing', async () => {
  for (const path of ['README.md', 'web/docs/cli.mdx']) {
    const content = await read(path);
    assert.match(content, /^brew install --cask thehypertextstudio\/tap\/curfew$/m);
    assert.doesNotMatch(
      content,
      /brew tap thehypertextstudio\/curfew|\/Applications\/Curfew\.app\/Contents\/Resources\/curfew-ctl/,
    );
  }
  const guide = await read('web/docs/cli.mdx');
  assert.match(guide, /^brew upgrade --cask thehypertextstudio\/tap\/curfew$/m);
  assert.match(
    guide,
    /^curfew-ctl schedule set all --lock 22:00 --unlock 05:00( --day-off false)? --dry-run$/m,
  );
});

test('setup help explains macOS permission prompts and verifies protection', async () => {
  const install = await read('web/docs/install.mdx');
  const troubleshooting = await read('web/docs/troubleshooting.mdx');
  const privacy = await read('web/docs/privacy.mdx');
  for (const content of [install, troubleshooting, privacy]) {
    const prose = content.replace(/\s+/g, ' ');
    assert.match(prose, /Device Control and Data Access/);
    assert.match(prose, /Touch ID or an administrator password/);
    assert.match(prose, /Curfew helper/);
  }
});

test('account help distinguishes the encryption recovery key from sign-in codes', async () => {
  const content = (await read('web/docs/accounts.mdx')).replace(/\s+/g, ' ');
  assert.match(content, /Recovery Key/);
  assert.match(content, /recovery codes cannot restore encrypted/i);
});
