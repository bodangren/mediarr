import { buildTMDBRequest } from '../utils/tmdbUtils';
import type { DatabaseClient } from '../db/drizzleClient';
import type { HttpClient } from '../indexers/HttpClient';
import type { SettingsService } from './SettingsService';
import { ValidationError, ProviderUnavailableError } from '../errors/domainErrors';

/**
 * "Similar" titles for movie/series detail pages (owner request 2026-11-28): the owner wants to see
 * TMDB's related titles *with availability*, so a missing one can be requested from the same screen.
 *
 * TMDB only; availability is resolved against the local library by TMDB id. A similar entry that is
 * already in the library carries its `libraryId` so the client can deep-link instead of requesting.
 */
export type SimilarMediaType = 'MOVIE' | 'SERIES';

export interface SimilarTitle {
  mediaType: SimilarMediaType;
  tmdbId: number;
  title: string;
  year: number | null;
  posterUrl: string | null;
  overview: string | null;
  voteAverage: number | null;
  /** The library already has this title (match by TMDB id). */
  inLibrary: boolean;
  /** Movie or series row id when `inLibrary`. */
  libraryId: number | null;
}

interface TMDBMovieResult {
  id: number;
  title?: string;
  name?: string;
  release_date?: string;
  first_air_date?: string;
  poster_path?: string | null;
  overview?: string | null;
  vote_average?: number;
}

interface TMDBListResponse {
  results?: TMDBMovieResult[];
}

const TMDB_BASE_URL = 'https://api.themoviedb.org/3';

function yearOf(value: string | undefined | null): number | null {
  if (!value) return null;
  const year = Number.parseInt(value.slice(0, 4), 10);
  return Number.isInteger(year) && year > 0 ? year : null;
}

function posterUrl(pathValue: string | null | undefined): string | null {
  return pathValue ? `https://image.tmdb.org/t/p/w342${pathValue}` : null;
}

/**
 * The payload is static for days, so one upstream TMDB hiccup must not turn every detail-screen open
 * into a 500 (client triage 2026-12-13: `HTTP 500 GET /api/series/58/similar :: fetch failed`). Keep
 * the annotated list per media row and let the row hide instead of erroring.
 */
/**
 * Node's `fetch` reports almost every transport problem as a bare `fetch failed`, which is useless
 * in a log line; unwrap the cause chain so the warning names DNS/TLS/reset/timeout.
 */
function describeFailure(error: unknown): string {
  if (!(error instanceof Error)) return String(error);
  const parts: string[] = [error.message];
  let cause: unknown = (error as { cause?: unknown }).cause;
  for (let depth = 0; cause && depth < 3; depth += 1) {
    if (cause instanceof AggregateError) {
      const inner = cause.errors?.[0];
      parts.push(inner instanceof Error ? inner.message : String(inner));
      cause = (inner as { cause?: unknown } | undefined)?.cause;
      continue;
    }
    if (cause instanceof Error) {
      parts.push(cause.message);
      cause = (cause as { cause?: unknown }).cause;
      continue;
    }
    parts.push(String(cause));
    break;
  }
  return [...new Set(parts.filter((part) => part.length > 0))].join(' :: ');
}

const CACHE_TTL_MS = 6 * 60 * 60 * 1000;
const CACHE_MAX_ENTRIES = 256;

/**
 * The TV aborts a detail-screen request after 30 s (`receiveTimeout`), and series detail needs up to
 * three TMDB calls (TVDB→TMDB find, recommendations, similar). Budget each call so the worst case
 * (8 s + 250 ms retry + 8 s) stays inside that window and the row hides instead of hanging; a cache
 * hit never touches TMDB at all.
 */
const TMDB_CALL_TIMEOUT_MS = 8_000;

interface CacheEntry {
  items: SimilarTitle[];
  at: number;
}

export class SimilarTitlesService {
  /** Insertion-ordered so the oldest entry is evicted first. */
  private readonly cache = new Map<string, CacheEntry>();

  constructor(
    private readonly prisma: DatabaseClient,
    private readonly httpClient: HttpClient,
    private readonly settingsService: SettingsService,
    /** Test seam for the cache clock. */
    private readonly now: () => number = Date.now,
  ) {}

  async similarMovies(movieId: number, limit = 12): Promise<SimilarTitle[]> {
    return this.cached(`MOVIE:${movieId}`, limit, async () => {
      const movie = await (this.prisma as any).movie?.findUnique({
        where: { id: movieId },
        select: { tmdbId: true },
      }) as { tmdbId: number | null } | undefined;
      if (!movie || !movie.tmdbId) {
        throw new ValidationError('Movie has no TMDB id; similar titles need one');
      }
      return this.annotate('MOVIE', await this.fetchRecommendations(`/movie/${movie.tmdbId}`), CACHE_MAX_ENTRIES);
    });
  }

  async similarSeries(seriesId: number, limit = 12): Promise<SimilarTitle[]> {
    return this.cached(`SERIES:${seriesId}`, limit, async () => {
      const series = await (this.prisma as any).series?.findUnique({
        where: { id: seriesId },
        select: { tvdbId: true, tmdbId: true } as any,
      }) as { tvdbId: number | null; tmdbId?: number | null } | undefined;
      if (!series) {
        throw new ValidationError(`Series ${seriesId} not found`);
      }
      // Series rows are added through TVDB, so `tmdbId` is often null: resolve it from the TVDB id
      // through TMDB's external-source find (read-only; the row is not rewritten by a read path).
      let tmdbId = (series as { tmdbId?: number | null }).tmdbId ?? null;
      if (!tmdbId && series.tvdbId) {
        tmdbId = await this.resolveTmdbIdFromTvdb(series.tvdbId);
      }
      if (!tmdbId) {
        throw new ValidationError('Series has no TMDB id; similar titles need one');
      }
      return this.annotate('SERIES', await this.fetchRecommendations(`/tv/${tmdbId}`), CACHE_MAX_ENTRIES);
    });
  }

  /**
   * Cache first, then load. A `ValidationError` is a real answer (no TMDB id / no key) and stays a
   * 4xx; any other failure is the provider's — serve a stale entry when possible, else hide the row.
   */
  private async cached(
    key: string,
    limit: number,
    load: () => Promise<SimilarTitle[]>,
  ): Promise<SimilarTitle[]> {
    const entry = this.cache.get(key);
    if (entry && this.now() - entry.at < CACHE_TTL_MS) {
      return entry.items.slice(0, Math.max(1, limit));
    }
    try {
      const items = await load();
      this.remember(key, items);
      return items.slice(0, Math.max(1, limit));
    } catch (error) {
      if (error instanceof ValidationError) throw error;
      const reason = describeFailure(error);
      if (entry) {
        console.warn(
          `similar titles(${key}): refresh failed (${reason}); serving cached results from ${new Date(entry.at).toISOString()}.`,
        );
        return entry.items.slice(0, Math.max(1, limit));
      }
      console.warn(`similar titles(${key}): ${reason}; hiding the row for this request.`);
      return [];
    }
  }

  private remember(key: string, items: SimilarTitle[]): void {
    this.cache.delete(key);
    this.cache.set(key, { items, at: this.now() });
    while (this.cache.size > CACHE_MAX_ENTRIES) {
      const oldest = this.cache.keys().next().value;
      if (oldest === undefined) break;
      this.cache.delete(oldest);
    }
  }

  private async resolveTmdbIdFromTvdb(tvdbId: number): Promise<number | null> {
    const settings = await this.settingsService.get();
    const apiKey = settings.apiKeys?.tmdbApiKey;
    if (!apiKey) {
      throw new ValidationError('TMDB API Key is missing. Please configure it in settings.');
    }
    const request = buildTMDBRequest(
      TMDB_BASE_URL,
      `/find/${tvdbId}`,
      apiKey,
      ['external_source=tvdb_id'],
    );
    const response = await this.httpClient.get(request.url, { headers: request.headers, timeoutMs: TMDB_CALL_TIMEOUT_MS });
    if (!response.ok) return null;
    const body = JSON.parse(response.body) as { tv_results?: Array<{ id?: number }> };
    const found = body.tv_results?.[0]?.id;
    return typeof found === 'number' && found > 0 ? found : null;
  }

  /**
   * TMDB's `/similar` is often weak (it can return unrelated foreign titles for a well-known show),
   * while `/recommendations` is the good signal. Use recommendations first, then append the similar
   * results that are not already listed — one grid, deduped, recommendations winning.
   */
  private async fetchRecommendations(basePath: string): Promise<TMDBMovieResult[]> {
    const [recommended, similar] = await Promise.all([
      this.fetchList(`${basePath}/recommendations`),
      this.fetchList(`${basePath}/similar`).catch(() => [] as TMDBMovieResult[]),
    ]);
    const seen = new Set(recommended.map((row) => row.id));
    return [...recommended, ...similar.filter((row) => !seen.has(row.id))];
  }

  private async fetchList(path: string): Promise<TMDBMovieResult[]> {
    const settings = await this.settingsService.get();
    const apiKey = settings.apiKeys?.tmdbApiKey;
    if (!apiKey) {
      throw new ValidationError('TMDB API Key is missing. Please configure it in settings.');
    }
    const request = buildTMDBRequest(TMDB_BASE_URL, path, apiKey, ['page=1']);
    const response = await this.httpClient.get(request.url, { headers: request.headers, timeoutMs: TMDB_CALL_TIMEOUT_MS });
    if (!response.ok) {
      throw new ProviderUnavailableError(`Failed to fetch similar titles from TMDB: ${response.status}`);
    }
    return (JSON.parse(response.body) as TMDBListResponse).results ?? [];
  }

  /** Resolve library availability in one query per media type, then map the TMDB rows. */
  private async annotate(
    mediaType: SimilarMediaType,
    rows: TMDBMovieResult[],
    limit: number,
  ): Promise<SimilarTitle[]> {
    const selected = rows.slice(0, Math.max(1, limit));
    const ids = selected.map((row) => row.id).filter((id) => Number.isInteger(id) && id > 0);
    const inLibrary = new Map<number, number>();
    if (ids.length > 0) {
      const table = mediaType === 'MOVIE' ? (this.prisma as any).movie : (this.prisma as any).series;
      const found = (await table?.findMany?.({
        where: { tmdbId: { in: ids } },
        select: { id: true, tmdbId: true },
      })) as Array<{ id: number; tmdbId: number | null }> | undefined;
      for (const row of found ?? []) {
        if (row.tmdbId !== null) inLibrary.set(row.tmdbId, row.id);
      }
    }
    return selected.map((row) => {
      const year = yearOf(row.release_date ?? row.first_air_date ?? null);
      const libraryId = inLibrary.get(row.id) ?? null;
      return {
        mediaType,
        tmdbId: row.id,
        title: (row.title ?? row.name ?? '').trim(),
        year,
        posterUrl: posterUrl(row.poster_path),
        overview: row.overview ?? null,
        voteAverage: typeof row.vote_average === 'number' ? row.vote_average : null,
        inLibrary: libraryId !== null,
        libraryId,
      };
    }).filter((row) => row.title.length > 0);
  }
}
