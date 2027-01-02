import { bindings, defineConfig, triggers } from 'cf/config';
import { loadDeploymentArtifact } from '../../scripts/deployment-config.mjs';

// The provisioned Worker and KV namespace for each environment. The staging
// variables still point a build at a disposable copy when one is set.
const resources = {
  production: {
    worker: 'curfew-issue-license',
    kv: '4313ea07769f4578a8fdd412620a412e',
    database: '45e5213b-bc31-436c-bbd4-8cf63eff0ba3',
  },
  staging: {
    worker: 'curfew-issue-license-staging',
    kv: 'f533e31c946f4960898e09ef285bd743',
    database: 'f89b3a65-26c0-4e2b-98c0-99e6a31f7024',
  },
};

export default defineConfig(async (ctx) => {
  if (!['production', 'staging'].includes(ctx.mode || ''))
    throw new Error('Explicit license deployment mode required');
  const config = await loadDeploymentArtifact(ctx.mode);
  const production = ctx.mode === 'production';
  const id = production
    ? resources.production.kv
    : (process.env.CURFEW_LICENSE_KV_NAMESPACE_ID ?? resources.staging.kv);
  const workerName = production
    ? resources.production.worker
    : (process.env.CURFEW_LICENSE_WORKER_NAME ?? resources.staging.worker);
  if (!id || !/^[a-f0-9]{32}$/.test(id))
    throw new Error('Provisioned license KV namespace ID required');
  if (!production && (id === resources.production.kv || workerName === resources.production.worker))
    throw new Error('Staging must not use production license resources');
  const databaseID = production
    ? (process.env.CURFEW_LICENSE_PRODUCTION_DATABASE_ID ?? resources.production.database)
    : (process.env.CURFEW_LICENSE_STAGING_DATABASE_ID ?? resources.staging.database);
  if (
    databaseID &&
    !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/.test(databaseID)
  )
    throw new Error('Explicit retained license database UUID required');
  if (
    !production &&
    databaseID &&
    (databaseID === resources.production.database ||
      databaseID === process.env.CURFEW_LICENSE_PRODUCTION_DATABASE_ID)
  )
    throw new Error('Staging must not use production license database');
  const retiredHosts = (config.retiredLicenseOrigins || []).map((origin) => new URL(origin).host);
  return {
    accountId: '2500680a3b2b0fe6a011c1c25fed5008',
    worker: {
      name: workerName,
      entrypoint: 'src/index.ts',
      compatibilityDate: '2026-07-31',
      workersDev: false,
      observability: { enabled: true },
      triggers: databaseID ? [triggers.scheduled({ schedule: '*/5 * * * *' })] : [],
      domains: [new URL(config.licenseOrigin).host, ...retiredHosts],
      env: {
        LICENSE_KV: bindings.kv({ id }),
        ...(databaseID ? { LICENSE_DB: bindings.d1({ id: databaseID }) } : {}),
        LICENSE_ORIGIN: bindings.text(config.licenseOrigin),
        STRIPE_MODE: bindings.text(production ? 'live' : 'test'),
        RESTORE_EMAIL_FROM: bindings.text(config.recoveryEmailFrom),
        PURCHASE_PORTAL_URL: bindings.text(config.purchasePortalOrigin),
        EMAIL: bindings.sendEmail({
          allowedSenderAddresses: [config.recoveryEmailFrom],
        }),
        RESTORE_IP_LIMIT: bindings.rateLimit({
          namespace: production ? '1781921001' : '1781921101',
          simple: { limit: 5, period: 60 },
        }),
        RESTORE_EMAIL_LIMIT: bindings.rateLimit({
          namespace: production ? '1781921002' : '1781921102',
          simple: { limit: 1, period: 60 },
        }),
        CONFIGURATION_SHA256: bindings.text(config.sha256),
        CONFIGURATION_COMMIT: bindings.text(config.sourceCommit),
        // The shared pipeline names each release build, so a crash report can say which one failed.
        STUDIO_VERSION: bindings.text(process.env.STUDIO_VERSION ?? ''),
        STUDIO_BUILD: bindings.text(process.env.STUDIO_BUILD ?? ''),
        RETIRED_LICENSE_HOSTS: bindings.text(JSON.stringify(retiredHosts)),
      },
    },
  };
});
