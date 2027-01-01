/**
 * The name a site gives itself, such as "YouTube" for youtube.com, so the
 * blocked page can name the site the way people know it.
 *
 * Chrome blocks the page before it loads, so the blocked tab never has a
 * title. The extension reads the site's home page once instead and keeps the
 * name for a month.
 */

/** The longest name the headline shows; anything longer is a slogan, not a name. */
const maximumNameLength = 40;
/** How long a looked-up name stays good before the home page is read again. */
const cacheLifetimeMilliseconds = 30 * 24 * 60 * 60 * 1000;
/** How long the blocked page waits for a home page before it shows the domain. */
const lookupTimeoutMilliseconds = 2500;
/** A name is in the head, so only the start of the home page is read. */
const maximumHTMLCharacters = 200_000;
const cacheKeyPrefix = 'siteName:';

const namedEntities: Record<string, string> = {
  amp: '&',
  apos: "'",
  gt: '>',
  lt: '<',
  nbsp: ' ',
  quot: '"',
};

/** The site's own name from its home page, or `null` when it gives none. */
export function siteNameFromHTML(html: string, hostname: string): string | null {
  const head = html.slice(0, maximumHTMLCharacters);
  const declared = metaContent(head, ['og:site_name', 'application-name']);
  const titleMatch = /<title\b[^>]*>([\s\S]*?)<\/title>/i.exec(head);
  const name =
    declared ?? (titleMatch === null ? null : nameFromTitle(clean(titleMatch[1]!), hostname));
  if (name === null || name.length > maximumNameLength) {
    return null;
  }
  return name;
}

export interface SiteNameStorage {
  get(keys: string | string[] | null): Promise<Record<string, unknown>>;
  set(items: Record<string, unknown>): Promise<void>;
}

export interface SiteNameDependencies {
  storage: SiteNameStorage;
  fetchHomePage(origin: string, signal: AbortSignal): Promise<string>;
  now(): Date;
}

/**
 * Looks up and remembers each site's name. A site that names nothing is
 * remembered too, so the blocked page does not read it again on every visit.
 */
export function createSiteNameLookup(dependencies: SiteNameDependencies) {
  return async function siteName(origin: string): Promise<string | null> {
    const key = `${cacheKeyPrefix}${origin}`;
    const now = dependencies.now();
    const stored = (await dependencies.storage.get(key))[key];
    if (
      isCachedSiteName(stored) &&
      now.getTime() - Date.parse(stored.checkedAt) < cacheLifetimeMilliseconds
    ) {
      return stored.name;
    }
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), lookupTimeoutMilliseconds);
    let name: string | null;
    try {
      const html = await dependencies.fetchHomePage(origin, controller.signal);
      name = siteNameFromHTML(html, new URL(origin).hostname);
    } catch {
      // An unreachable site keeps its domain on the page and is tried again next time.
      return null;
    } finally {
      clearTimeout(timeout);
    }
    await dependencies.storage.set({ [key]: { name, checkedAt: now.toISOString() } });
    return name;
  };
}

function decodeEntities(text: string): string {
  return text.replace(/&(#x[0-9a-f]+|#\d+|[a-z]+);/gi, (entity, body: string) => {
    if (body[0] === '#') {
      const code =
        body[1] === 'x' || body[1] === 'X' ? parseInt(body.slice(2), 16) : parseInt(body.slice(1));
      return Number.isFinite(code) && code > 0 && code <= 0x10ffff
        ? String.fromCodePoint(code)
        : entity;
    }
    return namedEntities[body.toLowerCase()] ?? entity;
  });
}

function clean(text: string): string {
  return decodeEntities(text).replace(/\s+/g, ' ').trim();
}

function attribute(tag: string, name: string): string | null {
  const match = new RegExp(`\\s${name}\\s*=\\s*(?:"([^"]*)"|'([^']*)'|([^\\s>]+))`, 'i').exec(tag);
  return match === null ? null : (match[1] ?? match[2] ?? match[3] ?? null);
}

function metaContent(html: string, keys: readonly string[]): string | null {
  for (const tag of html.match(/<meta\b[^>]*>/gi) ?? []) {
    const key = (attribute(tag, 'property') ?? attribute(tag, 'name'))?.toLowerCase();
    if (key !== undefined && keys.includes(key)) {
      const content = attribute(tag, 'content');
      if (content !== null && clean(content) !== '') {
        return clean(content);
      }
    }
  }
  return null;
}

function comparable(text: string): string {
  return text.toLowerCase().replace(/[^a-z0-9]/g, '');
}

/** "youtube" for www.youtube.com and m.youtube.com, "bbc" for bbc.co.uk. */
function siteLabel(hostname: string): string {
  const labels = hostname.toLowerCase().split('.').filter(Boolean);
  const secondLevel = new Set(['co', 'com', 'net', 'org', 'gov', 'ac', 'edu']);
  if (labels.length >= 3 && secondLevel.has(labels.at(-2)!) && labels.at(-1)!.length === 2) {
    return labels.at(-3)!;
  }
  return labels.at(-2) ?? labels[0] ?? '';
}

/**
 * Picks the site's name out of a page title: "Reddit - Dive into anything"
 * gives "Reddit". A title with no part that matches the domain is used only
 * when it has no parts, so "Home | Example" never names example.org "Home".
 */
function nameFromTitle(title: string, hostname: string): string | null {
  const parts = title
    .split(/\s+[|\-–—·•:»]\s+/)
    .map((part) => part.trim())
    .filter(Boolean);
  const label = comparable(siteLabel(hostname));
  const matching = parts.find((part) => {
    const candidate = comparable(part);
    return (
      label !== '' && candidate !== '' && (candidate.includes(label) || label.includes(candidate))
    );
  });
  if (matching !== undefined) {
    return matching;
  }
  return parts.length === 1 ? parts[0]! : null;
}

interface CachedSiteName {
  name: string | null;
  checkedAt: string;
}

function isCachedSiteName(value: unknown): value is CachedSiteName {
  if (typeof value !== 'object' || value === null) {
    return false;
  }
  const entry = value as Record<string, unknown>;
  return (
    (entry.name === null || typeof entry.name === 'string') && typeof entry.checkedAt === 'string'
  );
}
