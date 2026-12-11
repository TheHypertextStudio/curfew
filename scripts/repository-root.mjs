// The tooling tests read and run repository files by their repository paths, and
// the shared pipeline runs them from scripts/. Import this module first so every
// test in the file starts at the repository root wherever it was launched.
import { fileURLToPath } from 'node:url';

process.chdir(fileURLToPath(new URL('..', import.meta.url)));
