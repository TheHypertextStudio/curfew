/** Runtime bindings. Secrets are uploaded separately and never committed. */
export interface Env extends Partial<Omit<LicenseWorkerBindings, 'LICENSE_KV'>> {
  CONFIGURATION_SHA256?: string;
  CONFIGURATION_COMMIT?: string;
  /** The release build the shared pipeline made. Empty for a local copy. */
  STUDIO_VERSION?: string;
  STUDIO_BUILD?: string;
  LICENSE_ORIGIN?: string;
  RETIRED_LICENSE_HOSTS?: string;
  STRIPE_WEBHOOK_SECRET: string;
  LICENSE_PRIVATE_KEY: string;
  LICENSE_KV: LicenseStore;
  LICENSE_DB?: D1Database;
}

export interface LicenseStorePutOptions {
  expirationTtl?: number;
}

export interface LicenseStoreListOptions {
  prefix?: string;
  limit?: number;
}

export interface LicenseStoreListKey {
  name: string;
}

export interface LicenseStoreListResult {
  keys: LicenseStoreListKey[];
  list_complete: boolean;
}

export interface LicenseStore {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: LicenseStorePutOptions): Promise<void>;
  delete(key: string): Promise<void>;
  list(options?: LicenseStoreListOptions): Promise<LicenseStoreListResult>;
}

export type LicenseRequest = Pick<Request, 'url' | 'method' | 'headers' | 'body'>;

export interface StripeCustomerDetails {
  email?: unknown;
}

export interface StripeSubscriptionDetails {
  subscription?: unknown;
}

export interface StripeInvoiceParent {
  subscription_details?: StripeSubscriptionDetails | null;
}

export interface StripeLinePeriod {
  end?: unknown;
}

export interface StripeLineItem {
  subscription?: unknown;
  period?: StripeLinePeriod | null;
}

export interface StripeLineList {
  data?: Array<StripeLineItem | null>;
}

export interface StripePaymentsList {
  data?: StripeObject[];
}

export interface StripePaymentReference {
  type?: unknown;
  payment_intent?: unknown;
}

/**
 * The Stripe object fields this issuer reads, across the checkout sessions,
 * invoices, invoice payments, charges and subscriptions it handles. Stripe's
 * signed API contract fixes the nesting, but every leaf stays `unknown` so the
 * issuer validates each value before it affects an entitlement.
 */
export interface StripeObject {
  id?: unknown;
  mode?: unknown;
  status?: unknown;
  payment_status?: unknown;
  customer_email?: unknown;
  customer_details?: StripeCustomerDetails | null;
  metadata?: Record<string, unknown> | null;
  subscription?: unknown;
  payment_intent?: unknown;
  invoice?: unknown;
  amount_paid?: unknown;
  amount_remaining?: unknown;
  currency?: unknown;
  refunded?: unknown;
  period_end?: unknown;
  parent?: StripeInvoiceParent | null;
  lines?: StripeLineList | null;
  payments?: StripePaymentsList | null;
  payment?: StripePaymentReference | null;
}

export interface StripeEventData {
  object?: StripeObject | null;
}

/** A signature-verified Stripe event whose envelope matches this issuer. */
export interface StripeEvent {
  id: string;
  type: string;
  livemode: boolean;
  data?: StripeEventData | null;
}
