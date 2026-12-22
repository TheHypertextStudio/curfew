export interface BlockerPromptContext {
  question: string;
  challengeQuestion?: string;
}

export interface BlockerWorkBlock {
  title: string;
  endsAt?: string;
  startedAt?: string;
  canTakeBreak?: boolean;
}

export interface BlockerDisplayContext extends BlockerPromptContext {
  taskTitle: string;
  hostname: string;
  /** The full address the person tried to open, which the page's link copies. */
  url: string;
  /** The name the site gives itself, such as "YouTube", when it gives one. */
  siteName?: string;
  workBlock?: BlockerWorkBlock;
}

/**
 * The site's name for the headline, and its domain for the line under it.
 * Without a name the headline shows the domain, so the line under it is empty.
 */
export function blockedSite(context: BlockerDisplayContext): {
  name: string;
  domain: string | null;
} {
  return context.siteName === undefined
    ? { name: context.hostname, domain: null }
    : { name: context.siteName, domain: context.hostname };
}

/** The link under the headline: its words, and what a screen reader calls it. */
export function blockedLink(context: BlockerDisplayContext): { text: string; label: string } {
  const { domain } = blockedSite(context);
  return domain === null
    ? { text: 'Copy link', label: `Copy link to ${context.hostname}` }
    : { text: domain, label: `${domain}, copy link` };
}

/** The line above the headline that says what the person is working on. */
export function blockerContextLine(context: BlockerDisplayContext): string {
  return context.workBlock === undefined
    ? `Task: ${context.taskTitle}`
    : `Work block: ${context.workBlock.title}`;
}

/** How to let the blocked site into every block, naming the site and what to add. */
export function workBlockHint(context: BlockerDisplayContext): string {
  const site = blockedSite(context);
  return site.domain === null
    ? `To allow ${site.name} in every block, add it to the block’s profile.`
    : `To allow ${site.name} in every block, add ${site.domain} to the block’s profile.`;
}

/** The label over the reason field that lets a site through for the rest of the block. */
export function workBlockQuestion(context: BlockerDisplayContext): string {
  return `Need ${blockedSite(context).name} for this block? Say why.`;
}

export const workBlockReasonMessage = 'Write at least 20 characters.';

/**
 * Whether the Curfew on this Mac can answer the blocked page's actions. Older
 * versions send no break state and route every review to Docket.
 */
export function workBlockAcceptsActions(workBlock: BlockerWorkBlock): boolean {
  return workBlock.canTakeBreak !== undefined;
}

/** "23:41": the time left in the block, or `null` without a planned end. */
export function workBlockTimeLeft(workBlock: BlockerWorkBlock, now: Date): string | null {
  if (workBlock.endsAt === undefined) {
    return null;
  }
  const seconds = Math.max(0, Math.ceil((Date.parse(workBlock.endsAt) - now.getTime()) / 1000));
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const rest = String(seconds % 60).padStart(2, '0');
  return hours > 0 ? `${hours}:${String(minutes).padStart(2, '0')}:${rest}` : `${minutes}:${rest}`;
}

/** How far through the block it is, from 0 at its start to 1 at its end. */
export function workBlockProgress(workBlock: BlockerWorkBlock, now: Date): number | null {
  if (workBlock.endsAt === undefined || workBlock.startedAt === undefined) {
    return null;
  }
  const start = Date.parse(workBlock.startedAt);
  const length = Date.parse(workBlock.endsAt) - start;
  if (!(length > 0)) {
    return null;
  }
  return Math.min(1, Math.max(0, (now.getTime() - start) / length));
}

/** The headline a work block's blocked page shows instead of asking for a reason. */
export function workBlockHeadline(
  siteName: string,
  workBlock: BlockerWorkBlock,
  locale?: string,
): string {
  if (workBlock.endsAt === undefined) {
    return `${siteName} is blocked until this work block ends`;
  }
  const time = new Date(workBlock.endsAt).toLocaleTimeString(locale, {
    hour: 'numeric',
    minute: '2-digit',
  });
  return `${siteName} is blocked until ${time}`;
}

export const invalidJustificationMessage = 'Justification must contain 20 to 1,000 characters.';
export const invalidChallengeAnswerMessage = 'Challenge answer must contain 1 to 1,000 characters.';

const answerLimitBytes = 8_192;
const maximumAnswerCharacters = 1_000;
const textEncoder = new TextEncoder();

export function blockerPrompt(context: BlockerPromptContext): {
  question: string;
  isChallenge: boolean;
} {
  if (context.challengeQuestion !== undefined) {
    return { question: context.challengeQuestion, isChallenge: true };
  }
  return { question: context.question, isChallenge: false };
}

/** The page setup offers, so people see a blocked site before a block stops one. */
export function exampleBlock(href: string): BlockerDisplayContext | null {
  if (new URL(href).searchParams.get('example') !== '1') {
    return null;
  }
  const now = Date.now();
  return {
    taskTitle: 'Example',
    hostname: 'example.com',
    url: 'https://example.com/',
    question: '',
    workBlock: {
      title: 'Example',
      startedAt: new Date(now - 20 * 60_000).toISOString(),
      endsAt: new Date(now + 25 * 60_000).toISOString(),
      canTakeBreak: true,
    },
  };
}

export function developmentBlockerFixture(href: string): BlockerDisplayContext | null {
  const url = new URL(href);
  const demo = url.searchParams.get('curfew-demo');
  if (demo === 'block') {
    const now = Date.now();
    return {
      taskTitle: 'Write the launch plan',
      hostname: 'youtube.com',
      url: 'https://youtube.com/',
      siteName: 'YouTube',
      question: '',
      workBlock: {
        title: 'Write the launch plan',
        startedAt: new Date(now - 26 * 60_000 - 19_000).toISOString(),
        endsAt: new Date(now + 23 * 60_000 + 41_000).toISOString(),
        canTakeBreak: url.searchParams.get('curfew-break') !== 'used',
      },
    };
  }
  if (demo !== '1') {
    return null;
  }
  return {
    taskTitle: 'Complete LVBT social strategy',
    hostname: 'instagram.com',
    url: 'https://instagram.com/',
    siteName: 'Instagram',
    question:
      'What will you do on Instagram, and what will you produce for Complete LVBT social strategy?',
  };
}

export function buildReviewMessage(
  requestID: string,
  rawAnswer: string,
  isChallenge: boolean,
): Record<string, unknown> | null {
  const answer = rawAnswer.trim();
  const minimumCharacters = isChallenge ? 1 : 20;
  if (
    answer.length < minimumCharacters ||
    answer.length > maximumAnswerCharacters ||
    textEncoder.encode(answer).byteLength > answerLimitBytes
  ) {
    return null;
  }
  return {
    type: 'review_destination',
    requestID,
    ...(isChallenge ? { challengeAnswer: answer } : { justification: answer }),
  };
}
