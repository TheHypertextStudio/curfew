/** Runtime bindings. Secrets are uploaded separately and never committed. */
export interface Env extends Partial<Omit<LicenseWorkerBindings, 'LICENSE_KV'>> {
  CONFIGURATION_SHA256?: string;
  CONFIGURATION_COMMIT?: string;
  LICENSE_ORIGIN?: string;
  RETIRED_LICENSE_HOSTS?: string;
  STRIPE_WEBHOOK_SECRET: string;
  LICENSE_PRIVATE_KEY: string;
  LICENSE_KV: LicenseStore;
  LICENSE_DB?: D1Database;
}

export interface LicenseStore {
  get(key: string): Promise<string | null>;
  put(key: string, value: string, options?: { expirationTtl?: number }): Promise<void>;
  delete(key: string): Promise<void>;
  list(options?: {
    prefix?: string;
    limit?: number;
  }): Promise<{ keys: Array<{ name: string }>; list_complete: boolean }>;
}

export type LicenseRequest = Pick<Request, 'url' | 'method' | 'headers' | 'body'>;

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
  customer_details?: { email?: unknown } | null;
  metadata?: Record<string, unknown> | null;
  subscription?: unknown;
  payment_intent?: unknown;
  invoice?: unknown;
  amount_paid?: unknown;
  amount_remaining?: unknown;
  currency?: unknown;
  refunded?: unknown;
  period_end?: unknown;
  parent?: { subscription_details?: { subscription?: unknown } | null } | null;
  lines?: {
    data?: Array<{ subscription?: unknown; period?: { end?: unknown } | null } | null>;
  } | null;
  payments?: { data?: StripeObject[] } | null;
  payment?: { type?: unknown; payment_intent?: unknown } | null;
}

/** A signature-verified Stripe event whose envelope matches this issuer. */
export interface StripeEvent {
  id: string;
  type: string;
  livemode: boolean;
  data?: { object?: StripeObject | null } | null;
}
