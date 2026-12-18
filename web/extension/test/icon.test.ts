import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';

import { PNG } from 'pngjs';
import { describe, expect, it } from 'vitest';

// The drift check against the app icon needs AppKit, so it runs with the Mac
// tooling tests in scripts/extension-icons.test.mjs.
describe('extension icons', () => {
  it.each([16, 32, 48, 128])('ship a %i-pixel icon that browsers accept', async (size) => {
    const image = PNG.sync.read(await readFile(resolve(`icons/icon-${size}.png`)));
    expect(image.width).toBe(size);
    expect(image.height).toBe(size);

    const visiblePixels: Array<{ x: number; y: number }> = [];
    for (let y = 0; y < image.height; y += 1) {
      for (let x = 0; x < image.width; x += 1) {
        if (image.data[(y * image.width + x) * 4 + 3] > 0) {
          visiblePixels.push({ x, y });
        }
      }
    }
    expect(visiblePixels.length).toBeGreaterThan(0);
    expect(visiblePixels.length).toBeLessThan(size * size);

    if (size === 128) {
      // Chrome's store icon keeps its artwork inside a 16-pixel margin.
      const xs = visiblePixels.map(({ x }) => x);
      const ys = visiblePixels.map(({ y }) => y);
      expect(Math.min(...xs)).toBeGreaterThanOrEqual(16);
      expect(Math.max(...xs)).toBeLessThanOrEqual(111);
      expect(Math.min(...ys)).toBeGreaterThanOrEqual(16);
      expect(Math.max(...ys)).toBeLessThanOrEqual(111);
    }
  });
});
