import { execFile } from 'node:child_process';
import fs from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';

/**
 * YouTube download job (track feature_youtube_library_20261107, Phase 2).
 *
 * Downloads PENDING rows with maintained tooling (`yt-dlp`), never scraping: video + info json +
 * thumbnail into the YouTube root, `PENDING -> DOWNLOADING -> AVAILABLE|FAILED`, with the tool's
 * exact error stored on failure. Partial downloads are removed so a failed run cannot leave a
 * truncated file that later looks playable.
 */

const execFileAsync = promisify(execFile);

export interface DownloadableVideo {
  id: number;
  videoId: string;
  title: string;
  channel: string | null;
}

export interface DownloadStore {
  claim(id: number): Promise<void>;
  markAvailable(id: number, result: { path: string; thumbPath: string | null; durationSeconds: number | null; channel?: string | null; publishedAt?: Date | null }): Promise<void>;
  markFailed(id: number, error: string): Promise<void>;
}

export interface DownloadResult {
  attempted: number;
  downloaded: number;
  failed: Array<{ id: number; videoId: string; error: string }>;
}

import { publishedAtFromInfo } from './YoutubeDates';
import { lowPriorityCommand } from './LowPriorityCommand';


export interface MediaProbe {
  videoCodec: string | null;
  height: number | null;
  fps: number | null;
  audioCodec: string | null;
}

/**
 * A downloaded YouTube stream is often already TV-compatible video (H.264, <=1080p, <=30 fps) with
 * only Opus audio in an mkv. Re-encoding that video costs ~1x realtime on this CPU (benchmark
 * 2026-11-09: 60 s in 64 s), so the whole backlog would take days; copying the video and only
 * re-encoding audio to AAC takes seconds. Anything else (VP9/AV1, >30 fps) still needs the
 * transcode profile.
 */
export function canRemuxToTv(probe: MediaProbe | null): boolean {
  if (!probe) return false;
  if (probe.videoCodec !== 'h264') return false;
  if (probe.height !== null && probe.height > 1080) return false;
  if (probe.fps !== null && probe.fps > 31) return false;
  return true;
}

/** yt-dlp's own timeout when the caller does not pass `timeoutMs`. */
export const DOWNLOAD_TIMEOUT_MS = 600_000;

/** True when the yt-dlp child was killed by its timeout (not a tool-side error). */
export function isDownloadTimeout(error: unknown): boolean {
  if (typeof error !== 'object' || error === null) return false;
  const record = error as { killed?: unknown; signal?: unknown; code?: unknown; message?: unknown };
  if (record.killed === true) return true;
  if (typeof record.signal === 'string' && record.signal.length > 0) return true;
  if (record.code === 'ETIMEDOUT') return true;
  const message = typeof record.message === 'string' ? record.message : String(record.message ?? '');
  return /timed out|timeout/i.test(message) && /Command failed|yt-dlp/i.test(message);
}

/**
 * The stored failure must name the cause: a bare `Command failed: <the whole command line>` told the
 * operator nothing (measured 2026-12-08 on rows 1117/1110/1111 — 417 chars of command, no reason).
 */
export function describeDownloadError(
  error: unknown,
  options: { timedOut: boolean; timeoutMs: number },
): string {
  const base = error instanceof Error ? error.message : String(error);
  if (options.timedOut) {
    return `yt-dlp timed out after ${Math.round(options.timeoutMs / 1000)}s; `
      + 'partial transfer kept so the next attempt resumes';
  }
  const stderr = typeof (error as { stderr?: unknown })?.stderr === 'string'
    ? ((error as { stderr: string }).stderr).trim().split('\n').filter(Boolean).slice(-3).join(' | ')
    : '';
  return stderr.length > 0 && !base.includes(stderr) ? `${base} :: ${stderr.slice(-400)}` : base;
}

export interface DownloadOptions {
  root: string;
  ytDlpPath?: string;
  ffmpegPath?: string;
  timeoutMs?: number;
  maxHeight?: number;
  /** Pause between fallback attempts; tests pass 0 to stay instant. */
  retryPauseMs?: number;
  run?: (args: string[]) => Promise<void>;
  runFfmpeg?: (args: string[], timeoutMs?: number) => Promise<void>;
  /** ffprobe wrapper, injectable for tests. */
  probe?: (filePath: string) => Promise<MediaProbe | null>;
  fsOps?: {
    mkdir(dir: string, options?: { recursive?: boolean }): Promise<unknown>;
    readdir(dir: string): Promise<string[]>;
    unlink(file: string): Promise<void>;
    stat(file: string): Promise<{ size: number }>;
    readFile?(file: string, encoding: 'utf-8'): Promise<string>;
    rename(from: string, to: string): Promise<void>;
  };
}

/** Filename that is safe on a Linux filesystem and still identifies the video by id. */
/**
 * YouTube increasingly answers with "Sign in to confirm you're not a bot" for IPs it dislikes.
 * The maintained fix is a cookies file exported from a signed-in browser; both yt-dlp entry points
 * pass it through when the environment supplies one. Nothing is scraped or faked.
 */
export function youtubeAuthArgs(env: NodeJS.ProcessEnv = process.env): string[] {
  // yt-dlp solves YouTube's nsig/JS challenge with an external runtime. Without one it
  // reports every format as "Requested format is not available" - which is exactly how
  // six episodes failed for hours while the same URLs worked from a shell that passed
  // this flag (measured 2026-11-21). Node is always present on this host.
  const jsRuntime = env.YTDLP_JS_RUNTIME?.trim() || 'node';
  const withRuntime = (args: string[]): string[] =>
    jsRuntime.length > 0 ? [...args, '--js-runtimes', jsRuntime] : args;
  const cookiesFile = env.YTDLP_COOKIES_FILE?.trim();
  if (cookiesFile) return withRuntime(['--cookies', cookiesFile]);
  const fromBrowser = env.YTDLP_COOKIES_FROM_BROWSER?.trim();
  if (fromBrowser) {
    // Chrome on this host encrypts its cookie database with gnome-keyring (v11)
    // and writes no `os_crypt.encrypted_key` into Local State, so yt-dlp guesses
    // the BASICTEXT keyring, cannot decrypt anything ("no key found"), extracts a
    // lone cookie and gets the "Sign in to confirm you're not a bot" wall. Every
    // YouTube download failed that way for two days (measured 2026-11-19: five
    // consecutive cycles "attempted 1, downloaded 0, failed 1"; the same URL
    // extracts fine with `chrome+gnomekeyring`). The keyring can be overridden for
    // another desktop with YTDLP_COOKIES_KEYRING.
    const keyring = env.YTDLP_COOKIES_KEYRING?.trim();
    if (keyring) return withRuntime(['--cookies-from-browser', `${fromBrowser}+${keyring}`]);
    if (fromBrowser === 'chrome') return withRuntime(['--cookies-from-browser', 'chrome+gnomekeyring']);
    return withRuntime(['--cookies-from-browser', fromBrowser]);
  }
  // No cookies configured: the JS runtime is still required for formats.
  return withRuntime([]);
}

/**
 * Transcode profile by video length. Benchmark on this machine (60 s of 1080p source):
 * veryfast = 63.9 s, ultrafast = 35.5 s; no VAAPI/QSV encoder is available (2026-11-09), so a 3-hour
 * course at veryfast cannot finish inside the old fixed 30-minute ffmpeg timeout. Long videos get
 * ultrafast + 720p (still crisp on a 1080p TV) and a proportional timeout, so a whole course can
 * normalise instead of failing.
 */
export function transcodeProfile(durationSeconds: number | null): {
  preset: string;
  crf: string;
  scaleFilter: string | null;
  timeoutMs: number;
} {
  const duration = durationSeconds ?? 0;
  if (duration > 45 * 60) {
    return {
      preset: 'ultrafast',
      crf: '24',
      // 720p halves the pixels; combined with ultrafast this is ~2.5-3x faster than the old profile.
      scaleFilter: 'scale=-2:720',
      timeoutMs: Math.min(6 * 60 * 60 * 1000, Math.max(30 * 60 * 1000, duration * 1500)),
    };
  }
  // Short videos are dominated by encode time too (benchmark: veryfast 63.9 s vs ultrafast 35.5 s per
  // minute of 1080p), and the owner watches the result on a 1080p TV where crf 23 is visually fine.
  return {
    preset: 'ultrafast',
    crf: '23',
    scaleFilter: null,
    timeoutMs: Math.min(3 * 60 * 60 * 1000, Math.max(30 * 60 * 1000, duration * 1800)),
  };
}

export function targetName(video: DownloadableVideo): string {
  const safeTitle = video.title
    .replace(/[\\/:*?"<>|]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 120);
  return `${safeTitle} [${video.videoId}]`;
}

export class YoutubeDownloadService {
  private readonly options: DownloadOptions;
  private readonly runTool: (args: string[]) => Promise<void>;
  private readonly runFfmpeg: (args: string[], timeoutMs?: number) => Promise<void>;
  private readonly io: NonNullable<DownloadOptions['fsOps']>;
  private readonly probe: (filePath: string) => Promise<MediaProbe | null>;
  private readonly retryPauseMs: number;

  constructor(options: DownloadOptions) {
    this.options = options;
    this.retryPauseMs = options.retryPauseMs ?? 4000;
    this.runTool = options.run ?? (async (args) => {
      const ytDlp = lowPriorityCommand(
        options.ytDlpPath ?? process.env.YT_DLP_PATH ?? 'yt-dlp',
        args,
      );
      await execFileAsync(ytDlp.command, ytDlp.args, {
        timeout: options.timeoutMs ?? 600_000,
        maxBuffer: 16 * 1024 * 1024,
      });
    });
    this.runFfmpeg = options.runFfmpeg ?? (async (args, timeoutMs) => {
      const ffmpeg = lowPriorityCommand(
        options.ffmpegPath ?? process.env.FFMPEG_PATH ?? 'ffmpeg',
        args,
      );
      await execFileAsync(ffmpeg.command, ffmpeg.args, {
        timeout: timeoutMs ?? options.timeoutMs ?? 1_800_000,
        maxBuffer: 16 * 1024 * 1024,
      });
    });
    this.io = options.fsOps ?? fs;
    this.probe = options.probe ?? (async (filePath) => {
      try {
        const { stdout } = await execFileAsync(
          process.env.FFPROBE_PATH ?? 'ffprobe',
          ['-v', 'error', '-print_format', 'json', '-show_streams', filePath],
          { timeout: 30_000, maxBuffer: 4 * 1024 * 1024 },
        );
        const streams = (JSON.parse(stdout) as { streams?: Array<Record<string, unknown>> }).streams ?? [];
        const video = streams.find((stream) => stream.codec_type === 'video');
        const audio = streams.find((stream) => stream.codec_type === 'audio');
        const parseRate = (value: unknown): number | null => {
          if (typeof value !== 'string' || !value.includes('/')) return null;
          const [num, den] = value.split('/').map(Number);
          if (typeof num !== 'number' || typeof den !== 'number' || den === 0) return null;
          return num / den;
        };
        const fps = parseRate(video?.avg_frame_rate) ?? parseRate(video?.r_frame_rate);
        return {
          videoCodec: typeof video?.codec_name === 'string' ? video.codec_name : null,
          height: typeof video?.height === 'number' ? video.height : null,
          fps,
          audioCodec: typeof audio?.codec_name === 'string' ? audio.codec_name : null,
        };
      } catch {
        return null;
      }
    });
  }

  async downloadOne(video: DownloadableVideo, store: DownloadStore): Promise<{ ok: boolean; error?: string }> {
    const directory = path.join(this.options.root, (video.channel ?? 'Uncategorized').replace(/[\\/:*?"<>|]/g, ' ').trim());
    const base = path.join(directory, targetName(video));
    await this.io.mkdir(directory, { recursive: true });
    await store.claim(video.id);
    try {
      const maxHeight = this.options.maxHeight ?? 1080;
      const downloadArgs = (format: string): string[] => [
        ...youtubeAuthArgs(),
        '--no-playlist',
        '--no-warnings',
        // An interrupted transfer must resume: long episodes on a slow link do not fit in one
        // timeout, and restarting them from zero is why they never completed (owner report 2026-12-08).
        '--continue',
        '-f', format,
        '--write-info-json',
        '--write-thumbnail',
        '--convert-thumbnails', 'jpg',
        '-o', `${base}.%(ext)s`,
        `https://www.youtube.com/watch?v=${video.videoId}`,
      ];
      // The TV is a 32-bit Amlogic box: AV1 video and Opus audio are not decodable there. Require
      // H.264 video, but take ANY audio: our ffmpeg step re-encodes audio to AAC anyway, and YouTube
      // increasingly offers only opus audio (a strict mp4a filter made whole videos fail with
      // "Requested format is not available", 2026-11-08). Never fall back to AV1.
      const preferred = `bv*[height<=${maxHeight}][vcodec^=avc1]+ba`
        + `/b[height<=${maxHeight}][vcodec^=avc1]`
        + `/b[height<=${maxHeight}]`;
      // YouTube's SABR-only experiment intermittently hides the DASH formats a
      // selector asks for: measured 2026-11-19 on an 11-hour course video, where
      // the exact preferred selector failed with "Requested format is not
      // available" while the same selector resolved `299+251` minutes later. Retry
      // once with a selector that still refuses AV1 but tolerates any container and
      // height, so a flaky format list does not turn into a FAILED row and a week
      // of retry backoff.
      const tolerant = `bv*[vcodec!*=av01]+ba/b[vcodec!*=av01]/bv*+ba/b`;
      let downloaded = false;
      try {
        await this.runTool(downloadArgs(preferred));
        downloaded = true;
      } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        // A non-format failure (e.g. "The page needs to be reloaded") still deserves the
        // fallback chain: it is a different client profile, hence a different draw.
        if (!message.includes('Requested format is not available')
            && !message.includes('The page needs to be reloaded')) throw error;
        let lastError: unknown = error;
        // Tentative selector first, then client profiles: YouTube's SABR experiment
        // hides formats per request and which client set sees them changes between
        // requests (measured 2026-11-21: the same web,android command succeeded, then
        // failed minutes later). The last error is re-thrown if every profile fails.
        const candidates: Array<{ format: string; extractorArgs?: string }> = [
          { format: tolerant },
          // `formats=missing_pot` is the direct answer to the SABR experiment: it accepts
          // formats that have no PO token, and measured 2026-11-21 it returned 1080p
          // (399+251) on an episode where every client profile offered only 360p.
          { format: 'bv*[height<=1080]+ba/b[height<=1080]', extractorArgs: 'youtube:formats=missing_pot' },
          { format: 'bv*+ba/b', extractorArgs: 'youtube:player_client=web,android' },
          { format: 'bv*+ba/b', extractorArgs: 'youtube:player_client=mweb' },
          { format: 'bv*+ba/b', extractorArgs: 'youtube:player_client=tv,web' },
          // Embedded playback still exposes merged 1080p when the SABR experiment hides
          // everything else (measured 2026-11-21: format 96 at 1080p avc1).
          { format: 'bv*+ba/b', extractorArgs: 'youtube:player_client=web_embedded' },
        ];
        for (const candidate of candidates) {
          // Space the attempts: six yt-dlp invocations back-to-back against the same
          // cookie jar look like bursts to YouTube and come back as format errors, then
          // the same profiles work seconds later (measured 2026-11-21).
          await new Promise((resolve) => setTimeout(resolve, this.retryPauseMs));
          try {
            const args = downloadArgs(candidate.format);
            if (candidate.extractorArgs) args.push('--extractor-args', candidate.extractorArgs);
            await this.runTool(args);
            downloaded = true;
            break;
          } catch (candidateError) {
            // Keep walking: the failures seen in practice are request-scoped ("Requested
            // format is not available", "The page needs to be reloaded"), so a different
            // client profile is a different draw. Only the last error escapes.
            lastError = candidateError;
          }
        }
        if (!downloaded) throw lastError;
      }
      if (!downloaded) throw new Error('every download strategy failed');
    } catch (error) {
      // A timeout means the transfer is simply not finished: keep the `.part` files so the next
      // attempt resumes where this one stopped. Any other failure cleans up, as before.
      const timedOut = isDownloadTimeout(error);
      if (!timedOut) await this.cleanupPartial(directory, video.videoId);
      const message = describeDownloadError(error, {
        timedOut,
        timeoutMs: this.options.timeoutMs ?? DOWNLOAD_TIMEOUT_MS,
      });
      await store.markFailed(video.id, message);
      return { ok: false, error: message };
    }

    const files = await this.io.readdir(directory);
    // Any video container is acceptable: ffmpeg transcodes to mp4. H.264 can arrive merged into mkv
    // when the audio track is opus, which is exactly why a hard `.mp4` search failed downloads.
    const videoFile = files.find((name) => /\.(mp4|mkv|webm|mov)$/i.test(name)
      && !name.endsWith('.info.json') && name.includes(video.videoId));
    if (!videoFile) {
      const message = 'yt-dlp reported success but no video file was written';
      await this.cleanupPartial(directory, video.videoId);
      await store.markFailed(video.id, message);
      return { ok: false, error: message };
    }
    const thumbFile = files.find((name) => /\.(jpg|jpeg|webp|png)$/i.test(name) && name.includes(video.videoId));
    const fullPath = path.join(directory, videoFile);
    const stats = await this.io.stat(fullPath);
    // Metadata mapping: yt-dlp writes the sidecar info json; its duration is authoritative for the
    // library row (the flat-playlist figure is often missing).
    let durationSeconds: number | null = null;
    let infoChannel: string | null = null;
    let publishedAt: Date | null = null;
    const infoFile = files.find((name) => name.endsWith('.info.json') && name.includes(video.videoId));
    if (infoFile && typeof this.io.readFile === 'function') {
      try {
        const info = JSON.parse(await this.io.readFile(path.join(directory, infoFile), 'utf-8')) as {
          duration?: number;
          channel?: string;
          uploader?: string;
        };
        if (typeof info.duration === 'number' && Number.isFinite(info.duration)) {
          durationSeconds = Math.trunc(info.duration);
        }
        infoChannel = info.channel ?? info.uploader ?? null;
        // Publication date for the podcast axis: the listing never carries one, the
        // info sidecar always does (measured 2026-11-20: 629 rows had a null date).
        publishedAt = publishedAtFromInfo(info);
      } catch {
        // A corrupt sidecar must not fail the download; the row still gets path and thumbnail.
      }
    }
    // Device compatibility normalisation: YouTube serves 1080p60 H.264 High@4.2, which the TV plays
    // at ~2 fps (owner report, 2026-11-08), while 1080p24 High@4.1 movies play smoothly. Transcode to
    // the profile the box already handles: <=30 fps, level 4.0, AAC, faststart.
    const finalPath = path.join(directory, `${targetName(video)}.mp4`);
    // FFmpeg cannot read and write the same path: write a sibling temp file, then replace the source.
    const normalised = path.join(directory, `${targetName(video)}.tv.mp4`);
    const profile = transcodeProfile(durationSeconds);
    const videoFilters = profile.scaleFilter ? `fps=30,${profile.scaleFilter}` : 'fps=30';
    try {
      await this.runFfmpeg([
        '-y', '-i', fullPath,
        '-c:v', 'libx264', '-preset', profile.preset, '-crf', profile.crf,
        '-maxrate', '6M', '-bufsize', '12M',
        '-vf', videoFilters, '-profile:v', 'high', '-level', '4.0', '-pix_fmt', 'yuv420p',
        '-c:a', 'aac', '-b:a', '160k',
        '-movflags', '+faststart',
        normalised,
      ], profile.timeoutMs);
      await this.io.unlink(fullPath).catch(() => undefined);
      await this.io.rename(normalised, finalPath);
    } catch (error) {
      const message = error instanceof Error ? error.message : String(error);
      await store.markFailed(video.id, `transcode failed: ${message}`);
      return { ok: false, error: message };
    }
    // A transcode that carries no video stream means the source was audio-only (yt-dlp can hand
    // back a merged audio-only file when the video stream is unavailable): marking it AVAILABLE
    // serves the TV a blank picture instead of retrying (triage 2026-11-28, video 1069).
    const outputProbe = await this.probe(finalPath);
    if (!outputProbe?.videoCodec) {
      const message = 'transcode produced no video stream';
      await this.io.unlink(finalPath).catch(() => undefined);
      await store.markFailed(video.id, message);
      return { ok: false, error: message };
    }
    await store.markAvailable(video.id, {
      path: finalPath,
      thumbPath: thumbFile ? path.join(directory, thumbFile) : null,
      durationSeconds,
      channel: infoChannel,
      publishedAt,
    });
    return { ok: stats.size > 0 };
  }

  private async cleanupPartial(directory: string, videoId: string): Promise<void> {
    try {
      const files = await this.io.readdir(directory);
      for (const name of files) {
        if (name.includes(videoId) && (name.endsWith('.part') || name.endsWith('.ytdl') || name.endsWith('.temp'))) {
          await this.io.unlink(path.join(directory, name));
        }
      }
    } catch {
      // Best effort: the row is already marked FAILED and the next run retries.
    }
  }

  async run(limit: number, videos: readonly DownloadableVideo[], store: DownloadStore): Promise<DownloadResult> {
    const batch = videos.slice(0, Math.max(1, limit));
    const result: DownloadResult = { attempted: batch.length, downloaded: 0, failed: [] };
    for (const video of batch) {
      const outcome = await this.downloadOne(video, store);
      if (outcome.ok) result.downloaded += 1;
      else result.failed.push({ id: video.id, videoId: video.videoId, error: outcome.error ?? 'unknown error' });
    }
    return result;
  }
}
