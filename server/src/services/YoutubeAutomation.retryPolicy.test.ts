import { describe, expect, it } from 'vitest';
import { downloadFailureRetryAt, retryDelayMs } from './YoutubeAutomation';

const MIN = 60 * 1000;
const NOW = 1_700_000_000_000;

describe('downloadFailureRetryAt', () => {
  it('retries a missing-format failure within the hour whatever the attempt count', () => {
    const message = 'Command failed: yt-dlp ...\nERROR: [youtube] abc: Requested format is not available';
    for (const attempts of [1, 2, 3, 27]) {
      expect(downloadFailureRetryAt(message, attempts, NOW).getTime()).toBe(NOW + 30 * MIN);
    }
  });

  it('retries a timeout or network failure within the hour instead of parking it for days', () => {
    // Owner report 2026-12-08: long episodes were "not downloaded in a timely manner" because a
    // 600 s yt-dlp timeout walked the 30 min -> 6 h -> 24 h -> 7 day ladder.
    const messages = [
      'yt-dlp timed out after 600s (partial files kept for resume)',
      'Command failed: yt-dlp ...\nRead timed out.',
      'ERROR: Unable to download video data: Connection reset by peer',
    ];
    for (const message of messages) {
      for (const attempts of [1, 2, 4, 9]) {
        expect(downloadFailureRetryAt(message, attempts, NOW).getTime()).toBe(NOW + 30 * MIN);
      }
    }
  });

  it('keeps a bounded backoff ladder for genuine failures', () => {
    expect(downloadFailureRetryAt('ERROR: Video unavailable', 1, NOW).getTime()).toBe(NOW + retryDelayMs(1));
    expect(downloadFailureRetryAt('ERROR: Video unavailable', 2, NOW).getTime()).toBe(NOW + 2 * 60 * MIN);
    expect(downloadFailureRetryAt('ERROR: Video unavailable', 3, NOW).getTime()).toBe(NOW + 6 * 60 * MIN);
    // Never a week: a row that is genuinely broken still needs re-checking daily.
    expect(downloadFailureRetryAt('ERROR: Video unavailable', 4, NOW).getTime()).toBe(NOW + 24 * 60 * MIN);
    expect(downloadFailureRetryAt('ERROR: Video unavailable', 12, NOW).getTime()).toBe(NOW + 24 * 60 * MIN);
  });
});
