import './repository-root.mjs';
import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import test from 'node:test';

const icon = 'Curfew/AppIcon.icon';

/** Reads the width, height and color type from a PNG's first chunk. */
async function pngHeader(path) {
  const bytes = await readFile(path);
  assert.equal(bytes.toString('latin1', 12, 16), 'IHDR', `${path} is not a PNG`);
  return { width: bytes.readUInt32BE(16), height: bytes.readUInt32BE(20), colorType: bytes[25] };
}

test('the app icon has its own sky and sun for Light, Dark and tinted looks', async () => {
  const source = JSON.parse(await readFile(`${icon}/icon.json`, 'utf8'));
  const appearances = (values) => values.map(({ appearance }) => appearance ?? 'light');
  assert.deepEqual(appearances(source['fill-specializations']), ['light', 'dark']);

  const used = [];
  for (const layer of source.groups.flatMap(({ layers }) => layers)) {
    const images = layer['image-name-specializations'];
    assert.ok(images, `${layer.name} has one picture for every look`);
    assert.deepEqual(appearances(images), ['light', 'dark', 'tinted']);
    used.push(...images.map(({ value }) => value));
  }
  assert.equal(new Set(used).size, used.length, 'Two looks share a picture');

  // Every picture the icon names must exist, and none may be left over.
  assert.deepEqual((await readdir(`${icon}/Assets`)).sort(), used.sort());
  for (const name of used) {
    assert.deepEqual(
      await pngHeader(`${icon}/Assets/${name}`),
      { width: 1024, height: 1024, colorType: 6 },
      `${name} must be 1024 pixels square with transparency`,
    );
  }
});
