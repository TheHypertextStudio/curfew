/** The Worker answers this path with the installer for the version in the published update feed. */
export const MAC_DOWNLOAD_PATH = '/download-mac';

const RELEASES = 'https://github.com/TheHypertextStudio/curfew/releases';

/** The pipeline names each public installer after its version, so the version is all a link needs. */
export function macDownloadUrl(version) {
  return `${RELEASES}/download/v${version}/Curfew-v${version}.dmg`;
}

/** Read the newest version from a Sparkle feed, or null when it names none. */
export function publishedVersion(appcast) {
  const versions = [...appcast.matchAll(/<item\b[\s\S]*?<\/item>/g)].flatMap(([item]) => {
    const version = /<sparkle:shortVersionString>\s*(\d+(?:\.\d+)+)\s*</.exec(item)?.[1];
    const build = /<sparkle:version>\s*(\d+)\s*</.exec(item)?.[1];
    return version && build ? [{ version, build: Number(build) }] : [];
  });
  versions.sort((left, right) => right.build - left.build);
  return versions[0]?.version ?? null;
}

/**
 * Send people to the newest installer. Promotion publishes the installer first and then deploys the
 * site with that release's feed, so the feed never names a file that does not exist. A site without
 * a feed, such as staging, sends them to the newest release on GitHub instead.
 */
export async function macDownloadResponse(request, env) {
  if (!['GET', 'HEAD'].includes(request.method)) {
    return new Response('Method not allowed', {
      status: 405,
      headers: { allow: 'GET, HEAD', 'cache-control': 'no-store' },
    });
  }
  const feed = await env.ASSETS.fetch(new Request(new URL('/appcast.xml', request.url)));
  const version = feed.ok ? publishedVersion(await feed.text()) : null;
  return new Response(null, {
    status: 302,
    headers: {
      location: version ? macDownloadUrl(version) : `${RELEASES}/latest`,
      'cache-control': 'no-store',
    },
  });
}
