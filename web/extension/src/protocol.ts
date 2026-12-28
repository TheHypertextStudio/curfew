export interface NormalizedDestination {
  origin: string;
  path: string;
}

export interface OriginScope {
  kind: 'origin';
  origin: string;
}

export interface PathPrefixScope {
  kind: 'path_prefix';
  origin: string;
  path: string;
}

export type BrowserDestinationScope = OriginScope | PathPrefixScope;

export interface BrowserPolicyTask {
  id: string;
  title: string;
}

export interface BrowserPolicyGrant {
  scope: BrowserDestinationScope;
  expiresAt: string;
}

export interface BrowserPolicySnapshot {
  schemaVersion: 'browser-policy/1';
  sessionID: string;
  task: BrowserPolicyTask;
  tracking: 'running' | 'paused' | 'idle';
  scopes: BrowserDestinationScope[];
  grants: BrowserPolicyGrant[];
  breakEndsAt: string | null;
  connectionIsHealthy: boolean;
  generatedAt: string;
  /**
   * Present only when a work block, not a Docket task, produced the policy.
   * Nobody reviews access outside Docket, so the blocked page asks nothing.
   */
  workBlock?: BrowserWorkBlock;
}

export interface BrowserWorkBlock {
  title: string;
  /** Absent while the block has no planned end. */
  endsAt?: string;
  /** When the block began. Curfew versions before the blocked page's actions omit it. */
  startedAt?: string;
  /** Whether the block's one break is still there to take. */
  canTakeBreak?: boolean;
}

export interface NativeReviewResult {
  decision: 'grant' | 'challenge' | 'deny';
  reason: string;
  scope?: BrowserDestinationScope;
  question?: string;
}

export interface NativeResponse {
  schemaVersion: 'browser-host/1';
  requestId: string;
  type:
    | 'get_policy'
    | 'review_destination'
    | 'judge_destination'
    | 'take_break'
    | 'open_settings'
    | 'heartbeat'
    | 'focus';
  policy?: BrowserPolicySnapshot;
  result?: NativeReviewResult;
  error?: string;
  policyRevision?: string;
  generatedAt: string;
}
