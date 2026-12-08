import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { access, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { isDeepStrictEqual } from 'node:util';
import { pathToFileURL } from 'node:url';
import { activationGates } from './release-candidate.mjs';
import { loadEnvironment } from './deployment-config.mjs';

const repository = 'TheHypertextStudio/curfew';
const version = /^0\.0\.(0|[1-9]\d*)$/;
const freshnessMilliseconds = 3_600_000;

/**
 * Starts an owner receipt from what the retained candidate proves. Every gate stays
 * `pending`: the gates describe observations on real devices and services, and only
 * the owner can supply them.
 */
export function draftReceipt({ candidate, operator, previousVersion, now = Date.now() }) {
  return {
    operator,
    observedAt: new Date(now).toISOString(),
    candidate: { ...candidate },
    ...(previousVersion === undefined ? {} : { previousVersion }),
    gates: Object.fromEntries(
      activationGates.map((gate) => [gate, { outcome: 'pending', evidence: '' }]),
    ),
  };
}

/** Reads the public predecessor from the feed that updaters fetch today. */
export function previousVersionFromFeed(feed) {
  const found = /<sparkle:shortVersionString>([^<]+)<\/sparkle:shortVersionString>/.exec(feed)?.[1];
  if (!found || !version.test(found)) throw new Error('The live feed names no 0.0.x version');
  return found;
}

/**
 * Checks a filled receipt the way the activation workflow will, so a failure shows up
 * here and not twenty minutes into a production run. The digest covers the canonical
 * compact JSON, which is exactly what the sealed file stores.
 */
export function sealReceipt({ text, candidate, now = Date.now(), mainHead }) {
  const problems = [];
  let receipt;
  try {
    receipt = JSON.parse(text);
  } catch {
    return { problems: ['The receipt is not valid JSON'] };
  }
  if (!receipt.operator?.trim?.()) problems.push('operator must name the person who observed');
  const observed = Date.parse(receipt.observedAt);
  if (!Number.isFinite(observed) || observed > now || now - observed > freshnessMilliseconds)
    problems.push('observedAt is not fresh: it must be within the last 60 minutes');
  if (!isDeepStrictEqual(receipt.candidate, candidate))
    problems.push('candidate differs from the retained candidate.json');
  for (const gate of activationGates) {
    const entry = receipt.gates?.[gate];
    if (entry?.outcome !== 'pass') problems.push(`${gate} must have outcome "pass"`);
    else if (!entry.evidence?.trim()) problems.push(`${gate} needs evidence from an observation`);
  }
  if (receipt.previousVersion !== undefined) {
    if (
      !version.test(receipt.previousVersion) ||
      BigInt(receipt.previousVersion.split('.')[2]) >= BigInt(candidate.version.split('.')[2])
    )
      problems.push('previousVersion must be an older 0.0.x release');
  }
  if (mainHead !== candidate.sourceCommit)
    problems.push('main has moved past the candidate commit, so activation would be refused');
  if (problems.length) return { problems };
  const canonical = JSON.stringify(receipt);
  return {
    problems,
    canonical,
    sha256: createHash('sha256').update(canonical).digest('hex'),
  };
}

const gh = (...args) => execFileSync('gh', args, { encoding: 'utf8' }).trim();

async function readCandidate(directory) {
  return JSON.parse(await readFile(join(directory, 'candidate.json'), 'utf8'));
}

async function main([command, directory, receiptPath, operator]) {
  if (command === 'draft' && directory && receiptPath && operator) {
    const exists = await access(receiptPath).then(
      () => true,
      () => false,
    );
    if (exists) throw new Error(`${receiptPath} exists; refusing to replace owner evidence`);
    const candidate = await readCandidate(directory);
    const { siteOrigin } = await loadEnvironment('production');
    const feed = await (await fetch(`${siteOrigin}/appcast.xml`)).text();
    const draft = draftReceipt({
      candidate,
      operator,
      previousVersion: previousVersionFromFeed(feed),
    });
    await writeFile(receiptPath, `${JSON.stringify(draft, null, 2)}\n`, { flag: 'wx', mode: 0o600 });
    console.log(
      `Wrote ${receiptPath}. Set each gate to "pass" with the evidence you observed and set observedAt to the time you finish, then run: seal ${directory} ${receiptPath}`,
    );
    return;
  }
  if (command === 'seal' && directory && receiptPath) {
    const candidate = await readCandidate(directory);
    const mainHead = JSON.parse(gh('api', `repos/${repository}/git/ref/heads/main`)).object.sha;
    const result = sealReceipt({
      text: await readFile(receiptPath, 'utf8'),
      candidate,
      mainHead,
    });
    if (result.problems.length) {
      console.error(result.problems.map((problem) => `- ${problem}`).join('\n'));
      process.exitCode = 1;
      return;
    }
    const sealed = `${receiptPath}.sealed`;
    await writeFile(sealed, result.canonical, { flag: 'w', mode: 0o600 });
    const websiteRun = gh(
      'run',
      'list',
      '--repo',
      repository,
      '--workflow',
      'website.yml',
      '--branch',
      'main',
      '--commit',
      candidate.sourceCommit,
      '--status',
      'success',
      '--json',
      'databaseId',
      '--jq',
      '.[0].databaseId',
    );
    if (!websiteRun) throw new Error('No successful website run exists for the candidate commit');
    console.log(`The receipt is valid for ${candidate.version}. Run these two commands:`);
    console.log(
      `gh secret set CURFEW_RELEASE_ACCEPTANCE_RECEIPT --env production --repo ${repository} < ${sealed}`,
    );
    console.log(
      `gh workflow run activate-production.yml --repo ${repository} -f candidate_run_id=${candidate.runID} -f website_run_id=${websiteRun} -f receipt_sha256=${result.sha256}`,
    );
    return;
  }
  throw new Error('Use: draft <candidate-dir> <receipt-path> <operator> | seal <candidate-dir> <receipt-path>');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  await main(process.argv.slice(2));
}
