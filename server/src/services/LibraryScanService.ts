import fs from 'node:fs/promises';
import path from 'node:path';
import type { DatabaseClient } from '../db/drizzleClient';
export interface ScanSummary {
  moviesAdded: number;
  moviesMissing: number;
  /**
   * Episode files on disk that no database row points at. The scanner cannot
   * create them (it has no metadata provider), so this is a *discovery* count —
   * `tv-folder-import` imports them. It used to be named `tvEpisodesAdded`,
   * which claimed work the scan never did.
   */
  tvEpisodesAdded: number;
  /** Episode files on disk not registered to any episode row. */
  tvEpisodesUnregistered?: number;
  tvEpisodesMissing: number;
  subtitleFilesDetected: number;
  durationMs: number;
}

const VIDEO_EXTENSIONS = new Set(['.mkv', '.mp4', '.avi', '.ts', '.m4v']);
/**
 * Yields to the event loop, not just the microtask queue.
 *
 * `await` on a synchronous better-sqlite3 call only queues a microtask, so a loop
 * of thousands of `await`s never lets timers or HTTP callbacks run: the scan
 * blocked the loop for minutes and node-cron logged "missed execution" while the
 * TV waited (measured 2026-11-20: 5-30 s stalls clustered right after a
 * post-import scan, with one 170 s freeze).
 */
function yieldToLoop(): Promise<void> {
  return new Promise((resolve) => setImmediate(resolve));
}

const SUBTITLE_EXTENSIONS = new Set(['.srt', '.ass', '.sub', '.vtt']);
const SIDECAR_SUBTITLE_EXTENSIONS = new Set(['.srt', '.ass', '.vtt']);

/**
 * Sidecar filename token → ISO 639-2 language code. The Flutter client picks
 * Chinese Simplified subtitles by matching `zho`, `chi`, or `zh-Hans`
 * prefixes, and English audio by `eng`, so scan-created track rows must use
 * these codes (not the 2-letter codes the manual subtitle UI stores).
 */
const SIDECAR_LANGUAGE_TOKEN_MAP = new Map<string, string>([
  ['en', 'eng'],
  ['eng', 'eng'],
  ['english', 'eng'],
  ['zh', 'zho'],
  ['zho', 'zho'],
  ['chs', 'zho'],
  ['sc', 'zho'],
  ['cn', 'zho'],
  ['chi', 'chi'],
  ['cht', 'chi'],
  ['tc', 'chi'],
  ['ja', 'jpn'],
  ['jpn', 'jpn'],
  ['japanese', 'jpn'],
  ['th', 'tha'],
  ['tha', 'tha'],
  ['thai', 'tha'],
]);

async function walkDir(dir: string, budget: { visited: number } = { visited: 0 }): Promise<string[]> {
  const results: string[] = [];
  let entries: { name: string }[];
  try {
    entries = await fs.readdir(dir, { withFileTypes: true });
  } catch {
    return results;
  }
  for (const entry of entries) {
    budget.visited += 1;
    // The library tree is ~17k directories / 90k files; an unyielded walk held the
    // event loop for seconds (measured 5.4 s at 23:30 on 2026-11-20, one of the
    // stalls the TV can feel). Let timers and requests run between chunks.
    if (budget.visited % 250 === 0) await yieldToLoop();
    const full = path.join(dir, entry.name);
    if ((entry as any).isDirectory()) {
      results.push(...await walkDir(full, budget));
    } else {
      results.push(full);
    }
  }
  return results;
}

/**
 * Fraction of known paths that may disappear before the scan refuses to mark
 * anything missing.
 *
 * The media lives on a USB drive that spins down, and `pathExists` failing for
 * a sleeping or unmounted mount would otherwise null out every row in the
 * library — a silent, catastrophic "hands-off" failure. Above this ratio the
 * scan assumes the mount is at fault, changes nothing, and reports it.
 */
const MAX_MISSING_RATIO = 0.5;
const MIN_ROWS_FOR_RATIO_GUARD = 10;

/**
 * Concurrency for filesystem existence probes.
 *
 * The probes run against a USB drive; serially they dominated the scan (883 s
 * for ~3,000 paths on 2026-11-08). A small pool keeps the drive busy without
 * queueing hundreds of outstanding ioctls.
 */
const PROBE_CONCURRENCY = 16;

async function mapWithConcurrency<T, R>(
  items: readonly T[],
  concurrency: number,
  fn: (item: T) => Promise<R>,
): Promise<R[]> {
  const results = new Array<R>(items.length);
  let next = 0;
  const workers = Array.from({ length: Math.min(concurrency, items.length) }, async () => {
    while (next < items.length) {
      const index = next++;
      results[index] = await fn(items[index]!);
    }
  });
  await Promise.all(workers);
  return results;
}

export interface ScanAllOptions {
  /** Checked between items; when true the pass stops early (playback started mid-scan). */
  shouldPause?: () => boolean | Promise<boolean>;
}

export class LibraryScanService {
  /** Rotating cursor for registerPendingSidecars so every variant is revisited in turn. */
  private sidecarCursorId: number | null = null;
  constructor(private readonly prisma: DatabaseClient) {}

  /**
   * A root that yields no files at all is not scanned.
   *
   * An unreadable root (unmounted USB drive, permission error) and a genuinely
   * empty root look identical to `walkDir`, and nulling thousands of rows
   * because the drive spun down is a far worse failure than skipping one scan.
   */
  private static rootHasNoFiles(allFiles: string[]): boolean {
    return allFiles.length === 0;
  }

  async scanAll(
    settings: { movieRootFolder: string; tvRootFolder: string },
    options: ScanAllOptions = {},
  ): Promise<ScanSummary> {
    const start = Date.now();
    this.directoryCache = new Map();
    let moviesAdded = 0;
    let moviesMissing = 0;
    let tvEpisodesAdded = 0;
    let tvEpisodesMissing = 0;
    let subtitleFilesDetected = 0;
    // Owner triage 2026-12-20 19:03: a 10-minute post-import scan kept stalling the event loop
    // while the owner pressed Play; the stream and subtitle open failed. The scan now stops
    // mid-pass as soon as a playback session is progressing (see the folder-import job).
    const shouldPause = options.shouldPause;
    const paused = async (): Promise<boolean> => (shouldPause ? await shouldPause() : false);
    const partial = (): ScanSummary => ({
      moviesAdded,
      moviesMissing,
      tvEpisodesAdded,
      tvEpisodesMissing,
      subtitleFilesDetected,
      durationMs: Date.now() - start,
      tvEpisodesUnregistered,
    });
    let tvEpisodesUnregistered = 0;

    if (settings.movieRootFolder) {
      const r = await this.scanMovies(settings.movieRootFolder, shouldPause);
      moviesAdded += r.added;
      moviesMissing += r.missing;
      subtitleFilesDetected += r.subtitles;
      if (await paused()) {
        console.log('Library scan paused for an active playback session (after movies).');
        return partial();
      }
    }

    if (settings.tvRootFolder) {
      const r = await this.scanEpisodes(settings.tvRootFolder, shouldPause);
      tvEpisodesAdded += r.added;
      tvEpisodesMissing += r.missing;
      subtitleFilesDetected += r.subtitles;
      tvEpisodesUnregistered = r.unregistered;
      if (await paused()) {
        console.log('Library scan paused for an active playback session (after TV).');
        return partial();
      }
    }

    console.log(
      `Library scan finished in ${Date.now() - start} ms: movies +${moviesAdded} -${moviesMissing}, `
      + `episodes +${tvEpisodesAdded} -${tvEpisodesMissing}, unregistered files ${tvEpisodesUnregistered}, `
      + `subtitles seen ${subtitleFilesDetected}.`,
    );

    return {
      moviesAdded,
      moviesMissing,
      tvEpisodesAdded,
      tvEpisodesMissing,
      subtitleFilesDetected,
      durationMs: Date.now() - start,
      tvEpisodesUnregistered,
    };
  }

  /**
   * Directory listing cache for one scan pass.
   *
   * `ensureSidecarSubtitleTracks` needs the directory of every episode, and a
   * season folder holds ~24 episodes — without this cache the scan read the same
   * directory ~24 times (thousands of readdirs on a USB drive, the bulk of the
   * 883 s runtime measured on 2026-11-08).
   */
  private directoryCache = new Map<string, Promise<string[]>>();

  private async readDirectoryCached(directory: string): Promise<string[]> {
    const cached = this.directoryCache.get(directory);
    if (cached) return cached;
    const pending = (async () => {
      try {
        const rawEntries = await fs.readdir(directory);
        return (rawEntries as Array<string | { name: string }>).map(entry =>
          typeof entry === 'string' ? entry : entry.name);
      } catch {
        return [];
      }
    })();
    this.directoryCache.set(directory, pending);
    return pending;
  }

  private async scanMovies(
    rootPath: string,
    shouldPause?: () => boolean | Promise<boolean>,
  ): Promise<{ added: number; missing: number; subtitles: number }> {
    let added = 0;
    let missing = 0;
    let subtitles = 0;
    if (shouldPause && await shouldPause()) return { added, missing, subtitles };

    // Find all movies in DB
    const movies: Array<{ id: number; path: string | null; title: string; year: number }> =
      await (this.prisma as any).movie.findMany({ select: { id: true, path: true, title: true, year: true } });

    // Build a set of paths on disk
    const allFiles = await walkDir(rootPath);
    if (LibraryScanService.rootHasNoFiles(allFiles)) {
      console.warn(
        `Library scan skipped the movie root '${rootPath}': no files were readable `
        + '(drive asleep or unmounted?). Nothing was marked missing.',
      );
      return { added, missing, subtitles };
    }
    const videoFilesOnDisk = new Set(allFiles.filter(f => VIDEO_EXTENSIONS.has(path.extname(f).toLowerCase())));
    subtitles += allFiles.filter(f => SUBTITLE_EXTENSIONS.has(path.extname(f).toLowerCase())).length;

    const existingVariantPaths = await this.existingVariantPaths('MOVIE');

    // Check DB records against disk, but never unlink a whole library because
    // the mount went away.
    const linkedMovies = movies.filter(movie => movie.path);
    const movieExists = await this.probePaths(linkedMovies.map(movie => movie.path!));
    const missingProbe = movieExists.filter(exists => !exists).length;
    const guardTripped = linkedMovies.length >= MIN_ROWS_FOR_RATIO_GUARD
      && missingProbe / linkedMovies.length > MAX_MISSING_RATIO;
    if (guardTripped) {
      console.warn(
        `Library scan refused to mark ${missingProbe}/${linkedMovies.length} movies missing `
        + `(over ${Math.round(MAX_MISSING_RATIO * 100)}%): the movie root looks unmounted.`,
      );
    }

    const movieExistsByPath = new Map<string, boolean>();
    linkedMovies.forEach((movie, index) => { movieExistsByPath.set(movie.path!, movieExists[index]!); });

    let movieIndex = 0;
    for (const movie of movies) {
      if (++movieIndex % 50 === 0) {
        await yieldToLoop();
        if (shouldPause && await shouldPause()) return { added, missing, subtitles };
      }
      if (!movie.path) continue;
      const exists = movieExistsByPath.get(movie.path) ?? await this.pathExists(movie.path);
      if (!exists) {
        if (guardTripped) continue;
        // Mark movie path as null (missing) only if it was previously set
        await (this.prisma as any).movie.update({ where: { id: movie.id }, data: { path: null } });
        missing++;
      } else if (existingVariantPaths.has(movie.path)) {
        // Sidecars added after the variant was created (a subtitle placed
        // later) were never registered: ensureVariant only ran on creation, so
        // the client kept showing "no subtitles" for a file that had them.
        const variants = await (this.prisma as any).mediaFileVariant.findMany({
          where: { mediaType: 'MOVIE', path: movie.path },
          select: { id: true },
        }) as Array<{ id: number }>;
        for (const variant of variants) {
          await this.registerSidecarSubtitleTracks(Number(variant.id), movie.path);
        }
      } else if (!existingVariantPaths.has(movie.path)) {
        // The file is linked but has no MediaFileVariant row (scan or manual
        // import linked the path without one); playback resolves through
        // variants, so heal it. Rows that already have one are skipped: each
        // upsert costs ~115 ms on this USB-backed database.
        await this.ensureVariant('MOVIE', movie.id, movie.path);
      }
    }

    // Check disk files without DB records - find any video file that matches a movie by title+year
    const dbPaths = new Set(movies.filter(m => m.path).map(m => m.path!));
    let movieDiskIndex = 0;
    for (const videoFile of videoFilesOnDisk) {
      if (++movieDiskIndex % 100 === 0) {
        await yieldToLoop();
        if (shouldPause && await shouldPause()) return { added, missing, subtitles };
      }
      if (dbPaths.has(videoFile)) continue;
      // Try to match by filename
      const filename = path.basename(videoFile).toLowerCase();
      for (const movie of movies) {
        if (movie.path) continue; // already has a path
        const cleanTitle = movie.title.toLowerCase().replace(/[^a-z0-9]/g, '');
        const cleanFilename = filename.replace(/[^a-z0-9]/g, '');
        if (cleanFilename.includes(cleanTitle) && cleanFilename.includes(String(movie.year))) {
          await (this.prisma as any).movie.update({ where: { id: movie.id }, data: { path: videoFile } });
          await this.ensureVariant('MOVIE', movie.id, videoFile);
          added++;
          break;
        }
      }
    }

    return { added, missing, subtitles };
  }

  private async scanEpisodes(
    rootPath: string,
    shouldPause?: () => boolean | Promise<boolean>,
  ): Promise<{ added: number; missing: number; subtitles: number; unregistered: number }> {
    let added = 0;
    let missing = 0;
    let subtitles = 0;
    if (shouldPause && await shouldPause()) return { added, missing, subtitles, unregistered: 0 };

    const allFiles = await walkDir(rootPath);
    if (LibraryScanService.rootHasNoFiles(allFiles)) {
      console.warn(
        `Library scan skipped the TV root '${rootPath}': no files were readable `
        + '(drive asleep or unmounted?). Nothing was marked missing.',
      );
      return { added, missing, subtitles, unregistered: 0 };
    }
    const videoFilesOnDisk = new Set(allFiles.filter(f => VIDEO_EXTENSIONS.has(path.extname(f).toLowerCase())));
    subtitles += allFiles.filter(f => SUBTITLE_EXTENSIONS.has(path.extname(f).toLowerCase())).length;

    // Check DB episodes against disk
    const episodes: Array<{ id: number; path: string | null }> =
      await (this.prisma as any).episode.findMany({ select: { id: true, path: true } });

    const episodeVariantPaths = await this.existingVariantPaths('EPISODE');
    const linkedEpisodes = episodes.filter(ep => ep.path);
    const episodeExists = await this.probePaths(linkedEpisodes.map(ep => ep.path!));
    const missingEpisodeProbe = episodeExists.filter(exists => !exists).length;
    const episodeGuardTripped = linkedEpisodes.length >= MIN_ROWS_FOR_RATIO_GUARD
      && missingEpisodeProbe / linkedEpisodes.length > MAX_MISSING_RATIO;
    if (episodeGuardTripped) {
      console.warn(
        `Library scan refused to mark ${missingEpisodeProbe}/${linkedEpisodes.length} episodes missing `
        + `(over ${Math.round(MAX_MISSING_RATIO * 100)}%): the TV root looks unmounted.`,
      );
    }

    const episodeExistsByPath = new Map<string, boolean>();
    linkedEpisodes.forEach((ep, index) => { episodeExistsByPath.set(ep.path!, episodeExists[index]!); });

    // Variants know the real file even when the episode row lost its path (the
    // scan nulls a path when the file it recorded disappears; the file may still
    // be there under the variant's path). Index them so a null-path episode can
    // be restored instead of being skipped forever - Monarch S2 lost six episode
    // paths exactly this way on 2026-11-18.
    const episodeVariants: Array<{ id: number; episodeId: number | null; path: string }> =
      await (this.prisma as any).mediaFileVariant.findMany({
        where: { mediaType: 'EPISODE' },
        select: { id: true, episodeId: true, path: true },
      });
    const variantsByEpisode = new Map<number, Array<{ id: number; path: string }>>();
    for (const variant of episodeVariants) {
      if (variant.episodeId == null) continue;
      const list = variantsByEpisode.get(Number(variant.episodeId)) ?? [];
      list.push({ id: Number(variant.id), path: variant.path });
      variantsByEpisode.set(Number(variant.episodeId), list);
    }

    let episodeIndex = 0;
    for (const ep of episodes) {
      if (++episodeIndex % 50 === 0) {
        await yieldToLoop();
        if (shouldPause && await shouldPause()) return { added, missing, subtitles, unregistered: 0 };
      }
      if (!ep.path) {
        const variants = variantsByEpisode.get(Number(ep.id)) ?? [];
        for (const variant of variants) {
          if (!(await this.pathExists(variant.path))) continue;
          await (this.prisma as any).episode.update({
            where: { id: ep.id },
            data: { path: variant.path },
          });
          await this.registerSidecarSubtitleTracks(variant.id, variant.path);
          break;
        }
        continue;
      }
      const exists = episodeExistsByPath.get(ep.path) ?? await this.pathExists(ep.path);
      if (!exists) {
        if (episodeGuardTripped) continue;
        await (this.prisma as any).episode.update({ where: { id: ep.id }, data: { path: null } });
        missing++;
      } else if (episodeVariantPaths.has(ep.path)) {
        const variants = await (this.prisma as any).mediaFileVariant.findMany({
          where: { mediaType: 'EPISODE', path: ep.path },
          select: { id: true },
        }) as Array<{ id: number }>;
        for (const variant of variants) {
          await this.registerSidecarSubtitleTracks(Number(variant.id), ep.path);
        }
      } else {
        await this.ensureVariant('EPISODE', ep.id, ep.path);
      }
    }

    // Find videos on disk with no matching DB path.
    //
    // This only *counts* them: matching a file to a series/season/episode needs
    // metadata (TVDB ids), which this service does not have. The `tv-folder-import`
    // task imports these folders through the metadata-backed import pipeline.
    const dbEpPaths = new Set(episodes.filter(e => e.path).map(e => e.path!));
    let unregistered = 0;
    let episodeDiskIndex = 0;
    for (const videoFile of videoFilesOnDisk) {
      if (++episodeDiskIndex % 100 === 0) {
        await yieldToLoop();
        if (shouldPause && await shouldPause()) return { added, missing, subtitles, unregistered };
      }
      if (!dbEpPaths.has(videoFile)) {
        unregistered++;
      }
    }
    added += unregistered;

    return { added, missing, subtitles, unregistered };
  }

  /**
   * Resolves a path that may be a directory into a video file inside it.
   *
   * Movie rows store the movie folder, not the file. Returning the actual
   * video keeps the variant inventory playable. Returns null when nothing
   * playable is found.
   */
  private async resolveVideoFileIn(candidate: string): Promise<string | null> {
    let entries: import('node:fs').Dirent[];
    try {
      entries = await fs.readdir(candidate, { withFileTypes: true });
    } catch {
      return null;
    }
    const videos = entries
      .filter(entry => entry.isFile() && VIDEO_EXTENSIONS.has(path.extname(entry.name).toLowerCase()))
      .map(entry => path.join(candidate, entry.name))
      .sort();
    if (videos.length === 0) return null;
    return videos[0]!;
  }

  /**
   * Creates or repoints the MediaFileVariant row for a linked file. Playback
   * resolves stream sources through variant rows, not the Movie/Episode.path
   * column, so every scan link must have one. Keyed on (mediaType, path) like
   * ImportManager's import-time upsert; re-running against a healthy library
   * is a no-op.
   */
  /** Variant paths that already exist, one query per media type. */
  private async existingVariantPaths(mediaType: 'MOVIE' | 'EPISODE'): Promise<Set<string>> {
    const rows = await (this.prisma as any).mediaFileVariant.findMany({
      where: { mediaType },
      select: { path: true },
    });
    return new Set(
      (rows as Array<{ path?: string | null }>)
        .map(row => row.path)
        .filter((value): value is string => Boolean(value)),
    );
  }

  private async ensureVariant(mediaType: 'MOVIE' | 'EPISODE', ownerId: number, filePath: string): Promise<void> {
    // Only a real video file may become a playable variant. `Movie.path` is
    // the movie FOLDER, and writing it here made every movie stream a
    // directory (HTTP 500) on 2026-11-07.
    if (!VIDEO_EXTENSIONS.has(path.extname(filePath).toLowerCase())) {
      const resolved = await this.resolveVideoFileIn(filePath);
      if (!resolved) return;
      filePath = resolved;
    }
    const ownerField = mediaType === 'MOVIE' ? 'movieId' : 'episodeId';
    const variant = await (this.prisma as any).mediaFileVariant.upsert({
      where: { mediaType_path: { mediaType, path: filePath } },
      create: { mediaType, [ownerField]: ownerId, path: filePath, fileSize: BigInt(0) },
      update: { [ownerField]: ownerId },
    });
    await this.registerSidecarSubtitleTracks(Number(variant.id), filePath);
  }

  /**
   * Registers EXTERNAL subtitle track rows for sidecar files next to the
   * linked video (`<base>.srt`, `<base>.zho.srt`, `<base>.eng.forced.srt`,
   * `<base>.chs.ass`, ...). The playback manifest reads these rows, so a
   * scanned library exposes its sidecars without any import. Existing rows
   * are kept: re-running a scan against a healthy library is a no-op.
   */
  /**
   * Registers sidecars that exist on disk for a variant.
   *
   * Returns how many track rows were created so schedulers can report it. Public
   * because the sidecar-registration pass (below) runs outside a full scan.
   */
  async registerSidecarSubtitleTracks(variantId: number, videoPath: string): Promise<number> {
    const directory = path.dirname(videoPath);
    const videoBaseName = path.basename(videoPath, path.extname(videoPath));

    // Tolerate Dirent-shaped entries (test mocks) as well as plain names.
    let registered = 0;
    let repaired = 0;
    const entries = await this.readDirectoryCached(directory);
    if (entries.length === 0) return 0;

    const escapedBase = videoBaseName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    const sidecarNamePattern = new RegExp(`^${escapedBase}(?:[._\\- ].+)?$`, 'i');
    // Never register working files as tracks: ffsubsync writes
    // `<sidecar>.sync.srt` while aligning and renames it over the sidecar when it
    // finishes (SubtitleSyncService), and `.orig`/`.bak` are operator backups.
    // Measured 2026-11-19: a `.zho.srt.sync.srt` artifact was registered as a
    // second Chinese track, which would dangle once ffsubsync renamed it.
    const isWorkingFile = (entry: string) =>
      /\.(sync|orig|bak)(\.(srt|ass|vtt|ssa))?$/i.test(entry)
      || /\.(sync|orig|bak)\./i.test(entry);
    const sidecars = entries.filter((entry) => {
      const extension = path.extname(entry).toLowerCase();
      if (!SIDECAR_SUBTITLE_EXTENSIONS.has(extension)) {
        return false;
      }
      if (isWorkingFile(entry)) {
        return false;
      }
      return sidecarNamePattern.test(path.basename(entry, extension));
    });
    if (sidecars.length === 0) {
      return 0;
    }

    const fullPaths = sidecars.map(entry => path.join(directory, entry));
    const existing = await (this.prisma as any).variantSubtitleTrack.findMany({
      where: { variantId, filePath: { in: fullPaths } },
      select: { id: true, filePath: true, languageCode: true },
    });
    const existingByPath = new Map(
      ((existing ?? []) as Array<{ id: number; filePath: string; languageCode: string | null }>)
        .map(track => [track.filePath, track]),
    );

    let sidecarIndex = 0;
    for (const entry of sidecars) {
      if (++sidecarIndex % 25 === 0) await yieldToLoop();
      const fullPath = path.join(directory, entry);
      const parsed = this.parseSidecarSubtitleName(videoBaseName, entry);
      const recorded = existingByPath.get(fullPath);
      if (recorded) {
        // Repair the language metadata written by older fetch/merge paths (e.g. plain `zh` for a
        // `.zho.srt` sidecar). The client auto-selects Chinese subtitles by language code, so a
        // wrong code makes an existing sidecar look like it never loads (owner report 2026-11-29:
        // American Dad S1).
        if (parsed.languageCode && recorded.languageCode !== parsed.languageCode) {
          await (this.prisma as any).variantSubtitleTrack.update({
            where: { id: recorded.id },
            data: { languageCode: parsed.languageCode, isForced: parsed.isForced, isHi: parsed.isHi },
          });
          repaired += 1;
        }
        continue;
      }
      const stats = await fs.stat(fullPath);
      const { languageCode, isForced, isHi } = parsed;
      await (this.prisma as any).variantSubtitleTrack.create({
        data: {
          variantId,
          source: 'EXTERNAL',
          streamIndex: null,
          languageCode,
          isForced,
          isHi,
          codec: path.extname(entry).slice(1).toLowerCase(),
          filePath: fullPath,
          fileSize: Number(stats.size),
        },
      });
      registered += 1;
    }
    return registered;
  }

  /**
   * Drops external track rows whose file no longer exists.
   *
   * ffsubsync renames `<sidecar>.sync.srt` over the sidecar when it finishes, and
   * an operator may move or rename a sidecar; the row then points at nothing and
   * the client offers a subtitle that cannot load. Only pruned when the video
   * itself still exists, so an unmounted library never looks like deleted subs.
   */
  private async pruneDanglingExternalTracks(variantId: number, videoPath: string): Promise<number> {
    let exists = true;
    try {
      await fs.access(videoPath);
    } catch {
      exists = false;
    }
    if (!exists) return 0;

    const tracks = await (this.prisma as any).variantSubtitleTrack.findMany({
      where: { variantId, source: 'EXTERNAL' },
      select: { id: true, filePath: true },
    }) as Array<{ id: number; filePath: string | null }>;

    let pruned = 0;
    for (const track of tracks) {
      if (!track.filePath) continue;
      try {
        await fs.access(track.filePath);
      } catch {
        await (this.prisma as any).variantSubtitleTrack.delete({ where: { id: track.id } });
        pruned += 1;
      }
    }
    return pruned;
  }

  /**
   * Registers sidecars that appeared after their variant was created, and drops
   * external track rows whose file is gone.
   *
   * The full library scan is nightly and heavy (247 s measured on 2026-11-19), so
   * an operator placing `<video>.zho.srt` had to wait until 02:00 for the client
   * to show 中英. This pass is batched: one query for the variants, one for their
   * external tracks, one cached readdir per directory — a whole-library sweep
   * costs a couple of seconds instead of one query per variant (the per-variant
   * version measured 46% CPU for six minutes and never finished its slot).
   */
  async registerPendingSidecars(limit = 5000): Promise<{ checked: number; registered: number; pruned: number }> {
    // A fresh listing every pass: the cache lives for one sweep, otherwise a
    // sidecar placed after the first read stays invisible until a restart. Measured
    // 2026-11-20: `.en.srt` renamed into The Running Man's folder was not registered
    // on the next sweep because the cached directory still showed the old name.
    this.directoryCache = new Map();
    const rows = await (this.prisma as any).mediaFileVariant.findMany({
      where: { path: { not: null } },
      select: { id: true, path: true },
      orderBy: { id: 'desc' },
      take: limit,
    }) as Array<{ id: number; path: string | null }>;
    if (rows.length === 0) return { checked: 0, registered: 0, pruned: 0 };

    const ids = rows.map((row) => Number(row.id));
    // Chunked on purpose: better-sqlite3 is synchronous, and one `variantId IN (…5000)`
    // query plus its row marshalling held the loop for ~2 s — the stall attribution added
    // on 2026-11-21 named `job 'subtitle-sidecar-register'` at 2261/1461/2037 ms while the
    // per-row loop was already yielding. 400-id chunks keep each statement small and let
    // the loop breathe between them.
    const tracksByVariant = new Map<number, Array<{ id: number; filePath: string | null; languageCode: string | null }>>();
    const CHUNK = 400;
    for (let start = 0; start < ids.length; start += CHUNK) {
      const slice = ids.slice(start, start + CHUNK);
      const trackRows = await (this.prisma as any).variantSubtitleTrack.findMany({
        where: { variantId: { in: slice }, source: 'EXTERNAL' },
        select: { id: true, variantId: true, filePath: true, languageCode: true },
      }) as Array<{ id: number; variantId: number; filePath: string | null; languageCode: string | null }>;
      for (const track of trackRows) {
        const bucket = tracksByVariant.get(Number(track.variantId)) ?? [];
        bucket.push({ id: Number(track.id), filePath: track.filePath, languageCode: track.languageCode });
        tracksByVariant.set(Number(track.variantId), bucket);
      }
      await new Promise((resolve) => setImmediate(resolve));
    }

    let registered = 0;
    let pruned = 0;
    let processed = 0;
    // Time-based yielding, not per-N: each directory read hits the USB drive and can take
    // tens of milliseconds, so a fixed batch of 50 still blocked the loop for ~2 s
    // (attributed to this job by the new stall labels, 2026-11-21: 2261 ms and 1461 ms
    // stalls at :43 and :53). Yield whenever the loop has been busy for ~20 ms instead.
    let lastYieldAt = Date.now();
    for (const row of rows) {
      processed += 1;
      if (Date.now() - lastYieldAt >= 20) {
        await new Promise((resolve) => setImmediate(resolve));
        lastYieldAt = Date.now();
      }
      if (!row.path) continue;
      const videoPath = row.path;
      const variantId = Number(row.id);
      const directory = path.dirname(videoPath);
      const videoBaseName = path.basename(videoPath, path.extname(videoPath));
      const entries = await this.readDirectoryCached(directory);

      // Never register working files: ffsubsync writes `<sidecar>.sync.srt` and
      // renames it over the sidecar when it finishes (SubtitleSyncService), and
      // `.orig`/`.bak` are operator backups.
      const isWorkingFile = (entry: string) =>
        /\.(sync|orig|bak)(\.(srt|ass|vtt|ssa))?$/i.test(entry)
        || /\.(sync|orig|bak)\./i.test(entry);
      const escapedBase = videoBaseName.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const sidecarNamePattern = new RegExp(`^${escapedBase}(?:[._\\- ].+)?$`, 'i');
      const sidecars = entries.filter((entry) => {
        const extension = path.extname(entry).toLowerCase();
        if (!SIDECAR_SUBTITLE_EXTENSIONS.has(extension)) return false;
        if (isWorkingFile(entry)) return false;
        return sidecarNamePattern.test(path.basename(entry, extension));
      });

      const existing = tracksByVariant.get(variantId) ?? [];
      const existingByPath = new Map(
        existing
          .filter((track): track is { id: number; filePath: string; languageCode: string | null } => Boolean(track.filePath))
          .map((track) => [track.filePath, track] as const),
      );

      for (const entry of sidecars) {
        const fullPath = path.join(directory, entry);
        const recorded = existingByPath.get(fullPath);
        if (recorded) {
          // Heal older rows whose language code disagrees with the filename (e.g. `zh` on a
          // `.zho.srt` sidecar, which the TV player would never auto-select).
          const parsed = this.parseSidecarSubtitleName(videoBaseName, entry);
          if (parsed.languageCode && recorded.languageCode !== parsed.languageCode) {
            try {
              await (this.prisma as any).variantSubtitleTrack.update({
                where: { id: recorded.id },
                data: { languageCode: parsed.languageCode },
              });
            } catch {
              // A failed repair must not abort the sweep.
            }
          }
          continue;
        }
        try {
          const stats = await fs.stat(fullPath);
          const { languageCode, isForced, isHi } = this.parseSidecarSubtitleName(videoBaseName, entry);
          await (this.prisma as any).variantSubtitleTrack.create({
            data: {
              variantId,
              source: 'EXTERNAL',
              streamIndex: null,
              languageCode,
              isForced,
              isHi,
              codec: path.extname(entry).slice(1).toLowerCase(),
              filePath: fullPath,
              fileSize: Number(stats.size),
            },
          });
          registered += 1;
        } catch {
          // A file that vanished between readdir and stat is simply not there.
        }
      }

      // Retire rows whose file disappeared, but only when the video itself still
      // exists: an unmounted library must never look like deleted subtitles.
      let videoExists = true;
      try {
        await fs.access(videoPath);
      } catch {
        videoExists = false;
      }
      if (!videoExists) continue;
      for (const track of existing) {
        if (!track.filePath) continue;
        try {
          await fs.access(track.filePath);
        } catch {
          try {
            await (this.prisma as any).variantSubtitleTrack.delete({ where: { id: track.id } });
            pruned += 1;
          } catch {
            // Already gone; nothing to do.
          }
        }
      }
    }
    return { checked: rows.length, registered, pruned };
  }

  private parseSidecarSubtitleName(
    videoBaseName: string,
    entryName: string,
  ): { languageCode: string | null; isForced: boolean; isHi: boolean } {
    const extension = path.extname(entryName);
    const subtitleBaseName = path.basename(entryName, extension);
    const suffix = subtitleBaseName.slice(videoBaseName.length).replace(/^[._\-\s]+/, '');
    const tokens = suffix
      .split(/[._\-\s]+/)
      .map(token => token.trim().toLowerCase())
      .filter(Boolean);

    let languageCode: string | null = null;
    let isForced = false;
    let isHi = false;

    for (const token of tokens) {
      if (token === 'forced' || token === 'forc') {
        isForced = true;
        continue;
      }
      if (token === 'hi' || token === 'sdh' || token === 'cc') {
        isHi = true;
        continue;
      }
      if (!languageCode) {
        const mapped = SIDECAR_LANGUAGE_TOKEN_MAP.get(token);
        if (mapped) {
          languageCode = mapped;
        }
      }
    }

    return { languageCode, isForced, isHi };
  }

  /** Probes many paths with bounded concurrency. */
  private async probePaths(paths: readonly string[]): Promise<boolean[]> {
    return mapWithConcurrency(paths, PROBE_CONCURRENCY, candidate => this.pathExists(candidate));
  }

  private async pathExists(filePath: string): Promise<boolean> {
    try {
      await fs.access(filePath);
      return true;
    } catch {
      return false;
    }
  }
}
