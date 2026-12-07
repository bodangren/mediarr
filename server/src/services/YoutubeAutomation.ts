import fsp from 'node:fs/promises';
import pathPosix from 'node:path/posix';
import { and, desc, eq, gt, inArray, isNull, lt, lte, or, sql } from 'drizzle-orm';
import * as schema from '../db/schema';
import { planYoutubeRetention, runYoutubeRetention } from './YoutubeRetentionService';
import { isPodcastSource } from './YoutubeLibrary';
import { YoutubeFeedPoller, type PollResult } from './YoutubeFeedPoller';
import { YoutubeDownloadService, type DownloadResult } from './YoutubeDownloadService';

/**
 * Scheduled YouTube automation (track feature_youtube_library_20261107, Phase 3/4).
 *
 * The retention run writes a receipt for every execution - dry runs included - so "did the nightly
 * job fire, and what did it do?" is answerable without reading logs. Receipts are append-only JSONL
 * in the config dir, one line per run.
 */

type Drizzle = any;

export interface RetentionReceipt {
  at: string;
  dryRun: boolean;
  retentionDays: number;
  candidates: number;
  moved: Array<{ id: number; originalPath: string; quarantinePath: string }>;
  failed: Array<{ id: number; path: string; error: string }>;
  skipped: number;
}

export function receiptPath(configDir: string): string {
  return pathPosix.join(configDir, 'youtube-retention-receipts.jsonl');
}

export async function runRetention(
  drizzle: Drizzle,
  options: {
    configDir: string;
    mediaRoot: string;
    quarantineRoot: string;
    retentionDays?: number;
    dryRun?: boolean;
  },
): Promise<RetentionReceipt> {
  const days = options.retentionDays ?? 7;
  const dryRun = options.dryRun !== false;
  const rows = await drizzle
    .select({
      id: schema.youtubeVideos.id,
      path: schema.youtubeVideos.path,
      isWatched: schema.youtubeVideos.isWatched,
      watchedAt: schema.youtubeVideos.watchedAt,
      source: schema.youtubeVideos.source,
      subscriptionId: schema.youtubeVideos.subscriptionId,
      publishedAt: schema.youtubeVideos.publishedAt,
    })
    .from(schema.youtubeVideos)
    .where(eq(schema.youtubeVideos.status, 'AVAILABLE'));

  // Owner request 2026-12-05: a viewed podcast episode leaves on the daily pass, not after a week.
  const subscriptions = await drizzle
    .select({ id: schema.youtubeSubscriptions.id, options: schema.youtubeSubscriptions.options })
    .from(schema.youtubeSubscriptions);
  const podcastSubscriptionIds = new Set<number>(
    (subscriptions as Array<{ id: number; options: unknown }>)
      .filter((row) => isPodcastSource(row.options))
      .map((row) => Number(row.id)),
  );

  const plan = planYoutubeRetention(rows, {
    mediaRoot: options.mediaRoot,
    quarantineRoot: options.quarantineRoot,
    retentionDays: days,
    podcastSubscriptionIds,
  });
  const outcome = await runYoutubeRetention(plan, {
    io: {
      mkdir: (dir, mkdirOptions) => fsp.mkdir(dir, mkdirOptions),
      rename: (from, to) => fsp.rename(from, to),
      copyFile: (from, to) => fsp.copyFile(from, to),
      unlink: (file) => fsp.unlink(file),
      stat: async (file) => ({ size: (await fsp.stat(file)).size }),
      appendFile: (file, data) => fsp.appendFile(file, data),
    },
    dryRun,
  });

  if (!dryRun) {
    for (const entry of outcome.moved) {
      await drizzle.update(schema.youtubeVideos).set({
        status: 'QUARANTINED',
        path: entry.quarantinePath,
        error: null,
      }).where(eq(schema.youtubeVideos.id, entry.id));
    }
  }

  const receipt: RetentionReceipt = {
    at: new Date().toISOString(),
    dryRun,
    retentionDays: days,
    candidates: plan.videos.length,
    moved: outcome.moved,
    failed: outcome.failed,
    skipped: plan.plan.skipped.length,
  };
  await fsp.appendFile(receiptPath(options.configDir), `${JSON.stringify(receipt)}\n`);
  return receipt;
}

export async function readRetentionReceipts(configDir: string, limit = 20): Promise<RetentionReceipt[]> {
  try {
    const text = await fsp.readFile(receiptPath(configDir), 'utf-8');
    return text
      .split('\n')
      .filter((line) => line.trim().length > 0)
      .slice(-limit)
      .map((line) => JSON.parse(line) as RetentionReceipt);
  } catch (error) {
    if ((error as NodeJS.ErrnoException).code === 'ENOENT') return [];
    throw error;
  }
}

export interface PollAllReceipt {
  at: string;
  subscriptions: number;
  results: PollResult[];
  queued: number;
  failures: number;
}

/** Default pull window: the YouTube library's seven-day retention window. */
export const DEFAULT_PULL_WINDOW_DAYS = 7;

/**
 * The pull window for one subscription. Episodes published before it are never queued; a
 * subscription may widen or narrow it with `options.retentionDays` (clamped to 1–365 days).
 */
export function pullWindowDays(options: unknown): number {
  const record = (options ?? {}) as { retentionDays?: unknown };
  const days = Number(record.retentionDays);
  if (Number.isFinite(days) && days >= 1 && days <= 365) return Math.trunc(days);
  return DEFAULT_PULL_WINDOW_DAYS;
}

/**
 * Queued rows a poll proved outside the retention window. A row is retired when the listing
 * carried its date and that date is older than the window, or — once the bounded listing has
 * reached past the window — when the row is simply absent from the in-window ids.
 */
export function planQueueTrim(
  queued: ReadonlyArray<{ id: number; videoId: string }>,
  result: Pick<PollResult, 'windowVideoIds' | 'outsideVideoIds' | 'windowComplete'>,
): number[] {
  const inWindow = new Set(result.windowVideoIds);
  const outside = new Set(result.outsideVideoIds);
  return queued
    .filter((row) => outside.has(row.videoId) || (result.windowComplete && !inWindow.has(row.videoId)))
    .map((row) => row.id);
}

async function trimQueuedOutsideWindow(
  drizzle: Drizzle,
  subscriptionId: number,
  result: PollResult,
): Promise<number> {
  if (result.outsideVideoIds.length === 0 && !result.windowComplete) return 0;
  const queued = await drizzle
    .select({ id: schema.youtubeVideos.id, videoId: schema.youtubeVideos.videoId })
    .from(schema.youtubeVideos)
    .where(and(
      eq(schema.youtubeVideos.subscriptionId, subscriptionId),
      // FAILED rows outside the window would sit on the weekly retry ladder for ever; only the
      // in-window ones are still worth an attempt.
      inArray(schema.youtubeVideos.status, ['PENDING', 'FAILED']),
    ));
  const cancelIds = planQueueTrim(queued, result);
  if (cancelIds.length === 0) return 0;
  await drizzle.update(schema.youtubeVideos)
    .set({ status: 'DELETED', error: 'pull-window: published outside the retention window' })
    .where(inArray(schema.youtubeVideos.id, cancelIds));
  return cancelIds.length;
}

/**
 * How many videos a poll may queue for a subscription. Podcast sources queue only the newest few:
 * retention keeps `keepLatest`, so downloading the whole poll cap would waste bandwidth/disk that
 * the prune then throws away. A couple of extra slots absorb entries that are already queued or
 * filtered between polls. Shared by the scheduled poller and the SPA's poll-now route.
 */
export function podcastQueueCap(options: unknown): number | null {
  const record = (options ?? {}) as { podcast?: unknown; keepLatest?: unknown };
  if (record.podcast !== true) return null;
  const keepLatest = Number(record.keepLatest);
  const keep = Number.isFinite(keepLatest) && keepLatest >= 1 ? keepLatest : 3;
  return Math.max(1, Math.min(10, keep + 2));
}

/** Poll every enabled subscription; one receipt line per run with per-subscription results. */
export async function pollAllSubscriptions(
  drizzle: Drizzle,
  options: { configDir: string; poller?: YoutubeFeedPoller },
): Promise<PollAllReceipt> {
  const poller = options.poller ?? new YoutubeFeedPoller();
  const subscriptions = await drizzle
    .select({
      id: schema.youtubeSubscriptions.id,
      url: schema.youtubeSubscriptions.url,
      title: schema.youtubeSubscriptions.title,
      options: schema.youtubeSubscriptions.options,
    })
    .from(schema.youtubeSubscriptions)
    .where(eq(schema.youtubeSubscriptions.enabled, true));

  const results: PollResult[] = [];
  for (const subscription of subscriptions) {
    const queueCap = podcastQueueCap(subscription.options);
    const windowDays = pullWindowDays(subscription.options);
    const result = await poller.poll({
      id: subscription.id,
      url: subscription.url,
      title: subscription.title,
      queueCap,
      windowDays,
    }, {
      videos: {
        existingVideoIds: async () => new Set(
          (await drizzle.select({ videoId: schema.youtubeVideos.videoId }).from(schema.youtubeVideos))
            .map((video: { videoId: string }) => video.videoId),
        ),
        findByVideoId: async (videoId: string) => (await drizzle
          .select({ id: schema.youtubeVideos.id })
          .from(schema.youtubeVideos)
          .where(eq(schema.youtubeVideos.videoId, videoId))
          .limit(1))[0] ?? null,
        insert: async (entry) => (await drizzle
          .insert(schema.youtubeVideos)
          .values({
            subscriptionId: entry.subscriptionId,
            videoId: entry.videoId,
            source: 'SUBSCRIPTION',
            title: entry.title,
            channel: entry.channel ?? null,
            durationSeconds: entry.durationSeconds ?? null,
            publishedAt: entry.publishedAt ?? null,
            status: 'PENDING',
          })
          .returning({ id: schema.youtubeVideos.id }))[0],
      },
      recordPoll: async (subscriptionId, outcome) => {
        await drizzle.update(schema.youtubeSubscriptions)
          .set({ lastPolledAt: outcome.at, lastError: outcome.error ?? null })
          .where(eq(schema.youtubeSubscriptions.id, subscriptionId));
      },
    });
    if (result.error === null) {
      const trimmed = await trimQueuedOutsideWindow(drizzle, subscription.id, result);
      if (trimmed > 0) {
        console.log(`YouTube poll: retired ${trimmed} queued episode(s) outside the ${result.windowDays}-day window`);
      }
    }
    results.push(result);
  }

  const receipt: PollAllReceipt = {
    at: new Date().toISOString(),
    subscriptions: subscriptions.length,
    results,
    queued: results.reduce((sum, result) => sum + result.queued, 0),
    failures: results.reduce((sum, result) => sum + result.failures.length + (result.error ? 1 : 0), 0),
  };
  await fsp.appendFile(pathPosix.join(options.configDir, 'youtube-poll-receipts.jsonl'), `${JSON.stringify(receipt)}\n`);
  return receipt;
}

export interface DownloadReceipt {
  at: string;
  attempted: number;
  downloaded: number;
  failed: Array<{ id: number; videoId: string; error: string }>;
}

/** Download a bounded batch of PENDING videos; receipt line per run. */
/**
 * A FAILED row from before the unit was given `--cookies-from-browser` can be retried once the
 * cookie fix lands. Rows that already failed *with* the cookie flag are left FAILED so a bot-check
 * does not retry forever.
 */
export function shouldRequeueLegacyBotFailure(error: string | null): boolean {
  if (!error) return false;
  if (!error.includes('Sign in to confirm')) return false;
  return !error.includes('--cookies-from-browser');
}

/**
 * Backoff for a retried download: a bot-check or network failure is usually transient (the same
 * video often succeeds later), so retry after 30 min, then 6 h, then 24 h; from the fourth attempt it
 * drops to a weekly retry instead of giving up. YouTube bot-checks clear when the owner's browser
 * cookies refresh, so abandoning a video forever would be wrong.
 */
export function retryDelayMs(attempts: number): number {
  // Capped at one day: a row that keeps failing still deserves a daily re-check, and the old
  // week-long tail parked long episodes for days (owner report 2026-12-08).
  if (attempts > 4) return 24 * 60 * 60 * 1000;
  const steps = [30 * 60 * 1000, 2 * 60 * 60 * 1000, 6 * 60 * 60 * 1000, 24 * 60 * 60 * 1000];
  const index = Math.max(0, Math.min(steps.length - 1, attempts - 1));
  return steps[index]!;
}

/** yt-dlp/site-side flake: a new extraction failure hides every stream for one request. */
export function isTransientFormatFailure(error: string | null | undefined): boolean {
  return typeof error === 'string' && error.includes('Requested format is not available');
}

/**
 * Failures that are worth retrying soon: format flakes, timeouts (the partial transfer is kept and
 * resumed), and network errors. A long episode on a slow link hits several of these before it
 * completes, so each one must cost minutes — not a day (owner report 2026-12-08).
 */
export function isTransientDownloadFailure(error: string | null | undefined): boolean {
  if (typeof error !== 'string') return false;
  if (error.includes('Requested format is not available')) return true;
  return /timed out|timeout|Read timed out|Connection reset|connection reset|ECONNRESET|ETIMEDOUT|Unable to download|Temporary failure in name resolution|network is unreachable/i
    .test(error);
}

/**
 * When to retry a failed download. Format availability, timeouts and network errors are *transient*
 * (and a broken yt-dlp release fails every episode the same way), so they retry within the hour
 * however many attempts have piled up; every other failure walks the {@link retryDelayMs} ladder.
 * Both the scheduled worker and the manual download route must use this, or a manual retry parks an
 * episode for a week (measured 2026-11-25: two rows at attempts 27/13, retryAt +7 days).
 */
export function downloadFailureRetryAt(error: string, attempts: number, now = Date.now()): Date {
  return new Date(now + (isTransientDownloadFailure(error) ? 30 * 60 * 1000 : retryDelayMs(attempts)));
}

/**
 * A row parked by the old policy (format flake on the week-long ladder) never recovers on its own
 * once the extractor is fixed — nothing shortens a stored `retryAt`. The worker clears those, so a
 * yt-dlp upgrade takes effect at the next slot instead of up to a week later.
 */
export function shouldRequeueParkedFormatFailure(
  row: { status: string; error: string | null; retryAt: Date | null },
  now = Date.now(),
): boolean {
  if (row.status !== 'FAILED' || !isTransientFormatFailure(row.error)) return false;
  return row.retryAt !== null && row.retryAt.getTime() > now + 60 * 60 * 1000;
}

export async function downloadPending(
  drizzle: Drizzle,
  options: {
    configDir: string;
    mediaRoot: string;
    limit: number;
    service?: YoutubeDownloadService;
    /** Alert hook so a failed download is never silent (scheduled job supplies the dispatcher). */
    onFailure?: (failure: { title: string; error: string }) => void;
  },
): Promise<DownloadReceipt> {
  const service = options.service ?? new YoutubeDownloadService({ root: options.mediaRoot });
  // Crash recovery: a download claimed by a process that died leaves the row DOWNLOADING forever,
  // and nothing retries it. Anything claimed longer than 30 minutes ago goes back to PENDING; the
  // scheduler runs every 20 minutes so a live job never loses its own claim.
  await drizzle.update(schema.youtubeVideos)
    .set({ status: 'PENDING' })
    .where(and(
      eq(schema.youtubeVideos.status, 'DOWNLOADING'),
      sql`${schema.youtubeVideos.lastSeenAt} < strftime('%s','now','-30 minutes')`,
    ));

  // Queue rows whose subscription was deleted can never be wanted again: they sat on the weekly
  // retry ladder for ever and the worker kept attempting them ahead of fresh episodes (measured
  // 2026-11-24: 77 such rows, the visible queue head unchanged for days).
  await drizzle.update(schema.youtubeVideos)
    .set({ status: 'DELETED', error: 'source-removed: subscription no longer exists' })
    .where(and(
      eq(schema.youtubeVideos.source, 'SUBSCRIPTION'),
      isNull(schema.youtubeVideos.subscriptionId),
      inArray(schema.youtubeVideos.status, ['PENDING', 'FAILED']),
    ));

  // Format flakes parked on the week-long ladder by the old route policy: the extractor fix (a
  // yt-dlp upgrade) is already installed, so return them to the queue instead of waiting days.
  const parkedFormat = await drizzle
    .select({
      id: schema.youtubeVideos.id,
      status: schema.youtubeVideos.status,
      error: schema.youtubeVideos.error,
      retryAt: schema.youtubeVideos.retryAt,
    })
    .from(schema.youtubeVideos)
    .where(and(
      eq(schema.youtubeVideos.status, 'FAILED'),
      gt(schema.youtubeVideos.retryAt, new Date(Date.now() + 60 * 60 * 1000)),
    ));
  let requeuedFormat = 0;
  for (const row of parkedFormat as Array<{ id: number; status: string; error: string | null; retryAt: Date | null }>) {
    if (!shouldRequeueParkedFormatFailure(row)) continue;
    await drizzle
      .update(schema.youtubeVideos)
      .set({ status: 'PENDING', attempts: 0, retryAt: null, error: null })
      .where(eq(schema.youtubeVideos.id, row.id));
    requeuedFormat += 1;
  }
  if (requeuedFormat > 0) console.log(`YouTube download: requeued ${requeuedFormat} parked format failure(s)`);

  // One-time recovery of bot-check failures recorded before the cookie fix: their command line has
  // no --cookies-from-browser, so retrying them is the only way to know whether the fix works.
  const legacyFailures = await drizzle
    .select({ id: schema.youtubeVideos.id, error: schema.youtubeVideos.error })
    .from(schema.youtubeVideos)
    .where(eq(schema.youtubeVideos.status, 'FAILED'));
  let requeued = 0;
  for (const row of legacyFailures as Array<{ id: number; error: string | null }>) {
    if (!shouldRequeueLegacyBotFailure(row.error)) continue;
    await drizzle
      .update(schema.youtubeVideos)
      .set({ status: 'PENDING' })
      .where(eq(schema.youtubeVideos.id, row.id));
    requeued += 1;
  }
  if (requeued > 0) console.log(`YouTube download: requeued ${requeued} legacy bot-check failure(s)`);

  const pending = await drizzle
    .select({
      id: schema.youtubeVideos.id,
      videoId: schema.youtubeVideos.videoId,
      title: schema.youtubeVideos.title,
      channel: schema.youtubeVideos.channel,
    })
    .from(schema.youtubeVideos)
    .where(or(
      eq(schema.youtubeVideos.status, 'PENDING'),
      and(
        eq(schema.youtubeVideos.status, 'FAILED'),
        // No attempt cap: after three failures the row sits on a weekly retry (see retryDelayMs), so a
        // bot-check that clears when cookies refresh is retried instead of abandoned forever.
        or(isNull(schema.youtubeVideos.retryAt), lte(schema.youtubeVideos.retryAt, new Date())),
      ),
    ))
    // Fresh episodes first (newest of them first — retention keeps the newest, so a stalled
    // backlog must never starve them), then the retries whose backoff has elapsed.
    .orderBy(
      sql`CASE WHEN ${schema.youtubeVideos.status} = 'PENDING' THEN 0 ELSE 1 END`,
      desc(schema.youtubeVideos.added),
    )
    .limit(Math.max(1, options.limit));

  let outcome: DownloadResult = { attempted: 0, downloaded: 0, failed: [] };
  if (pending.length > 0) {
    outcome = await service.run(options.limit, pending, {
      claim: async (id) => {
        await drizzle.update(schema.youtubeVideos)
          .set({ status: 'DOWNLOADING', lastSeenAt: new Date() })
          .where(eq(schema.youtubeVideos.id, id));
      },
      markAvailable: async (id, result) => {
        await drizzle.update(schema.youtubeVideos).set({
          status: 'AVAILABLE',
          path: result.path,
          thumbPath: result.thumbPath,
          durationSeconds: result.durationSeconds ?? undefined,
          channel: result.channel ?? undefined,
          // Required by the podcast axis (today / newest-first / age retention);
          // the info sidecar is the only place the date exists.
          publishedAt: result.publishedAt ?? undefined,
          error: null,
          lastSeenAt: new Date(),
        }).where(eq(schema.youtubeVideos.id, id));
      },
      markFailed: async (id, error) => {
        const current = (await drizzle
          .select({ attempts: schema.youtubeVideos.attempts })
          .from(schema.youtubeVideos)
          .where(eq(schema.youtubeVideos.id, id))
          .limit(1))[0] as { attempts?: number } | undefined;
        const attempts = (current?.attempts ?? 0) + 1;
        const retryAt = downloadFailureRetryAt(error, attempts);
        await drizzle.update(schema.youtubeVideos)
          .set({ status: 'FAILED', error, attempts, retryAt })
          .where(eq(schema.youtubeVideos.id, id));
      },
    });
  }

  for (const failure of outcome.failed) {
    const title = pending.find((video: { id: number; title: string }) => video.id === failure.id)?.title
      ?? `video ${failure.id}`;
    try {
      options.onFailure?.({ title, error: failure.error });
    } catch {
      // An alerting failure must not fail the job; the receipt below still records the error.
    }
  }

  const receipt: DownloadReceipt = {
    at: new Date().toISOString(),
    attempted: outcome.attempted,
    downloaded: outcome.downloaded,
    failed: outcome.failed,
  };
  await fsp.appendFile(pathPosix.join(options.configDir, 'youtube-download-receipts.jsonl'), `${JSON.stringify(receipt)}\n`);
  return receipt;
}
