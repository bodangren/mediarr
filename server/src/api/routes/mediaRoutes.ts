import type { FastifyInstance } from 'fastify';
import { and, desc, eq } from 'drizzle-orm';
import * as schema from '../../db/schema';
import {
  ConflictError,
  InternalError,
  ProviderUnavailableError,
  ValidationError,
} from '../../errors/domainErrors';
import { paginateArray, parsePaginationParams, sendPaginatedSuccess, sendSuccess } from '../contracts';
import { sortByField } from '../routeUtils';
import type { ApiDependencies } from '../types';
import { ViewingPriorityQuery } from '../../services/ViewingPriorityQuery';
import { rankByViewingPriority } from '../../services/ViewingPriorityService';
import { aggregateSeriesProgress } from '../../services/WantedSubtitlePriority';
import { toSortTitle } from '../../utils/stringUtils';

interface CreateMediaBody {
  mediaType: 'TV' | 'MOVIE' | 'movie' | 'series';
  qualityProfileId?: number;
  monitored?: boolean;
  searchNow?: boolean;
  tmdbId?: number;
  tvdbId?: number;
  imdbId?: string;
  title?: string;
  year?: number;
  status?: string;
  overview?: string;
  network?: string;
  posterUrl?: string;
  tmdbCollectionId?: number;
}

function normalizeMediaType(mediaType: string): 'TV' | 'MOVIE' {
  const normalized = mediaType.toUpperCase();
  if (normalized === 'TV' || normalized === 'SERIES') {
    return 'TV';
  }

  if (normalized === 'MOVIE') {
    return 'MOVIE';
  }

  throw new ValidationError('mediaType must be TV or MOVIE');
}

function sanitizeSort(
  sortBy: string | undefined,
  fallback: string,
  allowed: string[],
): string {
  if (!sortBy) {
    return fallback;
  }

  return allowed.includes(sortBy) ? sortBy : fallback;
}

export function registerMediaRoutes(
  app: FastifyInstance,
  deps: ApiDependencies,
): void {
  app.get('/api/media/library', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          page: { type: ['number', 'string'] },
          pageSize: { type: ['number', 'string'] },
          sortBy: { type: 'string' },
          sortDir: { type: 'string' },
          type: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const typeFilter =
      typeof query.type === 'string' && query.type.trim().length > 0
        ? query.type.toLowerCase()
        : undefined;

    const allowedSortFields = ['title', 'year', 'added'];
    const sortBy = sanitizeSort(pagination.sortBy, 'title', allowedSortFields);
    const sortDir = pagination.sortDir ?? 'asc';

    // "New in episodes" (owner request 2026-12-05): the most recently FILED episodes, newest first,
    // with the series context the home card needs. Ordered by the file-variant timestamp because
    // Episode has no library-added column; one row per episode even if it has several variants.
    if (typeFilter === 'episode') {
      const drizzle = (deps.prisma as any).drizzle;
      if (typeof drizzle?.select !== 'function') {
        throw new InternalError('Database is not configured');
      }
      const rows = await drizzle
        .select({
          id: schema.episodes.id,
          title: schema.episodes.title,
          overview: schema.episodes.overview,
          seriesId: schema.series.id,
          seriesTitle: schema.series.title,
          seasonNumber: schema.episodes.seasonNumber,
          episodeNumber: schema.episodes.episodeNumber,
          posterUrl: schema.series.posterUrl,
          backdropUrl: schema.series.backdropUrl,
          added: schema.mediaFileVariants.createdAt,
        })
        .from(schema.episodes)
        .innerJoin(schema.series, eq(schema.series.id, schema.episodes.seriesId))
        .innerJoin(
          schema.mediaFileVariants,
          and(
            eq(schema.mediaFileVariants.episodeId, schema.episodes.id),
            eq(schema.mediaFileVariants.mediaType, 'EPISODE'),
          ),
        )
        .where(eq(schema.mediaFileVariants.mediaType, 'EPISODE'))
        .orderBy(desc(schema.mediaFileVariants.createdAt))
        .limit(Math.max(400, pagination.page * pagination.pageSize + 100));

      const seen = new Set<number>();
      const episodes: any[] = [];
      for (const row of rows as Array<Record<string, any>>) {
        const id = Number(row.id);
        if (!Number.isFinite(id) || seen.has(id)) continue;
        seen.add(id);
        episodes.push({
          id,
          title: row.title,
          year: null,
          posterUrl: row.posterUrl ?? null,
          backdropUrl: row.backdropUrl ?? row.posterUrl ?? null,
          overview: row.overview ?? null,
          added: row.added ?? null,
          status: null,
          monitored: true,
          type: 'episode' as const,
          seriesId: row.seriesId,
          seriesTitle: row.seriesTitle,
          seasonNumber: row.seasonNumber,
          episodeNumber: row.episodeNumber,
        });
      }
      const pagedEpisodes = paginateArray(episodes, pagination.page, pagination.pageSize);
      return sendPaginatedSuccess(reply, pagedEpisodes.items, {
        page: pagination.page,
        pageSize: pagination.pageSize,
        totalCount: pagedEpisodes.totalCount,
      });
    }

    let movies: any[] = [];
    let series: any[] = [];

    if (!typeFilter || typeFilter === 'movie') {
      movies = await (deps.prisma as any).movie?.findMany?.() ?? [];
    }

    if (!typeFilter || typeFilter === 'series') {
      series = await (deps.prisma as any).series?.findMany?.() ?? [];
    }

    const unifiedMovies = movies.map((m: any) => ({
      id: m.id,
      title: m.title,
      year: m.year,
      posterUrl: m.posterUrl,
      backdropUrl: m.backdropUrl ?? m.posterUrl,
      overview: m.overview,
      added: m.added,
      status: m.status,
      monitored: m.monitored,
      type: 'movie' as const,
    }));

    const unifiedSeries = series.map((s: any) => ({
      id: s.id,
      title: s.title,
      year: s.year,
      posterUrl: s.posterUrl,
      backdropUrl: s.backdropUrl ?? s.posterUrl,
      overview: s.overview,
      added: s.added,
      status: s.status,
      monitored: s.monitored,
      type: 'series' as const,
    }));

    const combined = [...unifiedMovies, ...unifiedSeries];

    const sorted = sortByField(combined, sortBy, sortDir);

    const paged = paginateArray(sorted, pagination.page, pagination.pageSize);

    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  app.get('/api/media/wanted', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          page: { type: ['number', 'string'] },
          pageSize: { type: ['number', 'string'] },
          sortBy: { type: 'string' },
          sortDir: { type: 'string' },
          type: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);

    const missingEpisodes = deps.wantedService?.getMissingEpisodes
      ? await deps.wantedService.getMissingEpisodes()
      : [];

    const wantedMovies = deps.mediaService?.getMovieCandidatesForSearch
      ? await deps.mediaService.getMovieCandidatesForSearch()
      : await (deps.prisma as any).movie?.findMany?.({
        where: {
          monitored: true,
          path: null,
        },
      }) ?? [];

    const combined = [
      ...missingEpisodes.map((episode: any) => ({
        type: 'episode',
        id: episode.id,
        seriesId: episode.seriesId,
        seasonNumber: episode.seasonNumber,
        episodeNumber: episode.episodeNumber,
        title: episode.title,
        monitored: episode.monitored,
        airDateUtc: episode.airDateUtc,
        seriesTitle: episode.series?.title,
        addedAt: episode.series?.added ?? null,
      })),
      ...wantedMovies.map((movie: any) => ({
        type: 'movie',
        id: movie.id,
        tmdbId: movie.tmdbId,
        title: movie.title,
        year: movie.year,
        monitored: movie.monitored,
        status: movie.status,
        addedAt: movie.added ?? null,
      })),
    ];

    const typeFilter =
      typeof query.type === 'string' && query.type.trim().length > 0
        ? query.type.toLowerCase()
        : undefined;

    const filtered =
      typeFilter === 'movie' || typeFilter === 'episode'
        ? combined.filter(item => item.type === typeFilter)
        : combined;

    // Default order is the shared viewing-priority model (track
    // feature_subtitle_coverage_priority_20261108): what the household is watching first. An
    // explicit sortBy keeps the previous behaviour for callers that ask for a specific field.
    const explicitSort = typeof query.sortBy === 'string' && query.sortBy.trim().length > 0;
    let ordered = filtered;
    if (!explicitSort) {
      const prisma = deps.prisma as any;
      const episodeItems = filtered.filter(item => item.type === 'episode');
      const movieItems = filtered.filter(item => item.type === 'movie');
      const priorityQuery = prisma?.drizzle ? new ViewingPriorityQuery(prisma.drizzle) : null;

      const [movieProgress, episodeProgress] = priorityQuery
        ? await Promise.all([
            priorityQuery.loadProgress('movie', movieItems.map(item => item.id as number)),
            priorityQuery.loadProgress('episode', episodeItems.map(item => item.id as number)),
          ])
        : [new Map(), new Map()];

      // A missing episode has no progress of its own: inherit the series-level activity so the
      // acquisition list still reflects "the shows we actually watch".
      const seriesIds = [...new Set(
        episodeItems
          .map(item => item.seriesId as number | null | undefined)
          .filter((id): id is number => typeof id === 'number'),
      )];
      const seriesProgress = new Map<number, { progress: number; isWatched: boolean; lastWatched: Date | null }>();
      if (priorityQuery && seriesIds.length > 0 && typeof prisma.episode?.findMany === 'function') {
        const siblingIdToSeries = new Map<number, number>();
        await Promise.all(seriesIds.map(async seriesId => {
          const rows = await prisma.episode.findMany({ where: { seriesId }, select: { id: true } });
          for (const row of rows as Array<{ id: number }>) siblingIdToSeries.set(row.id, seriesId);
        }));
        const siblingProgress = await priorityQuery.loadProgress('episode', [...siblingIdToSeries.keys()]);
        // Shared with the wanted-subtitle ordering: one implementation of "the show being watched".
        for (const [seriesId, snapshot] of aggregateSeriesProgress(siblingProgress, siblingIdToSeries)) {
          seriesProgress.set(seriesId, snapshot);
        }
      }

      const inputs = filtered.map(item => {
        const own = item.type === 'movie'
          ? movieProgress.get(item.id as number)
          : episodeProgress.get(item.id as number);
        const inherited = item.type === 'episode'
          ? seriesProgress.get(item.seriesId as number)
          : undefined;
        return {
          kind: item.type === 'movie' ? ('movie' as const) : ('episode' as const),
          id: item.id as number,
          addedAt: (item as { addedAt?: Date | null }).addedAt ?? null,
          lastWatchedAt: own?.lastWatched ?? inherited?.lastWatched ?? null,
          isWatched: own?.isWatched ?? inherited?.isWatched ?? false,
          progress: own?.progress ?? inherited?.progress ?? null,
        };
      });
      const ranked = rankByViewingPriority(inputs);
      const byKey = new Map(filtered.map(item => [`${item.type}:${item.id}`, item]));
      ordered = ranked.flatMap(entry => {
        const original = byKey.get(`${entry.kind}:${entry.id}`);
        return original
          ? [{ ...original, priority: { bucket: entry.priority.bucket, rank: entry.priority.rank } }]
          : [];
      });
    }

    const sorted = explicitSort
      ? sortByField(
          ordered,
          sanitizeSort(
            pagination.sortBy,
            'title',
            ['title', 'type', 'year', 'seasonNumber', 'episodeNumber'],
          ),
          pagination.sortDir ?? 'asc',
        )
      : ordered;

    const paged = paginateArray(sorted, pagination.page, pagination.pageSize);

    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  app.post('/api/media/search', {
    schema: {
      body: {
        type: 'object',
        required: ['term', 'mediaType'],
        properties: {
          term: { type: 'string' },
          mediaType: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as { term: string; mediaType: string };
    if (!deps.metadataProvider?.searchMedia) {
      throw new ValidationError('Metadata provider is not configured');
    }

    const results = await deps.metadataProvider.searchMedia({
      term: body.term,
      mediaType: normalizeMediaType(body.mediaType),
    });

    return sendSuccess(reply, results);
  });

  app.get('/api/search', {
    schema: {
      querystring: {
        type: 'object',
        required: ['term'],
        properties: {
          term: { type: 'string', minLength: 1 },
          mediaType: { type: 'string', enum: ['TV', 'MOVIE', 'tv', 'movie', 'series'] },
        },
      },
    },
  }, async (request, reply) => {
    const query = request.query as { term: string; mediaType?: string };
    console.log('[DIAG:/api/search] term=%j, mediaType=%s', query.term, query.mediaType ?? '(none — unified)');
    if (!deps.metadataProvider?.searchMedia) {
      throw new ValidationError('Metadata provider is not configured');
    }

    try {
      const results = await deps.metadataProvider.searchMedia({
        term: query.term,
        mediaType: query.mediaType ? normalizeMediaType(query.mediaType) : undefined,
      });

      console.log('[DIAG:/api/search] returning %d results (%d TV, %d movies)',
        results.length,
        results.filter(r => r.mediaType === 'TV').length,
        results.filter(r => r.mediaType === 'MOVIE').length,
      );
      return sendSuccess(reply, results);
    } catch (error) {
      if (error instanceof ValidationError || error instanceof ProviderUnavailableError) {
        throw error;
      }
      throw new InternalError(`Search failed: ${error instanceof Error ? error.message : 'Unknown error'}`);
    }
  });

  async function resolveRootFolders(): Promise<{ movieRootFolder: string; tvRootFolder: string }> {
    if (!deps.settingsService?.get) {
      return { movieRootFolder: '', tvRootFolder: '' };
    }
    const settings = await deps.settingsService.get();
    return {
      movieRootFolder: settings.mediaManagement?.movieRootFolder ?? '',
      tvRootFolder: settings.mediaManagement?.tvRootFolder ?? '',
    };
  }

  async function resolveQualityProfileId(requestedId?: number): Promise<number> {
    const repository = deps.qualityProfileRepository;
    if (!repository) {
      throw new InternalError('Quality profile repository is not configured');
    }

    if (requestedId !== undefined) {
      const requestedProfile = await repository.findById(requestedId);
      if (!requestedProfile) {
        throw new ValidationError(`Quality profile ${requestedId} does not exist`);
      }
      return requestedProfile.id;
    }

    const defaultProfile = await repository.findByName('Any');
    if (!defaultProfile) {
      throw new ValidationError('Default quality profile "Any" is not configured');
    }
    return defaultProfile.id;
  }

  function buildMediaPath(rootFolder: string, title: string, year: number): string | null {
    if (!rootFolder) return null;
    return `${rootFolder}/${title} (${year})`;
  }

  async function handleCreateMedia(
    request: any,
    reply: any,
    options: { assignLibraryPath?: boolean } = {},
  ) {
    const body = request.body as CreateMediaBody;
    const mediaType = normalizeMediaType(body.mediaType);
    const monitored = body.monitored ?? true;
    const qualityProfileId = await resolveQualityProfileId(body.qualityProfileId);
    const { movieRootFolder, tvRootFolder } = await resolveRootFolders();

    console.log('[DIAG:handleCreateMedia] mediaType=%s, qualityProfileId=%d (body provided: %s, resolved: %s), title=%j',
      mediaType, qualityProfileId, body.qualityProfileId !== undefined ? String(body.qualityProfileId) : 'none', body.qualityProfileId !== undefined ? 'validated' : 'resolved', body.title);

    if (mediaType === 'MOVIE') {
      if (!body.tmdbId || !body.title || !body.year) {
        throw new ValidationError('tmdbId, title, and year are required for MOVIE');
      }

      const duplicate = deps.mediaRepository?.findMovieByTmdbId
        ? await deps.mediaRepository.findMovieByTmdbId(body.tmdbId)
        : await (deps.prisma as any).movie.findUnique({
          where: {
            tmdbId: body.tmdbId,
          },
        });

      if (duplicate) {
        throw new ConflictError('Movie already exists', {
          existingId: duplicate.id,
          tmdbId: body.tmdbId,
        });
      }

      // A Wanted record is not imported media yet. Its eventual destination is
      // derived by ImportManager from media-management settings when a grab is
      // imported; assigning it here would make every root-folder user lose the
      // movie from Wanted and skip future auto-searches.
      const moviePath = options.assignLibraryPath === false
        ? null
        : buildMediaPath(movieRootFolder, body.title, body.year);

      const created = deps.mediaRepository?.upsertMovie
        ? await deps.mediaRepository.upsertMovie({
          tmdbId: body.tmdbId,
          imdbId: body.imdbId,
          title: body.title,
          cleanTitle: body.title.toLowerCase().replace(/\W+/g, ''),
          sortTitle: toSortTitle(body.title),
          status: body.status ?? 'announced',
          overview: body.overview,
          monitored,
          qualityProfileId,
          year: body.year,
          posterUrl: body.posterUrl as string | undefined,
          path: moviePath as string | undefined,
        })
        : await (deps.prisma as any).movie.create({
          data: {
            tmdbId: body.tmdbId,
            imdbId: body.imdbId,
            title: body.title,
            cleanTitle: body.title.toLowerCase().replace(/\W+/g, ''),
            sortTitle: toSortTitle(body.title),
            status: body.status ?? 'announced',
            overview: body.overview,
            monitored,
            qualityProfileId,
            year: body.year,
            posterUrl: body.posterUrl,
            path: moviePath,
          },
        });

      if (body.searchNow && deps.wantedSearchService?.autoSearchMovie) {
        // Fire and forget auto search
        void deps.wantedSearchService.autoSearchMovie(created.id);
      }

      if (body.tmdbCollectionId && deps.collectionService?.linkMovieToCollection) {
        // Fire-and-forget: link movie to its TMDB collection asynchronously
        void deps.collectionService.linkMovieToCollection(body.tmdbCollectionId, created.id);
      }

      return sendSuccess(reply, created, 201);
    }

    if (!body.tvdbId || !body.title || !body.year) {
      throw new ValidationError('tvdbId, title, and year are required for TV');
    }

    const duplicate = deps.mediaRepository?.findSeriesByTvdbId
      ? await deps.mediaRepository.findSeriesByTvdbId(body.tvdbId)
      : await (deps.prisma as any).series.findUnique({
        where: {
          tvdbId: body.tvdbId,
        },
      });

    if (duplicate) {
      throw new ConflictError('Series already exists', {
        existingId: duplicate.id,
        tvdbId: body.tvdbId,
      });
    }

    const seriesPath = options.assignLibraryPath === false
      ? null
      : buildMediaPath(tvRootFolder, body.title, body.year);

    const created = deps.mediaRepository?.upsertSeries
      ? await deps.mediaRepository.upsertSeries({
        tvdbId: body.tvdbId,
        tmdbId: body.tmdbId,
        imdbId: body.imdbId,
        title: body.title,
        cleanTitle: body.title.toLowerCase().replace(/\W+/g, ''),
        sortTitle: toSortTitle(body.title),
        status: body.status ?? 'continuing',
        overview: body.overview,
        monitored,
        qualityProfileId,
        year: body.year,
        network: body.network,
        posterUrl: body.posterUrl as string | undefined,
        path: seriesPath as string | undefined,
      })
      : await (deps.prisma as any).series.create({
        data: {
          tvdbId: body.tvdbId,
          tmdbId: body.tmdbId,
          imdbId: body.imdbId,
          title: body.title,
          cleanTitle: body.title.toLowerCase().replace(/\W+/g, ''),
          sortTitle: toSortTitle(body.title),
          status: body.status ?? 'continuing',
          overview: body.overview,
          monitored,
          qualityProfileId,
          year: body.year,
          network: body.network,
          posterUrl: body.posterUrl,
          path: seriesPath,
        },
      });

    return sendSuccess(reply, created, 201);
  }

  app.post('/api/wanted/search-all', async (request, reply) => {
    if (!deps.wantedSearchService?.autoSearchAll) {
      throw new InternalError('Wanted search service is not available');
    }
    
    // Fire and forget, don't wait for completion
    void deps.wantedSearchService.autoSearchAll();
    
    return sendSuccess(reply, { message: 'Background search triggered for all wanted media' });
  });

  app.post('/api/media/:id/auto-search', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: ['number', 'string'] },
        },
      },
      body: {
        type: 'object',
        required: ['type'],
        properties: {
          type: { type: 'string', enum: ['movie', 'episode', 'series'] },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.wantedSearchService) {
      throw new InternalError('Wanted search service is not available');
    }

    const { id } = request.params as { id: string | number };
    const { type } = request.body as { type: 'movie' | 'episode' | 'series' };
    const numericId = typeof id === 'string' ? parseInt(id, 10) : id;

    if (isNaN(numericId)) {
      throw new ValidationError('Invalid ID');
    }

    if (type === 'movie') {
      if (!deps.wantedSearchService.autoSearchMovie) {
        throw new InternalError('Wanted search service is not available');
      }
      const result = await deps.wantedSearchService.autoSearchMovie(numericId);
      if (!result?.success) {
        return reply.code(404).send({
          ok: false,
          error: { code: 'NO_RELEASES', message: result?.reason || 'Unknown error' },
        });
      }
      return sendSuccess(reply, result);
    }

    if (type === 'episode') {
      if (!deps.wantedSearchService.autoSearchEpisode) {
        throw new InternalError('Wanted search service is not available');
      }
      const result = await deps.wantedSearchService.autoSearchEpisode(numericId);
      if (!result?.success) {
        return reply.code(404).send({
          ok: false,
          error: { code: 'NO_RELEASES', message: result?.reason || 'Unknown error' },
        });
      }
      return sendSuccess(reply, result);
    }

    // type === 'series': fire and forget since it searches multiple episodes
    if (!deps.wantedSearchService.autoSearchSeries) {
      throw new InternalError('Wanted search service is not available');
    }
    void deps.wantedSearchService.autoSearchSeries(numericId);
    return sendSuccess(reply, { success: true, message: 'Series automated search started in the background.' });
  });

  app.post('/api/media', {
    schema: {
      body: {
        type: 'object',
        required: ['mediaType'],
        properties: {
          mediaType: { type: 'string' },
          qualityProfileId: { type: 'number' },
          monitored: { type: 'boolean' },
          searchNow: { type: 'boolean' },
          tmdbId: { type: 'number' },
          tvdbId: { type: 'number' },
          imdbId: { type: 'string' },
          title: { type: 'string' },
          year: { type: 'number' },
          status: { type: 'string' },
          overview: { type: 'string' },
          network: { type: 'string' },
          posterUrl: { type: 'string' },
        },
      },
    },
  }, handleCreateMedia);

  app.post('/api/wanted', {
    schema: {
      body: {
        type: 'object',
        required: ['mediaType'],
        properties: {
          mediaType: { type: 'string' },
          qualityProfileId: { type: 'number' },
          monitored: { type: 'boolean' },
          searchNow: { type: 'boolean' },
          tmdbId: { type: 'number' },
          tvdbId: { type: 'number' },
          imdbId: { type: 'string' },
          title: { type: 'string' },
          year: { type: 'number' },
          status: { type: 'string' },
          overview: { type: 'string' },
          network: { type: 'string' },
          posterUrl: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as CreateMediaBody;
    const mediaType = normalizeMediaType(body.mediaType);

    // Delegate to the shared handler to create the record and send the response.
    await handleCreateMedia(request, reply, { assignLibraryPath: false });

    // After the response is sent (or queued), fire background episode population
    // for TV series only.
    if (mediaType === 'TV' && body.tvdbId) {
      const tvdbId = body.tvdbId;

      // Resolve the series id from the just-created record so we can associate
      // seasons/episodes correctly.
      const resolveSeriesId = async (): Promise<number | null> => {
        if (deps.mediaRepository?.findSeriesByTvdbId) {
          const s = await deps.mediaRepository.findSeriesByTvdbId(tvdbId);
          return s?.id ?? null;
        }

        const s = await (deps.prisma as any).series?.findUnique?.({ where: { tvdbId } });
        return s?.id ?? null;
      };

      Promise.resolve().then(async () => {
        try {
          const seriesId = await resolveSeriesId();
          if (seriesId == null) {
            return;
          }

          if (!deps.metadataProvider?.getSeriesDetails || !deps.mediaRepository?.upsertSeasonsAndEpisodes) {
            return;
          }

          const details = await deps.metadataProvider.getSeriesDetails(tvdbId);
          await deps.mediaRepository.upsertSeasonsAndEpisodes(seriesId, details);

          if (body.searchNow && deps.wantedSearchService?.autoSearchSeries) {
            void deps.wantedSearchService.autoSearchSeries(seriesId);
          }
        } catch (err) {
          console.error('[wanted] Failed to populate episodes:', err);
        }
      });
    }
  });
}
