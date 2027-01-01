import {
  blockedLink,
  blockedSite,
  blockerContextLine,
  blockerPrompt,
  buildReviewMessage,
  developmentBlockerFixture,
  exampleBlock,
  invalidChallengeAnswerMessage,
  invalidJustificationMessage,
  workBlockAcceptsActions,
  workBlockHeadline,
  workBlockHint,
  workBlockProgress,
  workBlockQuestion,
  workBlockReasonMessage,
  workBlockTimeLeft,
  type BlockerDisplayContext,
  type BlockerWorkBlock,
} from './blocker-state';

export {};

type ReviewOutcome =
  | { status: 'grant' }
  | { status: 'challenge'; question: string }
  | { status: 'deny'; reason: string }
  | { status: 'invalid_answer'; reason: string }
  | { status: 'stale_session' | 'host_failure' | 'expired' };

interface BlockerRuntimeAPI {
  sendMessage(message: Record<string, unknown>): Promise<unknown>;
}

interface BlockerChromeAPI {
  runtime: BlockerRuntimeAPI;
}

const chromeAPI = chrome as BlockerChromeAPI;
const context = document.querySelector<HTMLElement>('#context')!;
const task = document.querySelector<HTMLElement>('#task-title')!;
const host = document.querySelector<HTMLElement>('#target-host')!;
const domain = document.querySelector<HTMLElement>('#domain')!;
const domainLink = document.querySelector<HTMLAnchorElement>('#domain-link')!;
const domainText = document.querySelector<HTMLElement>('#domain-text')!;
const domainCopied = document.querySelector<HTMLElement>('#domain-copied')!;
const question = document.querySelector<HTMLElement>('#question')!;
const hint = document.querySelector<HTMLElement>('#hint')!;
const hintText = document.querySelector<HTMLElement>('#hint-text')!;
const openSettings = document.querySelector<HTMLButtonElement>('#open-settings')!;
const form = document.querySelector<HTMLFormElement>('#review-form')!;
const justification = document.querySelector<HTMLTextAreaElement>('#justification')!;
const submit = document.querySelector<HTMLButtonElement>('#submit')!;
const statusMessage = document.querySelector<HTMLElement>('#status')!;
const remaining = document.querySelector<HTMLElement>('#remaining')!;
const remainingTime = document.querySelector<HTMLElement>('#remaining-time')!;
const breakButton = document.querySelector<HTMLButtonElement>('#break')!;

const requestID = new URL(location.href).searchParams.get('request');
const demoContext =
  exampleBlock(location.href) ??
  (__CURFEW_BLOCKER_DEMO__ ? developmentBlockerFixture(location.href) : null);
let challengeIsVisible = false;
let workBlockMode = false;

function stop(message: string): void {
  statusMessage.textContent = message;
  statusMessage.dataset.tone = 'blocked';
  justification.disabled = true;
  submit.disabled = true;
  breakButton.disabled = true;
}

/** Counts the block down and lowers the landscape's sun as it runs out. */
function tick(workBlock: BlockerWorkBlock): void {
  const now = new Date();
  const timeLeft = workBlockTimeLeft(workBlock, now);
  remaining.hidden = timeLeft === null;
  remainingTime.textContent = timeLeft ?? '';
  const progress = workBlockProgress(workBlock, now);
  if (progress !== null) {
    document.documentElement.style.setProperty('--block-progress', String(progress));
  }
}

function showWorkBlock(response: BlockerDisplayContext, workBlock: BlockerWorkBlock): void {
  // A work block has no reviewer: a reason opens the site until the block
  // ends, the same rule as apps on the Mac, or the block's one break opens all.
  workBlockMode = true;
  document.title = 'Blocked · Curfew';
  document.documentElement.dataset.mode = 'block';
  context.dataset.kind = 'block';
  host.textContent = workBlockHeadline(blockedSite(response).name, workBlock);
  hintText.textContent = workBlockHint(response);
  hint.hidden = false;
  openSettings.hidden = false;
  tick(workBlock);
  setInterval(() => tick(workBlock), 1000);
  if (!workBlockAcceptsActions(workBlock)) {
    question.hidden = true;
    form.hidden = true;
    return;
  }
  question.textContent = workBlockQuestion(response);
  justification.rows = 2;
  submit.textContent = 'Allow until block ends';
  submit.disabled = true;
  breakButton.hidden = false;
  if (workBlock.canTakeBreak === false) {
    breakButton.disabled = true;
    breakButton.textContent = 'Break already used';
  }
}

function render(response: BlockerDisplayContext): void {
  task.textContent = blockerContextLine(response);
  const site = blockedSite(response);
  const link = blockedLink(response);
  domainText.textContent = link.text;
  domainLink.setAttribute('aria-label', link.label);
  domainLink.href = response.url;
  domain.hidden = false;
  if (response.workBlock !== undefined) {
    showWorkBlock(response, response.workBlock);
    return;
  }
  host.textContent = site.name;
  const prompt = blockerPrompt(response);
  question.textContent = prompt.question;
  challengeIsVisible = prompt.isChallenge;
  if (prompt.isChallenge) {
    submit.textContent = 'Submit answer';
  }
  justification.focus();
}

async function load(): Promise<void> {
  if (demoContext !== null) {
    render(demoContext);
    return;
  }
  if (requestID === null) {
    stop('This request is no longer available. Open the destination again.');
    return;
  }
  const response = (await chromeAPI.runtime.sendMessage({
    type: 'get_blocker_context',
    requestID,
  })) as BlockerDisplayContext | null;
  if (response === null) {
    stop('This request expired. Open the destination again.');
    return;
  }
  render(response);
}

let copiedReset: ReturnType<typeof setTimeout> | undefined;

// Following the link would only land on this page again, so a click copies the
// address. It stays a real link so the browser's own Copy Link works on it.
domainLink.addEventListener('click', (event) => {
  event.preventDefault();
  clearTimeout(copiedReset);
  navigator.clipboard.writeText(domainLink.href).then(
    () => {
      domain.dataset.copied = '';
      domainCopied.textContent = 'Link copied';
      copiedReset = setTimeout(() => {
        delete domain.dataset.copied;
        domainCopied.textContent = '';
      }, 2000);
    },
    () => {
      delete domain.dataset.copied;
      domainCopied.textContent = 'Could not copy the link.';
    },
  );
});

justification.addEventListener('input', () => {
  if (workBlockMode && statusMessage.dataset.tone !== 'blocked') {
    submit.disabled = justification.value.trim().length < 20;
  }
});

openSettings.addEventListener('click', () => {
  if (demoContext !== null) {
    statusMessage.textContent = 'This is an example, so nothing changes.';
    return;
  }
  void chromeAPI.runtime.sendMessage({ type: 'open_settings' }).then((opened) => {
    if (opened === true) {
      statusMessage.textContent = '';
      delete statusMessage.dataset.tone;
      return;
    }
    statusMessage.textContent =
      'Couldn’t open Curfew. Open it from your Applications folder, then go to Settings → Work blocks.';
    statusMessage.dataset.tone = 'blocked';
  });
});

breakButton.addEventListener('click', () => {
  if (demoContext !== null) {
    statusMessage.textContent = 'This is an example, so nothing changes.';
    return;
  }
  if (requestID === null) {
    return;
  }
  breakButton.disabled = true;
  statusMessage.textContent = 'Starting your break…';
  statusMessage.dataset.tone = 'working';
  void chromeAPI.runtime
    .sendMessage({ type: 'take_break', requestID })
    .then((value) => {
      const outcome = value as ReviewOutcome;
      if (outcome.status === 'grant') {
        statusMessage.textContent = 'Break started. Opening the page…';
        return;
      }
      if (outcome.status === 'deny') {
        breakButton.textContent = 'Break already used';
        statusMessage.textContent = outcome.reason;
        statusMessage.dataset.tone = 'blocked';
        return;
      }
      breakButton.disabled = false;
      statusMessage.textContent = 'Couldn’t reach Curfew. Try again.';
      statusMessage.dataset.tone = 'blocked';
    })
    .catch(() => {
      breakButton.disabled = false;
      statusMessage.textContent = 'Couldn’t reach Curfew. Try again.';
      statusMessage.dataset.tone = 'blocked';
    });
});

form.addEventListener('submit', (event) => {
  event.preventDefault();
  if (demoContext !== null) {
    statusMessage.textContent = 'This is an example, so nothing changes.';
    return;
  }
  if (requestID === null) {
    return;
  }
  const message = buildReviewMessage(requestID, justification.value, challengeIsVisible);
  if (message === null) {
    statusMessage.textContent = workBlockMode
      ? workBlockReasonMessage
      : challengeIsVisible
        ? invalidChallengeAnswerMessage
        : invalidJustificationMessage;
    statusMessage.dataset.tone = 'blocked';
    return;
  }
  submit.disabled = true;
  statusMessage.textContent = 'Checking…';
  statusMessage.dataset.tone = 'working';
  void chromeAPI.runtime
    .sendMessage(message)
    .then((value) => {
      const outcome = value as ReviewOutcome;
      if (outcome.status === 'grant') {
        statusMessage.textContent = 'Opening destination…';
        return;
      }
      if (outcome.status === 'challenge') {
        challengeIsVisible = true;
        question.textContent = outcome.question;
        justification.value = '';
        submit.textContent = 'Submit answer';
        submit.disabled = false;
        statusMessage.textContent = 'More detail needed.';
        justification.focus();
        return;
      }
      if (outcome.status === 'deny') {
        stop(outcome.reason);
        return;
      }
      if (outcome.status === 'invalid_answer') {
        statusMessage.textContent = outcome.reason;
        statusMessage.dataset.tone = 'blocked';
        submit.disabled = false;
        return;
      }
      if (outcome.status === 'stale_session') {
        stop('The task changed. Open the destination again if you still need it.');
        return;
      }
      if (outcome.status === 'expired') {
        stop('This request expired. Open the destination again.');
        return;
      }
      statusMessage.textContent = 'Review is unavailable. Try again.';
      statusMessage.dataset.tone = 'blocked';
      submit.disabled = false;
    })
    .catch(() => {
      statusMessage.textContent = 'Review is unavailable. Try again.';
      statusMessage.dataset.tone = 'blocked';
      submit.disabled = false;
    });
});

void load().catch(() => {
  stop('This request could not be loaded. Open the destination again.');
});
