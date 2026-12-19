import { describe, expect, it } from 'vitest';
import { createSiteNameLookup, siteNameFromHTML } from '../src/site-name';

describe('the name a blocked site gives itself', () => {
  it('prefers the name the site declares', () => {
    const html = `<html><head><title>Home - YouTube</title>
      <meta property="og:site_name" content="YouTube"></head></html>`;
    expect(siteNameFromHTML(html, 'www.youtube.com')).toBe('YouTube');
  });

  it('reads an application name in either attribute order', () => {
    const html = `<meta content='Hacker News' name="application-name">`;
    expect(siteNameFromHTML(html, 'news.ycombinator.com')).toBe('Hacker News');
  });

  it('takes the part of the title that matches the domain', () => {
    expect(siteNameFromHTML('<title>Reddit - Dive into anything</title>', 'www.reddit.com')).toBe(
      'Reddit',
    );
    expect(siteNameFromHTML('<title>Home | BBC News</title>', 'www.bbc.co.uk')).toBe('BBC News');
    expect(siteNameFromHTML('<title>X. It&#x2019;s what&apos;s happening</title>', 'x.com')).toBe(
      "X. It’s what's happening",
    );
  });

  it('never names a site after a page that is not its name', () => {
    expect(siteNameFromHTML('<title>Home | Welcome</title>', 'example.org')).toBeNull();
    expect(siteNameFromHTML('<p>no head</p>', 'example.org')).toBeNull();
    expect(
      siteNameFromHTML(
        '<meta property="og:site_name" content="The very long slogan of a website that never ends">',
        'example.org',
      ),
    ).toBeNull();
  });
});

describe('looking up site names', () => {
  function lookup(fetchHomePage: (origin: string) => Promise<string>, start = '2026-12-19T02:00Z') {
    const data: Record<string, unknown> = {};
    let now = new Date(start);
    const fetched: string[] = [];
    const siteName = createSiteNameLookup({
      storage: {
        async get(key) {
          const name = key as string;
          return name in data ? { [name]: data[name] } : {};
        },
        async set(items) {
          Object.assign(data, items);
        },
      },
      fetchHomePage: async (origin) => {
        fetched.push(origin);
        return fetchHomePage(origin);
      },
      now: () => now,
    });
    return {
      siteName,
      fetched,
      later(days: number) {
        now = new Date(now.getTime() + days * 86_400_000);
      },
    };
  }

  it('reads a home page once and remembers its name for a month', async () => {
    const sites = lookup(async () => '<title>YouTube</title>');

    await expect(sites.siteName('https://www.youtube.com')).resolves.toBe('YouTube');
    await expect(sites.siteName('https://www.youtube.com')).resolves.toBe('YouTube');
    sites.later(31);
    await expect(sites.siteName('https://www.youtube.com')).resolves.toBe('YouTube');

    expect(sites.fetched).toEqual(['https://www.youtube.com', 'https://www.youtube.com']);
  });

  it('remembers a site that names nothing', async () => {
    const sites = lookup(async () => '<title>Home | Welcome</title>');

    await expect(sites.siteName('https://example.org')).resolves.toBeNull();
    await expect(sites.siteName('https://example.org')).resolves.toBeNull();

    expect(sites.fetched).toHaveLength(1);
  });

  it('tries an unreachable site again next time', async () => {
    let reachable = false;
    const sites = lookup(async () => {
      if (!reachable) throw new TypeError('Failed to fetch');
      return '<meta property="og:site_name" content="Reddit">';
    });

    await expect(sites.siteName('https://www.reddit.com')).resolves.toBeNull();
    reachable = true;
    await expect(sites.siteName('https://www.reddit.com')).resolves.toBe('Reddit');
  });
});
