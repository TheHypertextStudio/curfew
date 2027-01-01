import type { BrowserDestinationScope, BrowserPolicySnapshot } from './protocol';

export interface DynamicRuleAction {
  type: 'allow' | 'block';
}

export interface DynamicRuleCondition {
  regexFilter: string;
  isUrlFilterCaseSensitive: true;
  resourceTypes: ['main_frame'];
}

export interface DynamicRule {
  id: number;
  priority: number;
  action: DynamicRuleAction;
  condition: DynamicRuleCondition;
}

const blockRule: DynamicRule = {
  id: 1,
  priority: 1,
  action: { type: 'block' },
  condition: {
    regexFilter: '^https?://',
    isUrlFilterCaseSensitive: true,
    resourceTypes: ['main_frame'],
  },
};

const breakRule: DynamicRule = {
  id: 2,
  priority: 100,
  action: { type: 'allow' },
  condition: {
    regexFilter: '^https?://',
    isUrlFilterCaseSensitive: true,
    resourceTypes: ['main_frame'],
  },
};

export function buildFailClosedRules(): DynamicRule[] {
  return [blockRule];
}

/**
 * A block ends at its planned time even when Curfew is gone, so removing the
 * app during a block never leaves Chrome limited for good.
 */
export function workBlockHasEnded(policy: BrowserPolicySnapshot, now: Date): boolean {
  const endsAt = policy.workBlock?.endsAt;
  return endsAt !== undefined && Date.parse(endsAt) <= now.getTime();
}

export function buildDynamicRules(
  policy: BrowserPolicySnapshot | null,
  now: Date,
  deniedScopes: BrowserDestinationScope[] = [],
): DynamicRule[] {
  if (policy === null) {
    return [];
  }

  const onBreak =
    policy.breakEndsAt !== null && new Date(policy.breakEndsAt).getTime() > now.getTime();
  if (policy.workBlock !== undefined) {
    if (onBreak || workBlockHasEnded(policy, now)) {
      return [];
    }
  } else {
    const base = buildFailClosedRules();
    if (onBreak) {
      base.push(breakRule);
      return base;
    }
    const scopes = new Map<string, BrowserDestinationScope>();
    for (const scope of policy.scopes) {
      scopes.set(scopeKey(scope), scope);
    }
    for (const grant of policy.grants) {
      if (new Date(grant.expiresAt).getTime() > now.getTime()) {
        scopes.set(scopeKey(grant.scope), grant.scope);
      }
    }
    const sortedScopes = [...scopes.entries()].sort(([left], [right]) => left.localeCompare(right));
    base.push(
      ...sortedScopes.map(([, scope], index): DynamicRule => ({
        id: 1_000 + index,
        priority: 100,
        action: { type: 'allow' },
        condition: {
          regexFilter: scopeRegex(scope),
          isUrlFilterCaseSensitive: true,
          resourceTypes: ['main_frame'],
        },
      })),
    );
    return base;
  }

  const scopes = new Map<string, BrowserDestinationScope>();
  for (const scope of policy.scopes) {
    scopes.set(scopeKey(scope), scope);
  }
  for (const grant of policy.grants) {
    if (new Date(grant.expiresAt).getTime() > now.getTime()) {
      scopes.set(scopeKey(grant.scope), grant.scope);
    }
  }
  const sortedScopes = [...scopes.entries()].sort(([left], [right]) => left.localeCompare(right));
  const rules: DynamicRule[] = sortedScopes.map(([, scope], index): DynamicRule => ({
    id: 1_000 + index,
    priority: 100,
    action: { type: 'allow' },
    condition: {
      regexFilter: scopeRegex(scope),
      isUrlFilterCaseSensitive: true,
      resourceTypes: ['main_frame'],
    },
  }));

  const denied = new Map<string, BrowserDestinationScope>();
  for (const scope of deniedScopes) {
    const key = scopeKey(scope);
    if (!scopes.has(key)) {
      denied.set(key, scope);
    }
  }
  const sortedDenied = [...denied.entries()].sort(([left], [right]) => left.localeCompare(right));
  rules.push(
    ...sortedDenied.map(([, scope], index): DynamicRule => ({
      id: 50_000 + index,
      priority: 50,
      action: { type: 'block' },
      condition: {
        regexFilter: scopeRegex(scope),
        isUrlFilterCaseSensitive: true,
        resourceTypes: ['main_frame'],
      },
    })),
  );
  return rules;
}

function escapeRegex(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function scopeKey(scope: BrowserDestinationScope): string {
  return `${scope.kind}\u0000${scope.origin}\u0000${scope.kind === 'path_prefix' ? scope.path : ''}`;
}

function scopeRegex(scope: BrowserDestinationScope): string {
  const origin = escapeRegex(scope.origin);
  if (scope.kind === 'origin' || scope.path === '/') {
    return `^${origin}(/|$)`;
  }
  if (scope.path.endsWith('/')) {
    return `^${origin}${escapeRegex(scope.path)}`;
  }
  return `^${origin}${escapeRegex(scope.path)}(/|[?#]|$)`;
}
