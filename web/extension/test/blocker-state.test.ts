import { describe, expect, it } from 'vitest';

import {
  blockedLink,
  blockedSite,
  workBlockQuestion,
  workBlockHint,
  blockerContextLine,
  blockerPrompt,
  buildReviewMessage,
  developmentBlockerFixture,
  workBlockAcceptsActions,
  workBlockHeadline,
  workBlockProgress,
  workBlockTimeLeft,
} from '../src/blocker-state';

describe('blocker state', () => {
  it('tells a work block which site is blocked and when it opens again', () => {
    expect(
      workBlockHeadline(
        'youtube.com',
        { title: 'Snorkel', endsAt: '2026-09-08T17:30:00.000Z' },
        'en-US',
      ),
    ).toMatch(/^youtube\.com is blocked until \d{1,2}:30\s?[AP]M$/);
    expect(workBlockHeadline('youtube.com', { title: 'Snorkel' })).toBe(
      'youtube.com is blocked until this work block ends',
    );
  });

  it('counts down the time left in the block', () => {
    const block = {
      title: 'Snorkel',
      startedAt: '2026-09-08T17:00:00.000Z',
      endsAt: '2026-09-08T18:00:00.000Z',
    };
    expect(workBlockTimeLeft(block, new Date('2026-09-08T17:36:19.400Z'))).toBe('23:41');
    expect(workBlockTimeLeft(block, new Date('2026-09-08T16:00:00.000Z'))).toBe('2:00:00');
    expect(workBlockTimeLeft(block, new Date('2026-09-08T18:05:00.000Z'))).toBe('0:00');
    expect(workBlockTimeLeft({ title: 'Snorkel' }, new Date())).toBeNull();
  });

  it('sets the sun by how far through the block it is', () => {
    const block = {
      title: 'Snorkel',
      startedAt: '2026-09-08T17:00:00.000Z',
      endsAt: '2026-09-08T18:00:00.000Z',
    };
    expect(workBlockProgress(block, new Date('2026-09-08T17:15:00.000Z'))).toBe(0.25);
    expect(workBlockProgress(block, new Date('2026-09-08T19:00:00.000Z'))).toBe(1);
    expect(workBlockProgress({ title: 'Snorkel', endsAt: block.endsAt }, new Date())).toBeNull();
  });

  it('offers the reason and break only when this Curfew can answer them', () => {
    expect(workBlockAcceptsActions({ title: 'Snorkel', canTakeBreak: false })).toBe(true);
    expect(workBlockAcceptsActions({ title: 'Snorkel' })).toBe(false);
  });

  it('restores the targeted challenge after a blocker-page reload', () => {
    expect(
      blockerPrompt({
        question: 'What will you do here?',
        challengeQuestion: 'Which release section do you need?',
      }),
    ).toEqual({
      question: 'Which release section do you need?',
      isChallenge: true,
    });
  });

  it('submits a reloaded challenge answer without restarting the initial review', () => {
    expect(buildReviewMessage('request-1', 'The packaging section.', true)).toEqual({
      type: 'review_destination',
      requestID: 'request-1',
      challengeAnswer: 'The packaging section.',
    });
  });

  it("uses Docket's UTF-16 character limits for an initial justification", () => {
    expect(buildReviewMessage('request-1', '😀'.repeat(10), false)).toMatchObject({
      justification: '😀'.repeat(10),
    });
    expect(buildReviewMessage('request-1', 'short', false)).toBeNull();
    expect(buildReviewMessage('request-1', '😀'.repeat(500), false)).not.toBeNull();
    expect(buildReviewMessage('request-1', '😀'.repeat(501), false)).toBeNull();
  });

  it('accepts one through 1,000 UTF-16 characters for a challenge answer', () => {
    expect(buildReviewMessage('request-1', 'x', true)).toEqual({
      type: 'review_destination',
      requestID: 'request-1',
      challengeAnswer: 'x',
    });
    expect(buildReviewMessage('request-1', '😀'.repeat(500), true)).not.toBeNull();
    expect(buildReviewMessage('request-1', '😀'.repeat(501), true)).toBeNull();
  });

  it("heads the page with the site's own name and puts the domain under it", () => {
    const named = {
      taskTitle: 'Plan',
      hostname: 'youtube.com',
      url: 'https://youtube.com/',
      siteName: 'YouTube',
      question: '',
    };
    expect(blockedSite(named)).toEqual({ name: 'YouTube', domain: 'youtube.com' });
    expect(blockedSite({ ...named, siteName: undefined })).toEqual({
      name: 'youtube.com',
      domain: null,
    });
  });

  it('offers the blocked address as a link to copy', () => {
    const named = {
      taskTitle: 'Plan',
      hostname: 'youtube.com',
      url: 'https://youtube.com/watch?v=1',
      siteName: 'YouTube',
      question: '',
    };
    expect(blockedLink(named)).toEqual({ text: 'youtube.com', label: 'youtube.com, copy link' });
    expect(blockedLink({ ...named, siteName: undefined })).toEqual({
      text: 'Copy link',
      label: 'Copy link to youtube.com',
    });
  });

  it('names the site and its domain where it says how to allow it in every block', () => {
    const context = {
      taskTitle: 'Plan',
      hostname: 'youtube.com',
      url: 'https://youtube.com/',
      siteName: 'YouTube',
      question: '',
    };
    expect(workBlockHint(context)).toBe(
      'To allow YouTube in every block, add youtube.com to the block’s profile.',
    );
    expect(workBlockHint({ ...context, siteName: undefined })).toBe(
      'To allow youtube.com in every block, add it to the block’s profile.',
    );
  });

  it("asks for a reason by the site's name", () => {
    const context = {
      taskTitle: 'Plan',
      hostname: 'youtube.com',
      url: 'https://youtube.com/',
      siteName: 'YouTube',
      question: '',
    };
    expect(workBlockQuestion(context)).toBe('Need YouTube for this block? Say why.');
  });

  it('says what the blocked page belongs to', () => {
    const task = {
      taskTitle: 'Write the launch plan',
      hostname: 'youtube.com',
      url: 'https://youtube.com/',
      question: '',
    };
    expect(blockerContextLine(task)).toBe('Task: Write the launch plan');
    expect(blockerContextLine({ ...task, workBlock: { title: 'Deep work' } })).toBe(
      'Work block: Deep work',
    );
  });

  it('exposes the screenshot state only in an explicit development fixture', () => {
    const href = 'chrome-extension://curfew/blocker.html?curfew-demo=1';

    expect(developmentBlockerFixture(href)).toEqual({
      taskTitle: 'Complete LVBT social strategy',
      hostname: 'instagram.com',
      url: 'https://instagram.com/',
      siteName: 'Instagram',
      question:
        'What will you do on Instagram, and what will you produce for Complete LVBT social strategy?',
    });
    expect(developmentBlockerFixture('chrome-extension://curfew/blocker.html')).toBeNull();
  });
});
