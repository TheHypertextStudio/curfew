import assert from 'node:assert/strict';
import test from 'node:test';
import worker from '../../worker.mjs';
import deployment from '../../../deployment/generated/environments.mjs';

const releases = 'https://github.com/TheHypertextStudio/curfew/releases';

function item(version, build) {
  return `<item><title>${version}</title><sparkle:version>${build}</sparkle:version>
    <sparkle:shortVersionString>${version}</sparkle:shortVersionString></item>`;
}

function download(feed, { status = 200, method = 'GET' } = {}) {
  const requested = [];
  const response = worker.fetch(
    new Request(`${deployment.production.siteOrigin}/download-mac`, { method }),
    {
      DOCS_MODE: 'html-guide',
      ASSETS: {
        fetch: async (request) => {
          requested.push(new URL(request.url).pathname);
          return new Response(feed, { status });
        },
      },
    },
  );
  return response.then((result) => ({ result, requested }));
}

test('the Mac download is the version in the published update feed', async () => {
  for (const method of ['GET', 'HEAD']) {
    const { result, requested } = await download(`<rss>${item('0.4.0', 258009)}</rss>`, { method });
    assert.deepEqual(requested, ['/appcast.xml']);
    assert.equal(result.status, 302);
    assert.equal(result.headers.get('location'), `${releases}/download/v0.4.0/Curfew-v0.4.0.dmg`);
    assert.equal(result.headers.get('cache-control'), 'no-store');
  }
});

test('the newest build wins when the feed lists several releases', async () => {
  const feed = `<rss>${item('0.9.0', 900)}${item('0.10.0', 1000)}${item('0.8.0', 800)}</rss>`;
  const { result } = await download(feed);
  assert.equal(result.headers.get('location'), `${releases}/download/v0.10.0/Curfew-v0.10.0.dmg`);
});

test('without a readable feed the download opens the newest GitHub release', async () => {
  for (const [feed, options] of [
    ['Page not found', { status: 404 }],
    ['<rss></rss>', {}],
    [`<rss>${item('../../evil', 1)}</rss>`, {}],
  ]) {
    const { result } = await download(feed, options);
    assert.equal(result.status, 302);
    assert.equal(result.headers.get('location'), `${releases}/latest`);
  }
});

test('the Mac download accepts only reads', async () => {
  const { result, requested } = await download('', { method: 'POST' });
  assert.equal(result.status, 405);
  assert.deepEqual(requested, []);
});
