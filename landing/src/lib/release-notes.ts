import type { MarkdownInstance } from 'astro';

// The release pipeline publishes the GitHub Release from release-notes/<version>.md,
// so the site reads the same files and no second copy of the notes exists.
const files = import.meta.glob<MarkdownInstance<Record<string, never>>>(
  '../../../release-notes/*.md',
  { eager: true },
);

export interface Release {
  version: string;
  notes: MarkdownInstance<Record<string, never>>;
}

function parts(version: string) {
  return version.split('.').map(Number);
}

function newerFirst(left: Release, right: Release) {
  const [a, b] = [parts(left.version), parts(right.version)];
  for (let index = 0; index < Math.max(a.length, b.length); index += 1) {
    const difference = (b[index] ?? 0) - (a[index] ?? 0);
    if (difference !== 0) return difference;
  }
  return 0;
}

export const releases: Release[] = Object.entries(files)
  .map(([path, notes]) => ({
    version: path.slice(path.lastIndexOf('/') + 1, -'.md'.length),
    notes,
  }))
  .sort(newerFirst);
