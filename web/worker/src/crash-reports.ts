import { reportCrash } from '@thehypertextstudio/crash-reports';
import type { Env } from './types.js';

/**
 * Tells the Studio's crash hub where the license service failed. Never throws, and sends neither
 * the error's message nor anything from the request.
 */
export async function reportFailure(error: unknown, env: Env): Promise<void> {
  // No change to this code can fix an outage of D1. A query it refuses names an SQLite error.
  const message = String(error);
  if (/\bD1_/.test(message) && !/\bSQLITE_(?:ERROR|CONSTRAINT|MISMATCH|RANGE)/.test(message))
    return;
  await reportCrash(error, {
    component: 'curfew.license',
    version: env.STUDIO_VERSION,
    build: env.STUDIO_BUILD,
  });
}
