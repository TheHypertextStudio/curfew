import { expect, test } from '@playwright/test';
import { createHash } from 'node:crypto';
import { readdir, readFile } from 'node:fs/promises';

const purchase =
  process.env.CURFEW_PURCHASE_TEST_MODE === 'staging'
    ? { issuer: 'https://license-staging.thecurfew.app', scheme: 'curfew-dev' }
    : { issuer: 'https://license.thecurfew.app', scheme: 'curfew' };
test.beforeEach(async ({ page }) => {
  await page.route('**/license/**', (route) => route.abort());
});

test('retained routes and HTML aliases survive direct visits and refresh', async ({ page }) => {
  for (const name of [
    'privacy',
    'terms',
    'security',
    'retention',
    'refund',
    'success',
    'download',
    'support',
  ]) {
    for (const suffix of ['', '.html']) {
      const response = await page.goto(`/${name}${suffix}`);
      expect([200, 304], `${name}${suffix}`).toContain(response.status());
      await expect(page.locator('main h1')).toBeVisible();
    }
    expect([200, 304]).toContain((await page.reload()).status());
  }
});

test('the landing communicates the curfew and retains the shared design', async ({ page }) => {
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Call it a day.' })).toBeVisible();
  await expect(page.getByRole('link', { name: 'Account', exact: true })).toHaveAttribute(
    'href',
    '/account',
  );
  await expect(
    page.getByText(
      'End-to-end encrypted sync across your Macs and Android phone (beta), plus widgets. Coming soon.',
    ),
  ).toBeVisible();
  expect(await page.locator('h1').evaluate((node) => getComputedStyle(node).fontFamily)).toContain(
    'Calistoga',
  );
  await page.locator('.schedule-image').scrollIntoViewIfNeeded();
  await expect
    .poll(() => page.locator('.schedule-image').evaluate((node) => node.naturalWidth))
    .toBeGreaterThan(0);
  await expect(page.locator('.assistant-example')).toHaveCount(0);
});

test('homepage download links use the installer availability page', async ({ page }) => {
  await page.goto('/');
  const links = page.getByRole('link', { name: 'Get Curfew', exact: true });
  expect(await links.count()).toBeGreaterThanOrEqual(2);
  for (const link of await links.all()) {
    await expect(link).toHaveAttribute('href', '/download');
  }
});

test('release history connects the homepage and download page without scripts', async ({
  browser,
}) => {
  const page = await browser.newPage({
    javaScriptEnabled: false,
    viewport: { width: 390, height: 844 },
  });
  try {
    await page.goto('/');
    await page.getByRole('link', { name: 'Release notes', exact: true }).click();
    await expect(page).toHaveURL(/\/releases$/);
    await expect(page.getByRole('heading', { name: 'Release notes' })).toBeVisible();
    const trail = page.getByRole('navigation', { name: 'Breadcrumb' });
    await expect(trail.getByRole('link', { name: 'Curfew' })).toHaveAttribute('href', '/');
    await expect(trail.locator('[aria-current="page"]')).toHaveText('Release notes');
    await page.getByRole('main').getByRole('link', { name: 'Download Curfew' }).click();
    await page.locator('#release-notes').getByRole('link', { name: 'Release notes' }).click();
    await expect(page).toHaveURL(/\/releases$/);
  } finally {
    await page.close();
  }
});

// Each release adds a notes file, so the newest two come from the folder the site reads.
const notes = new URL('../../../release-notes/', import.meta.url);
async function newestReleases() {
  const versions = (await readdir(notes))
    .filter((name) => /^\d+(?:\.\d+)*\.md$/.test(name))
    .map((name) => name.slice(0, -'.md'.length));
  const parts = (version) => version.split('.').map(Number);
  return versions.sort((left, right) => {
    const [a, b] = [parts(left), parts(right)];
    for (let index = 0; index < Math.max(a.length, b.length); index += 1) {
      const difference = (b[index] ?? 0) - (a[index] ?? 0);
      if (difference !== 0) return difference;
    }
    return 0;
  });
}

// The site turns straight quotes in the notes into curly ones.
const straightQuotes = (text) => text.replace(/[‘’]/g, "'").replace(/[“”]/g, '"');

const escaped = (version) => version.replaceAll('.', '\\.');

test('every version in release-notes has its own page, newest first', async ({ page }) => {
  const [latest, previous] = await newestReleases();
  const firstChange = (await readFile(new URL(`${latest}.md`, notes), 'utf8'))
    .split('\n')
    .find((line) => line.startsWith('- '))
    .slice(2);
  await page.goto('/releases');
  const versions = page.locator('.release-list li');
  await expect(versions.first()).toContainText(`Curfew ${latest}`);
  await expect(versions.first()).toContainText('Latest release');
  await versions
    .first()
    .getByRole('link', { name: `Curfew ${latest}` })
    .click();
  await expect(page).toHaveURL(new RegExp(`/releases/${escaped(latest)}$`));
  await expect(page.getByRole('heading', { level: 1, name: `Curfew ${latest}` })).toBeVisible();
  await expect
    .poll(async () => straightQuotes(await page.getByRole('main').innerText()))
    .toContain(straightQuotes(firstChange));
  const trail = page.getByRole('navigation', { name: 'Breadcrumb' });
  await expect(trail.getByRole('link', { name: 'Release notes' })).toHaveAttribute(
    'href',
    '/releases',
  );
  const navigation = page.getByRole('navigation', {
    name: 'Release navigation',
  });
  await navigation.getByRole('link', { name: `Previous release (${previous})` }).click();
  await expect(page).toHaveURL(new RegExp(`/releases/${escaped(previous)}$`));
});

test('guides are linked and old guide addresses lead to the published guides', async ({
  page,
  request,
}) => {
  await page.goto('/');
  await expect(page.getByRole('link', { name: 'Guides', exact: true }).first()).toHaveAttribute(
    'href',
    'https://curfew.mintlify.site/docs',
  );
  for (const [path, guide] of [
    ['/docs', 'https://curfew.mintlify.site/docs'],
    ['/mcp', 'https://curfew.mintlify.site/docs/mcp-guide'],
  ]) {
    const response = await request.get(path);
    expect(response.status()).toBe(200);
    expect(await response.text()).toContain(`content="0; url=${guide}"`);
  }
});

test('an invalid purchase link fails without contacting the licensing backend', async ({
  page,
}) => {
  let requested = false;
  await page.route('**/license/**', (route) => {
    requested = true;
    return route.abort();
  });
  await page.goto('/success?session_id=invalid');
  await expect(page.locator('#state-error')).toBeVisible();
  expect(requested).toBe(false);
});

test('activation and restoration keep the modern site navigation and typography', async ({
  page,
  browserName,
}, testInfo) => {
  for (const route of ['/success?session_id=invalid', '/restore']) {
    await page.goto(route);
    await expect(page.getByRole('link', { name: 'Skip to content', exact: true })).toHaveAttribute(
      'href',
      '#main',
    );
    await expect(
      page
        .getByRole('navigation', { name: 'Main navigation' })
        .getByRole('link', { name: 'Account', exact: true }),
    ).toHaveAttribute('href', '/account');
    expect(
      await page.locator('main h1').evaluate((node) => getComputedStyle(node).fontFamily),
    ).toContain('Calistoga');
    await expect(page.getByRole('link', { name: 'Hypertext Studio', exact: true })).toBeVisible();
  }
  await page.setViewportSize({ width: 390, height: 844 });
  for (const colorScheme of ['light', 'dark']) {
    await page.emulateMedia({ colorScheme });
    await page.goto('/restore');
    await page.getByRole('textbox', { name: 'Purchase email', exact: true }).focus();
    await page.keyboard.press(browserName === 'webkit' ? 'Alt+Tab' : 'Tab');
    await expect(
      page.getByRole('button', { name: 'Send restore link', exact: true }),
    ).toBeFocused();
    expect(
      await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),
    ).toBe(true);
    if (testInfo.project.name === 'chromium')
      await page.screenshot({
        path: testInfo.outputPath(`modern-restore-${colorScheme}-mobile.png`),
        fullPage: true,
      });
  }
});

test('a paid confirmation offers one activation click and a separate manual-key fallback', async ({
  page,
}) => {
  const token = 'a'.repeat(43);
  await page.route(`${purchase.issuer}/license/activation`, (route) => {
    expect(route.request().postDataJSON()).toEqual({
      session_id: 'cs_test_purchase',
    });
    return route.fulfill({
      json: { license_key: 'signed-purchase-key', activation_token: token },
    });
  });
  await page.goto('/success?session_id=cs_test_purchase');
  await expect(page.getByRole('link', { name: 'Activate in Curfew', exact: true })).toHaveAttribute(
    'href',
    `${purchase.scheme}://activate?token=${token}`,
  );
  await expect(page.locator('#license-key')).not.toBeVisible();
  await page.getByText('Enter a license key', { exact: true }).click();
  await expect(page.locator('#license-key')).toHaveText('signed-purchase-key');
});

test('a pending purchase retries delivery and then offers activation', async ({ page }) => {
  let attempts = 0;
  await page.route(`${purchase.issuer}/license/activation`, (route) => {
    attempts += 1;
    return route.fulfill(
      attempts === 1
        ? { status: 404, json: { error: 'purchase_pending' } }
        : {
            json: {
              license_key: 'signed-purchase-key',
              activation_token: 'b'.repeat(43),
            },
          },
    );
  });
  await page.goto('/success?session_id=cs_test_purchase');
  await expect(page.getByRole('link', { name: 'Activate in Curfew', exact: true })).toBeVisible();
  expect(attempts).toBe(2);
});

test('service failure offers retry without claiming the purchase is processing', async ({
  page,
}) => {
  await page.route(`${purchase.issuer}/license/activation`, (route) =>
    route.fulfill({ status: 503, json: { error: 'unavailable' } }),
  );
  await page.goto('/success?session_id=cs_test_purchase');
  await expect(page.locator('#state-error')).toBeVisible();
  await expect(page.locator('#error-detail')).toContainText('Couldn’t reach the purchase service');
  await expect(
    page.getByRole('link', { name: 'Activate in Curfew', exact: true }),
  ).not.toBeVisible();
});

test('restore requests proof at the purchase inbox and keeps its link out of server requests', async ({
  page,
}) => {
  await page.route(`${purchase.issuer}/license/restore`, (route) => {
    expect(route.request().postDataJSON()).toEqual({
      email: 'buyer@example.com',
    });
    return route.fulfill({ status: 202, json: { status: 'check_email' } });
  });
  await page.goto('/restore');
  await page.getByLabel('Purchase email').fill('buyer@example.com');
  await page.getByRole('button', { name: 'Send restore link', exact: true }).click();
  await expect(page.getByRole('status')).toContainText('Check buyer@example.com');
  const token = 'c'.repeat(43);
  await page.goto(`/restore#token=${token}`);
  await expect(page.getByRole('link', { name: 'Restore in Curfew', exact: true })).toHaveAttribute(
    'href',
    `${purchase.scheme}://activate?token=${token}`,
  );
  await expect(page).not.toHaveURL(/token=/);
});

test('phones keep every header link on one row', async ({ page }) => {
  await page.setViewportSize({ width: 360, height: 800 });
  await page.goto('/');
  await page.evaluate(() => document.fonts.ready);
  const links = page.getByRole('navigation', { name: 'Main navigation' }).getByRole('link');
  await expect(links).toHaveText(['Guides', 'Support', 'Account']);
  const logo = await page.locator('.site-header .wordmark').boundingBox();
  for (const link of await links.all()) {
    await expect(link).toBeVisible();
    const box = await link.boundingBox();
    expect(box.y).toBeLessThan(logo.y + logo.height);
    expect(box.x + box.width).toBeLessThanOrEqual(360);
  }
});

test('keyboard access and reduced motion use the same real links', async ({
  page,
  browserName,
}) => {
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await page.goto('/');
  // WebKit on macOS uses Option+Tab to include links when Full Keyboard Access is off.
  const nextLink = browserName === 'webkit' ? 'Alt+Tab' : 'Tab';
  const account = page.getByRole('link', { name: 'Account', exact: true });
  await account.focus();
  await expect(account).toBeFocused();
  await page.keyboard.press(nextLink);
  await expect(page.locator('.hero').getByRole('link', { name: 'Get Curfew' })).toBeFocused();
});

test('the app Plus link reaches visible availability information', async ({ page }) => {
  await page.goto('/#plus');
  const heading = page.getByRole('heading', {
    name: 'Curfew Plus',
    exact: true,
  });
  await expect(heading).toBeVisible();
  await expect
    .poll(() =>
      heading.evaluate((node) => {
        const bounds = node.getBoundingClientRect();
        return bounds.top >= 0 && bounds.bottom <= innerHeight;
      }),
    )
    .toBe(true);
  await expect(page.locator('#plus')).toContainText('Coming soon.');
});

test('Plus deep links stay visible when fonts arrive after navigation', async ({ page }) => {
  let releaseFonts;
  const fontsMayLoad = new Promise((resolve) => {
    releaseFonts = resolve;
  });
  await page.route('**/design/fonts/*', async (route) => {
    await fontsMayLoad;
    await route.continue();
  });
  try {
    await page.goto('/#plus', { waitUntil: 'domcontentloaded' });
    await expect(page.locator('#plus')).toBeVisible();
  } finally {
    releaseFonts();
  }
  await page.evaluate(() => document.fonts.ready);
  await expect(page.getByRole('heading', { name: 'Curfew Plus', exact: true })).toBeInViewport({
    ratio: 1,
  });
});

test('unknown URLs remain 404', async ({ request }) => {
  for (const path of ['/this-route-does-not-exist', '/missing/nested/page']) {
    const response = await request.get(path);
    expect(response.status()).toBe(404);
    const html = await response.text();
    expect(html).toContain('<title>404: Page not found — Curfew</title>');
    expect(html).toMatch(/<a href="\/" rel="home">\s*Home\s*<\/a>/);
  }
});

test('current policies expose the notice, official contact, and preserved refund promise', async ({
  page,
}) => {
  for (const name of ['privacy', 'terms', 'refund', 'retention']) {
    await page.goto(`/${name}`);
    await expect(page.getByRole('complementary', { name: 'Policy update' })).toBeVisible();
    await expect(page.locator('main .policy-header h1')).toBeVisible();
    const effective = '2026-12-28';
    await expect(
      page.locator(`main .policy-header .policy-meta time[datetime="${effective}"]`),
    ).toHaveCount(name === 'terms' ? 2 : 1);
    await expect(page.locator('main .policy-header .privacy-lede')).not.toContainText('Published');
    await expect(page.locator('main a[href="mailto:legal@hypertext.studio"]')).toHaveCount(1);
    await expect(page.locator('main')).toContainText('1810 East Sahara Avenue STE75246');
    expect(
      await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),
    ).toBe(true);
  }
  await page.goto('/refund');
  await expect(page.locator('main')).toContainText('most recent renewal charge');
  await expect(page.locator('main')).toContainText('14 days');
  await expect(page.locator('main')).toContainText('not remotely revocable');
  await page.locator('main a[href="/legal/history"]').first().click();
  await expect(page.getByRole('heading', { name: 'Policy history', exact: true })).toBeVisible();
});

test('policy history routes render previous documents with their original contacts', async ({
  page,
}) => {
  await page.goto('/legal/history');
  for (const name of ['privacy', 'terms', 'refund', 'retention']) {
    const response = await page.goto(`/legal/history/2026-10-13/${name}`);
    expect(response.status()).toBe(200);
    await expect(page.locator('main h1')).toBeVisible();
    await expect(page.locator('main')).toContainText('Archived policy.');
    await expect(
      page.locator('main a[href="mailto:hello@hypertext.studio"]').first(),
    ).toBeVisible();
    await page.locator(`main a[href="/${name}"]`).click();
    await expect(page.getByRole('complementary', { name: 'Policy update' })).toBeVisible();
  }
});

test('legal notices and history remain usable on narrow screens', async ({ page }) => {
  for (const width of [320, 390]) {
    await page.setViewportSize({ width, height: 844 });
    for (const name of ['privacy', 'terms', 'refund', 'retention', 'legal/history']) {
      await page.goto(`/${name}`);
      await expect(page.locator('main h1')).toBeVisible();
      expect(
        await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),
      ).toBe(true);
    }
    await page.goto('/legal/history/2026-10-13/privacy');
    const tables = page.locator('.privacy-table');
    for (const [index, labels] of [
      [0, ['Data', 'Where', 'Retention']],
      [1, ['Permission', 'Why']],
    ]) {
      const firstRow = tables.nth(index).locator('tbody tr').first();
      for (const label of labels) {
        await expect(firstRow.getByText(label, { exact: true })).toBeVisible();
      }
    }
    expect(
      await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),
    ).toBe(true);
    await page.goto('/retention');
    await page.locator('details summary').click();
    await expect(page.locator('details')).toHaveAttribute('open', '');
    expect(
      await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth),
    ).toBe(true);
  }
});

test('built website includes its design assets without a runtime alias', async ({ request }) => {
  for (const asset of ['tokens.css', 'components.css', 'theme.js', 'fonts/Calistoga-Regular.ttf']) {
    const response = await request.get(`/site-assets/design/${asset}`);
    expect(response.status(), asset).toBe(200);
  }
});

test('product help and general inquiries use separate mail links', async ({ page }) => {
  await page.goto('/support');
  for (const email of [
    'support@thecurfew.app',
    'contact@thecurfew.app',
    'legal@hypertext.studio',
  ]) {
    await expect(page.locator(`main a[href="mailto:${email}"]`)).toBeVisible();
  }
  await page.goto('/security');
  await expect(page.locator('main a[href="mailto:support@thecurfew.app"]')).toBeVisible();
  await page.goto('/success');
  await expect(page.locator('#state-error a[href="mailto:support@thecurfew.app"]')).toBeVisible();
  for (const policy of ['privacy', 'terms', 'refund', 'retention']) {
    await page.goto(`/${policy}`);
    await expect(page.locator('main a[href="mailto:support@thecurfew.app"]').first()).toBeVisible();
    await expect(page.locator('main a[href="mailto:contact@thecurfew.app"]')).toBeVisible();
    await expect(page.locator('main a[href="mailto:legal@hypertext.studio"]')).toBeVisible();
  }
});

for (const width of [1920, 390, 320]) {
  test(`home leads with the product and keeps policies in the footer at ${width}px`, async ({
    page,
    browserName,
  }) => {
    await page.setViewportSize({ width, height: 1080 });
    await page.goto('/');
    const version = createHash('sha256')
      .update(await readFile(new URL('../../public/curfew.css', import.meta.url)))
      .digest('hex')
      .slice(0, 12);
    await expect(page.locator('link[href^="/curfew.css"]')).toHaveAttribute(
      'href',
      `/curfew.css?v=${version}`,
    );
    const header = await page.locator('.site-header').boundingBox();
    const hero = await page.locator('.hero').boundingBox();
    await expect(page.getByRole('complementary', { name: 'Policy update' })).toHaveCount(0);
    expect(hero.y, `hero clears header at ${width}px`).toBeGreaterThanOrEqual(
      header.y + header.height,
    );
    const link = page.locator('footer').getByRole('link', { name: 'Terms', exact: true });
    await link.scrollIntoViewIfNeeded();
    await page.locator('footer').getByRole('link', { name: 'Privacy', exact: true }).focus();
    await page.keyboard.press(browserName === 'webkit' ? 'Alt+Tab' : 'Tab');
    await expect(link).toBeFocused();
    await page.keyboard.press('Enter');
    await expect(page.locator('main .policy-header h1')).toBeVisible();
    await page.locator('main a[href="/legal/history"]').first().click();
    await expect(page.getByRole('heading', { name: 'Policy history', exact: true })).toBeVisible();
  });
}
