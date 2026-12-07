import { describe, expect, it } from 'vitest';
import { retryDelayMs } from './YoutubeAutomation';

describe('retryDelayMs', () => {
  it('backs off 30 min, 2 h, 6 h, 24 h and never parks a row for a week', () => {
    // Owner report 2026-12-08: "Not all newly published videos ... are being downloaded in a timely
    // manner" — a genuinely failing row must still be re-checked daily, not abandoned for 7 days.
    expect(retryDelayMs(1)).toBe(30 * 60 * 1000);
    expect(retryDelayMs(2)).toBe(2 * 60 * 60 * 1000);
    expect(retryDelayMs(3)).toBe(6 * 60 * 60 * 1000);
    expect(retryDelayMs(4)).toBe(24 * 60 * 60 * 1000);
    expect(retryDelayMs(9)).toBe(24 * 60 * 60 * 1000);
  });
});
