import type { FastifyInstance } from 'fastify';
import { sendSuccess } from '../contracts';
import { ProviderUnavailableError, ValidationError } from '../../errors/domainErrors';
import type { ApiDependencies } from '../types';

/**
 * Discover movies (owner console #6, 2026-12-20; review #13/#14).
 *
 * The SPA's discover API (routeMap.discover + /api/discover/movies/search, used by the Discover
 * page and the manual-match / exclusion dialogs) had no backend route at all. These routes fill
 * the gap with the same metadata plumbing the rest of the engine uses:
 *
 *   * GET /api/discover/movies?mode=popular|top-rated|new-releases|upcoming
 *       -> TMDB list endpoints (MetadataProvider.getMovieList)
 *   * GET /api/discover/movies/search?query=…
 *       -> metadataProvider.searchMedia({mediaType:'MOVIE'}) (the same call /api/search makes)
 *
 * Both answer with the DiscoverMovie shape the SPA validates: {id, tmdbId, title, year, overview,
 * posterUrl?, backdropUrl?, genres, certification?, ratings:{tmdb}, releaseDate, inLibrary?}.
 * `genres` is [] (TMDB list rows only carry numeric genre ids); `inLibrary` is computed from the
 * Movie table so the dialogs can tell the owner a title is already in the library.
 */

type DiscoverMode = 'popular' | 'top-rated' | 'new-releases' | 'upcoming';
const MODES: DiscoverMode[] = ['popular', 'top-rated', 'new-releases', 'upcoming'];
const POSTER_BASE = 'https://image.tmdb.org/t/p/w500';
const BACKDROP_BASE = 'https://image.tmdb.org/t/p/w1280';

interface DiscoverMovie {
  id: number;
  tmdbId: number;
  title: string;
  year: number;
  overview: string;
  posterUrl?: string | undefined;
  backdropUrl?: string | undefined;
  genres: string[];
  certification?: string | undefined;
  ratings: { tmdb: number };
  releaseDate: string;
  inLibrary?: boolean;
}

function parseYear(value: unknown): number {
  if (typeof value !== 'string') return 0;
  const year = Number.parseInt(value.slice(0, 4), 10);
  return Number.isFinite(year) ? year : 0;
}

function pickImage(images: unknown, coverTypes: string[]): string | undefined {
  if (!Array.isArray(images)) return undefined;
  for (const image of images) {
    if (!image || typeof image !== 'object') continue;
    const coverType = `${(image as { coverType?: unknown }).coverType ?? ''}`.toLowerCase();
    const url = (image as { url?: unknown }).url;
    if (coverTypes.includes(coverType) && typeof url === 'string' && url.length > 0) return url;
  }
  return undefined;
}

function tmdbImage(path: unknown, base: string): string | undefined {
  return typeof path === 'string' && path.length > 0 ? `${base}${path}` : undefined;
}

function isMissingTmdbKey(message: string): boolean {
  return /TMDB API Key is missing/i.test(message);
}

export function registerDiscoverRoutes(app: FastifyInstance, deps: ApiDependencies): void {
  const inLibraryTmdbIds = async (tmdbIds: number[]): Promise<Set<number>> => {
    const ids = tmdbIds.filter((id) => Number.isFinite(id) && id > 0);
    if (ids.length === 0) return new Set();
    try {
      const rows = (await (deps.prisma as unknown as {
        movie?: { findMany?: (args: unknown) => Promise<Array<{ tmdbId: number }>> };
      })?.movie?.findMany?.({
        where: { tmdbId: { in: ids } },
        select: { tmdbId: true },
      })) as Array<{ tmdbId: number }> | undefined;
      return new Set((rows ?? []).map((row) => row.tmdbId));
    } catch {
      return new Set();
    }
  };

  app.get('/api/discover/movies/search', {
    schema: {
      querystring: {
        type: 'object',
        required: ['query'],
        properties: {
          query: { type: 'string', minLength: 1 },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.metadataProvider?.searchMedia) {
      throw new ValidationError('Metadata provider is not configured');
    }
    const query = (request.query as { query: string }).query.trim();
    if (!query) throw new ValidationError('query is required');
    let results;
    try {
      results = await deps.metadataProvider.searchMedia({ term: query, mediaType: 'MOVIE' });
    } catch (error) {
      const message = error instanceof Error ? error.message : 'Metadata search failed';
      if (isMissingTmdbKey(message)) {
        throw new ProviderUnavailableError('TMDB API key is not configured');
      }
      throw error;
    }
    const movies = results.filter((result) => result.mediaType === 'MOVIE');
    const inLibrary = await inLibraryTmdbIds(movies.map((movie) => movie.tmdbId ?? 0));
    const mapped: DiscoverMovie[] = movies.map((movie) => {
      const year = movie.year ?? 0;
      const tmdbId = movie.tmdbId ?? 0;
      return {
        id: tmdbId,
        tmdbId,
        title: movie.title,
        year,
        overview: movie.overview ?? '',
        posterUrl: pickImage(movie.images, ['poster']),
        backdropUrl: pickImage(movie.images, ['backdrop', 'fanart']),
        genres: [],
        ratings: { tmdb: 0 },
        releaseDate: year > 0 ? `${year}-01-01` : '',
        inLibrary: inLibrary.has(tmdbId),
      };
    });
    return sendSuccess(reply, { results: mapped });
  });

  app.get('/api/discover/movies', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          mode: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const mode = ((request.query as { mode?: string }).mode ?? 'popular') as DiscoverMode;
    if (!MODES.includes(mode)) {
      throw new ValidationError(`mode must be one of ${MODES.join(', ')}`);
    }
    const provider = deps.metadataProvider as unknown as {
      getMovieList?: (mode: DiscoverMode) => Promise<Array<Record<string, unknown>>>;
    };
    if (!provider?.getMovieList) {
      throw new ProviderUnavailableError('Discover is not available: the metadata provider cannot list movies');
    }
    let raw: Array<Record<string, unknown>>;
    try {
      raw = await provider.getMovieList(mode);
    } catch (error) {
      const message = error instanceof Error ? error.message : 'Discover failed';
      if (isMissingTmdbKey(message)) {
        throw new ProviderUnavailableError('TMDB API key is not configured');
      }
      throw new ProviderUnavailableError(`Discover failed: ${message}`);
    }
    const inLibrary = await inLibraryTmdbIds(
      raw.map((movie) => {
        const id = movie.id;
        return typeof id === 'number' ? id : 0;
      }),
    );
    const mapped: DiscoverMovie[] = raw.map((movie) => {
      const id = typeof movie.id === 'number' ? movie.id : 0;
      const releaseDate = typeof movie.release_date === 'string' ? movie.release_date : '';
      const vote = typeof movie.vote_average === 'number' ? movie.vote_average : 0;
      return {
        id,
        tmdbId: id,
        title: typeof movie.title === 'string' ? movie.title : 'Unknown',
        year: parseYear(releaseDate),
        overview: typeof movie.overview === 'string' ? movie.overview : '',
        posterUrl: tmdbImage(movie.poster_path, POSTER_BASE),
        backdropUrl: tmdbImage(movie.backdrop_path, BACKDROP_BASE),
        genres: [],
        ratings: { tmdb: vote },
        releaseDate,
        inLibrary: inLibrary.has(id),
      };
    });
    return sendSuccess(reply, mapped);
  });
}
