import { readFileSync, existsSync } from 'node:fs';
import assert from 'node:assert/strict';
import test from 'node:test';

const project = readFileSync(new URL('../Curfew.xcodeproj/project.pbxproj', import.meta.url), 'utf8');
test('A clean checkout shares the documented app scheme and both test targets', () => {
  const scheme = readFileSync(new URL('../Curfew.xcodeproj/xcshareddata/xcschemes/Curfew.xcscheme', import.meta.url), 'utf8');
  const build = /<BuildAction[\s\S]*?<\/BuildAction>/.exec(scheme)?.[0];
  const tests = /<TestAction[\s\S]*?<\/TestAction>/.exec(scheme)?.[0];
  assert.match(build, /BlueprintName = "Curfew"/);
  assert.match(tests, /reference = "container:CurfewTests\.xctestplan"\s+default = "YES"/);
  // The shared pipeline runs the default plan, so UI tests live in their own plan.
  for (const [target, identifier] of [['CurfewTests', '9BD3FB902F4D4587007B2E95'], ['CurfewUITests', '9BD3FB9A2F4D4587007B2E95']]) {
    assert.match(tests, new RegExp(`container:${target}\\.xctestplan`));
    const plan = JSON.parse(readFileSync(new URL(`../${target}.xctestplan`, import.meta.url), 'utf8'));
    assert.deepEqual(plan.testTargets.map((entry) => entry.target.name), [target]);
    assert.equal(plan.testTargets[0].target.identifier, identifier);
    assert.ok(project.includes(`${identifier} /*`), `Unknown test plan target ${identifier}`);
  }
  for (const [, identifier] of scheme.matchAll(/BlueprintIdentifier = "([A-F0-9]+)"/g)) {
    assert.ok(project.includes(`${identifier} /*`), `Unknown scheme target ${identifier}`);
  }
});

test('Xcode resolves shared library, protocol contract, and updater together', () => {
  const references = [...project.matchAll(/packageReferences = \(([\s\S]*?)\);/g)];
  assert.equal(references.length, 1, 'Duplicate packageReferences hides earlier dependencies');
  for (const name of ['CurfewKit', 'curfew-protocols', 'Sparkle']) {
    assert.ok(references[0][1].includes(name), `${name} must be in the package graph`);
  }
});

for (const label of ['studio.hypertext.curfew.daemon', 'studio.hypertext.apps.curfew.dev.daemon']) {
  test(`Helper ${label} registers its own authenticated endpoint`, () => {
    const plist = readFileSync(new URL(`../Curfew/Resources/LaunchDaemons/${label}.plist`, import.meta.url), 'utf8');
    const services = /<key>MachServices<\/key>\s*<dict>([\s\S]*?)<\/dict>/.exec(plist);
    assert.ok(services, 'Mach service registration is required for authenticated replies');
    assert.ok(services[1].includes(`<key>${label}</key>`));
    assert.match(plist, /<key>RunAtLoad<\/key>\s*<true\/>/);
  });
}

test('Formatting checks include real shared-package directories', () => {
  const recipe = readFileSync(new URL('../justfile', import.meta.url), 'utf8');
  const directories = /source_dirs := "([^"]+)"/.exec(recipe)[1].split(' ');
  for (const directory of directories) assert.ok(existsSync(new URL(`../${directory}`, import.meta.url)), directory);
  assert.ok(directories.includes('CurfewKit/Sources'));
  assert.ok(directories.includes('CurfewKit/Tests'));
});

