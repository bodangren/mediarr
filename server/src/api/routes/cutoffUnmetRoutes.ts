/**
 * Cutoff-unmet routes (owner console #6, 2026-12-20; review #19).
 *
 * GET /api/movies/cutoff-unmet and GET /api/episodes/cutoff-unmet are declared by the SPA's
 * routeMap/wantedApi but the server had no routes, and WantedService.getCutoffUnmetEpisodes() was
 * an alias for the missing list. These are real comparisons (see services/CutoffUnmet.ts): a title
 * with a file whose resolution is below its profile's cutoff item. Responses use the SPA's
 * CutoffUnmetMovie / CutoffUnmetEpisode shapes, paginated like the missing lists.
 */
import type { FastifyInstance } from 'fastify';
import * as schema from '../../db/schema';
import { isCutoffUnmet, pickBestVariant } from '../../services/CutoffUnmet';
import { parsePaginationParams, sendPaginatedSuccess } from '../contracts';
import type { ApiDependencies } from '../types';

type VariantRow = { id: number; movieId: number | null; episodeId: number | null; path: string; fileSize: number; quality: string | null };

export function registerCutoffUnmetRoutes(app: FastifyInstance, deps: ApiDependencies): void {
  const drizzle = (): any => (deps.prisma as unknown as { drizzle?: any })?.drizzle;

  const movieQuery = {
    querystring: {
      type: 'object',
      properties: {
        page: { type: ['number', 'string'] },
        pageSize: { type: ['number', 'string'] },
        sortBy: { type: 'string' },
        sortDir: { type: 'string' },
        monitored: { type: ['boolean', 'string'] },
      },
    },
  };

  app.get('/api/movies/cutoff-unmet', { schema: movieQuery }, async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const db = drizzle();
    if (!db) {
      return sendPaginatedSuccess(reply, [], {
        page: pagination.page,
        pageSize: pagination.pageSize,
        totalCount: 0,
      });
    }
    const [movies, profiles, variants] = await Promise.all([
      db.select().from(schema.movies) as Promise<Array<any>>,
      db.select().from(schema.qualityProfiles) as Promise<Array<any>>,
      db.select().from(schema.mediaFileVariants) as Promise<VariantRow[]>,
    ]);
    const profileById = new Map<number, any>(profiles.map((profile) => [profile.id, profile]));
    const filesByMovie = new Map<number, VariantRow[]>();
    for (const variant of variants) {
      if (variant.movieId == null) continue;
      const list = filesByMovie.get(variant.movieId) ?? [];
      list.push(variant);
      filesByMovie.set(variant.movieId, list);
    }
    const monitoredFilter = query.monitored === undefined
      ? null
      : query.monitored === 'true' || query.monitored === true;

    const items: Array<Record<string, unknown>> = [];
    for (const movie of movies) {
      if (!movie.path) continue;
      if (monitoredFilter !== null && Boolean(movie.monitored) !== monitoredFilter) continue;
      const files = filesByMovie.get(movie.id) ?? [];
      const best = pickBestVariant(files);
      if (!best) continue;
      const profile = profileById.get(movie.qualityProfileId ?? 0);
      const comparison = isCutoffUnmet(best.quality, profile);
      if (!comparison.unmet) continue;
      items.push({
        id: movie.id,
        movieId: movie.id,
        title: movie.title,
        year: movie.year,
        posterUrl: movie.posterUrl ?? undefined,
        monitored: movie.monitored,
        currentQuality: comparison.current,
        cutoffQuality: comparison.cutoff,
        qualityProfileId: movie.qualityProfileId,
        qualityProfileName: profile?.name ?? undefined,
        fileId: best.id,
        filePath: best.path,
        fileSize: best.fileSize,
      });
    }

    const sortField = pagination.sortBy && ['title', 'year'].includes(pagination.sortBy)
      ? pagination.sortBy
      : 'title';
    const direction = pagination.sortDir === 'desc' ? -1 : 1;
    items.sort((a, b) => {
      const left = a[sortField] as string | number;
      const right = b[sortField] as string | number;
      if (left === right) return 0;
      return (left < right ? -1 : 1) * direction;
    });
    const start = (pagination.page - 1) * pagination.pageSize;
    return sendPaginatedSuccess(reply, items.slice(start, start + pagination.pageSize), {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: items.length,
    });
  });

  const episodeQuery = {
    querystring: {
      type: 'object',
      properties: {
        page: { type: ['number', 'string'] },
        pageSize: { type: ['number', 'string'] },
        sortBy: { type: 'string' },
        sortDir: { type: 'string' },
        seriesId: { type: ['number', 'string'] },
      },
    },
  };

  app.get('/api/episodes/cutoff-unmet', { schema: episodeQuery }, async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const db = drizzle();
    if (!db) {
      return sendPaginatedSuccess(reply, [], {
        page: pagination.page,
        pageSize: pagination.pageSize,
        totalCount: 0,
      });
    }
    const [episodes, seriesRows, profiles, variants] = await Promise.all([
      db.select().from(schema.episodes) as Promise<Array<any>>,
      db.select().from(schema.series) as Promise<Array<any>>,
      db.select().from(schema.qualityProfiles) as Promise<Array<any>>,
      db.select().from(schema.mediaFileVariants) as Promise<VariantRow[]>,
    ]);
    const seriesById = new Map<number, any>(seriesRows.map((series) => [series.id, series]));
    const profileById = new Map<number, any>(profiles.map((profile) => [profile.id, profile]));
    const filesByEpisode = new Map<number, VariantRow[]>();
    for (const variant of variants) {
      if (variant.episodeId == null) continue;
      const list = filesByEpisode.get(variant.episodeId) ?? [];
      list.push(variant);
      filesByEpisode.set(variant.episodeId, list);
    }
    const seriesFilter = query.seriesId !== undefined ? Number(query.seriesId) : null;

    const items: Array<Record<string, unknown>> = [];
    for (const episode of episodes) {
      if (!episode.path || !episode.monitored) continue;
      const series = seriesById.get(episode.seriesId);
      if (!series || !series.monitored) continue;
      if (seriesFilter !== null && Number.isFinite(seriesFilter) && episode.seriesId !== seriesFilter) continue;
      const files = filesByEpisode.get(episode.id) ?? [];
      const best = pickBestVariant(files);
      if (!best) continue;
      const comparison = isCutoffUnmet(best.quality, profileById.get(series.qualityProfileId ?? 0));
      if (!comparison.unmet) continue;
      items.push({
        id: episode.id,
        seriesId: episode.seriesId,
        seriesTitle: series.title ?? 'Unknown Series',
        seasonNumber: episode.seasonNumber,
        episodeNumber: episode.episodeNumber,
        episodeTitle: episode.title,
        currentQuality: comparison.current,
        cutoffQuality: comparison.cutoff,
        airDate: episode.airDateUtc ? new Date(episode.airDateUtc).toISOString() : '',
      });
    }
    const direction = pagination.sortDir === 'desc' ? -1 : 1;
    items.sort((a, b) => {
      const season = (a.seasonNumber as number) - (b.seasonNumber as number);
      if (season !== 0) return season * direction;
      return ((a.episodeNumber as number) - (b.episodeNumber as number)) * direction;
    });
    const start = (pagination.page - 1) * pagination.pageSize;
    return sendPaginatedSuccess(reply, items.slice(start, start + pagination.pageSize), {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: items.length,
    });
  });
}
