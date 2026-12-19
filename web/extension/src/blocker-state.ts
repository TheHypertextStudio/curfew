export interface BlockerPromptContext {
  question: string;
  challengeQuestion?: string;
}

export interface BlockerDisplayContext extends BlockerPromptContext {
  taskTitle: string;
  hostname: string;
}

export interface BlockerWorkBlock {
  title: string;
  endsAt?: string;
}

export const workBlockHint =
  'To open this site in later blocks, add it to the profile in Curfew Settings → Work blocks.';

/** What a work block's blocked page says instead of asking for a reason. */
export function workBlockNotice(workBlock: BlockerWorkBlock, locale?: string): string {
  if (workBlock.endsAt === undefined) {
    return 'Blocked until this work block ends.';
  }
  const time = new Date(workBlock.endsAt).toLocaleTimeString(locale, {
    hour: 'numeric',
    minute: '2-digit',
  });
  return `Blocked until ${time}.`;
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

export function developmentBlockerFixture(href: string): BlockerDisplayContext | null {
  const url = new URL(href);
  if (url.searchParams.get('curfew-demo') !== '1') {
    return null;
  }
  return {
    taskTitle: 'Complete LVBT social strategy',
    hostname: 'instagram.com',
    question:
      'What will you do on instagram.com, and what will you produce for Complete LVBT social strategy?',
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
