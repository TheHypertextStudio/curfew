import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import test from 'node:test';
import { activationGates } from './release-candidate.mjs';
import { draftReceipt, sealReceipt, previousVersionFromFeed } from './activation-receipt.mjs';

const candidate = Object.freeze({
  schemaVersion: 1,
  version: '0.0.26',
  team: 'T95VDD3A4W',
  runID: '48000000000',
  sourceCommit: 'a'.repeat(40),
  configurationSHA256: 'b'.repeat(64),
  releaseConfigurationSHA256: 'c'.repeat(64),
  dmgSHA256: 'd'.repeat(64),
  appcastSHA256: 'e'.repeat(64),
  sparkleKey: '/nTixzbNLaV9ZMpWlLHn6E03k4FDhWp+rolbmGAV8Is=',
});
const now = Date.parse('2026-12-08T18:00:00Z');

const passing = (receipt) => ({
  ...receipt,
  gates: Object.fromEntries(
    activationGates.map((gate) => [gate, { outcome: 'pass', evidence: `observed ${gate}` }]),
  ),
});
const seal = (receipt, overrides = {}) =>
  sealReceipt({
    text: JSON.stringify(receipt),
    candidate,
    now,
    mainHead: candidate.sourceCommit,
    ...overrides,
  });

test('a draft copies the candidate and never marks a gate as passed', () => {
  const draft = draftReceipt({ candidate, operator: 'Willie', previousVersion: '0.0.16', now });
  assert.deepEqual(draft.candidate, candidate);
  assert.equal(draft.operator, 'Willie');
  assert.equal(draft.previousVersion, '0.0.16');
  assert.equal(draft.observedAt, '2026-12-08T18:00:00.000Z');
  assert.deepEqual(Object.keys(draft.gates), [...activationGates]);
  for (const gate of Object.values(draft.gates)) {
    assert.equal(gate.outcome, 'pending');
    assert.equal(gate.evidence, '');
  }
});

test('an unfilled draft cannot be sealed', () => {
  const { problems } = seal(draftReceipt({ candidate, operator: 'Willie', now }));
  for (const gate of activationGates)
    assert.ok(
      problems.some((problem) => problem.includes(gate)),
      `${gate} must be reported`,
    );
});

test('a filled receipt seals to the digest of its exact bytes', () => {
  const receipt = passing(draftReceipt({ candidate, operator: 'Willie', now }));
  const text = JSON.stringify(receipt);
  const result = sealReceipt({ text, candidate, now, mainHead: candidate.sourceCommit });
  assert.deepEqual(result.problems, []);
  assert.equal(result.sha256, createHash('sha256').update(text).digest('hex'));
});

test('a receipt for different bytes, a stale one, or a moved main is refused', () => {
  const receipt = passing(draftReceipt({ candidate, operator: 'Willie', now }));
  assert.match(
    seal({ ...receipt, candidate: { ...candidate, dmgSHA256: 'f'.repeat(64) } }).problems.join(),
    /candidate/,
  );
  assert.match(seal(receipt, { now: now + 70 * 60_000 }).problems.join(), /fresh|stale|minutes/);
  assert.match(seal(receipt, { mainHead: 'f'.repeat(40) }).problems.join(), /main/);
});

test('an operator is required and evidence cannot be blank', () => {
  const receipt = passing(draftReceipt({ candidate, operator: '  ', now }));
  assert.match(seal(receipt).problems.join(), /operator/);
  const blank = passing(draftReceipt({ candidate, operator: 'Willie', now }));
  blank.gates.rollback.evidence = '   ';
  assert.match(seal(blank).problems.join(), /rollback/);
});

test('the previous version comes from the live feed', () => {
  const feed =
    '<item><sparkle:version>0.0.16</sparkle:version><sparkle:shortVersionString>0.0.16</sparkle:shortVersionString></item>';
  assert.equal(previousVersionFromFeed(feed), '0.0.16');
  assert.throws(() => previousVersionFromFeed('<rss/>'), /feed/);
});
