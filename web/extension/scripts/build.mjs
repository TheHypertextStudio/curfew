import { mkdir, writeFile, copyFile } from 'node:fs/promises';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

import { build } from 'esbuild';

import { readStoreIdentity } from './identity.mjs';
import { buildManifest } from './manifest.mjs';

const packageDirectory = resolve(dirname(fileURLToPath(import.meta.url)), '..');
// The blocked page draws with Curfew's web design system, the same package the
// site uses, so its roles, fonts and theme script are copied, never restated.
const designDirectory = resolve(packageDirectory, '../../landing/public/site-assets/design');
const designFiles = [
  'tokens.css',
  'theme-init.js',
  'fonts/Calistoga-Regular.ttf',
  'fonts/Calistoga-OFL.txt',
  'fonts/HankenGrotesk.ttf',
  'fonts/HankenGrotesk-OFL.txt',
];
const flavor = process.argv[2];
if (flavor !== 'development' && flavor !== 'draft' && flavor !== 'production') {
  throw new Error('Build flavor must be development, draft, or production');
}
const outputArgument = process.argv.indexOf('--outdir');
const outputDirectory =
  outputArgument === -1
    ? resolve(packageDirectory, 'dist', flavor)
    : resolve(process.argv[outputArgument + 1]);
const hostName =
  flavor === 'development'
    ? 'studio.hypertext.curfew.dev.browser'
    : 'studio.hypertext.curfew.browser';
const identityArgument = process.argv.indexOf('--identity');
const manifest = buildManifest(
  flavor,
  flavor === 'production'
    ? await readStoreIdentity(
        identityArgument === -1 ? undefined : resolve(process.argv[identityArgument + 1]),
      )
    : null,
);

await mkdir(outputDirectory, { recursive: true });
await mkdir(resolve(outputDirectory, 'icons'), { recursive: true });
await mkdir(resolve(outputDirectory, 'fonts'), { recursive: true });
await Promise.all([
  build({
    entryPoints: [resolve(packageDirectory, 'src/background.ts')],
    outfile: resolve(outputDirectory, 'background.js'),
    bundle: true,
    define: { __CURFEW_NATIVE_HOST__: JSON.stringify(hostName) },
    format: 'esm',
    minify: flavor !== 'development',
    platform: 'browser',
    target: 'chrome120',
  }),
  ...['blocker', 'setup', 'popup'].flatMap((page) => [
    build({
      entryPoints: [resolve(packageDirectory, `src/${page}.ts`)],
      outfile: resolve(outputDirectory, `${page}.js`),
      bundle: true,
      define: { __CURFEW_BLOCKER_DEMO__: String(flavor === 'development') },
      format: 'esm',
      minify: flavor !== 'development',
      platform: 'browser',
      target: 'chrome120',
    }),
    copyFile(resolve(packageDirectory, `${page}.html`), resolve(outputDirectory, `${page}.html`)),
    copyFile(resolve(packageDirectory, `${page}.css`), resolve(outputDirectory, `${page}.css`)),
  ]),
  ...designFiles.map((file) =>
    copyFile(resolve(designDirectory, file), resolve(outputDirectory, file)),
  ),
  ...[16, 32, 48, 128].map((size) =>
    copyFile(
      resolve(packageDirectory, `icons/icon-${size}.png`),
      resolve(outputDirectory, `icons/icon-${size}.png`),
    ),
  ),
  writeFile(resolve(outputDirectory, 'manifest.json'), `${JSON.stringify(manifest, null, 2)}\n`),
]);
