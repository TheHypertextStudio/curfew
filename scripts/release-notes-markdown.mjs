import { readFile } from 'node:fs/promises';
import { pathToFileURL } from 'node:url';

const entities = { '&amp;': '&', '&lt;': '<', '&gt;': '>', '&quot;': '"', '&#39;': "'" };

function inline(fragment, siteOrigin) {
  return fragment
    .replace(/<code>([\s\S]*?)<\/code>/g, '`$1`')
    .replace(/<strong>([\s\S]*?)<\/strong>/g, '**$1**')
    .replace(
      /<a href="(\/[^"#?]*)">([\s\S]*?)<\/a>/g,
      (_, path, label) => `[${label}](${siteOrigin}${path})`,
    )
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Converts a page under `landing/releases/` to the Markdown body of its GitHub
 * Release. Site-relative links resolve against `siteOrigin`, which callers take
 * from the deployment configuration. The pages use a fixed vocabulary, so anything outside it is refused
 * instead of leaking raw markup into a public release. Entities decode last so
 * escaped angle brackets in prose are not mistaken for markup.
 */
export function releaseNotesMarkdown(html, siteOrigin) {
  if (!/^https:\/\/[a-z0-9.-]+$/.test(siteOrigin ?? '')) throw new Error('A site origin is required');
  const markdown = html
    .replace(/<h1>[\s\S]*?<\/h1>/, '')
    .replace(/<h2>([\s\S]*?)<\/h2>/g, (_, heading) => `\n\n## ${inline(heading, siteOrigin)}\n\n`)
    .replace(/\s*<li>([\s\S]*?)<\/li>/g, (_, item) => `\n- ${inline(item, siteOrigin)}`)
    .replace(
      /<p(?: class="lede")?>([\s\S]*?)<\/p>/g,
      (_, paragraph) => `\n\n${inline(paragraph, siteOrigin)}\n\n`,
    )
    .replace(/<\/?ul>/g, '');
  if (/<[a-z/]/i.test(markdown)) throw new Error('Release notes contain unsupported markup');
  const decoded = markdown.replace(/&(?:amp|lt|gt|quot|#39);/g, (entity) => entities[entity]);
  return `${decoded.replace(/\n{3,}/g, '\n\n').trim()}\n`;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.stdout.write(
    releaseNotesMarkdown(await readFile(process.argv[2], 'utf8'), process.argv[3]),
  );
}
