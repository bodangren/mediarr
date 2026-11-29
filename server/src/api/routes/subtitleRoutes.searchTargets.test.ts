import Fastify from 'fastify';
import { describe, expect, it, vi } from 'vitest';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerSubtitleRoutes } from './subtitleRoutes';

/**
 * Owner request 2026-11-29: a "Search subtitles" context menu on movies, collections, series,
 * seasons and episodes. Subtitles are fetched by the operator through the zimuku browser SOP —
 * provider APIs were removed — so every surface must queue a durable request the operator consumes,
 * not call the dead provider automation (which answered "0 downloaded" and looked broken).
 */
function createApp(params: {
  variantIds?: number[];
  missingCollection?: boolean;
}) {
  const requested: Array<Record<string, unknown>> = [];
  const variantQuery = { calls: [] as Array<Record<string, unknown>> };
  const prisma = {
    movie: {
      findMany: vi.fn(async () => [{ id: 7 }, { id: 8 }]),
    },
    episode: {
      findUnique: vi.fn(async (args: { where: { id: number } }) => ({ id: args.where.id })),
      findMany: vi.fn(async () => [{ id: 301 }, { id: 302 }]),
    },
    collection: {
      findUnique: vi.fn(async () => (params.missingCollection ? null : { id: 3 })),
    },
    mediaFileVariant: {
      findMany: vi.fn(async (args: { where: Record<string, unknown> }) => {
        variantQuery.calls.push(args.where);
        return (params.variantIds ?? [900]).map((id) => ({ id }));
      }),
    },
  };
  const subtitleRequestQueue = {
    file: '/config/subtitle-requests.jsonl',
    pendingLines: vi.fn(async () => []),
    request: vi.fn(async (target: Record<string, unknown>) => {
      requested.push(target);
      return {
        requested: (target.variantIds as number[]).length,
        deduped: false,
        file: '/config/subtitle-requests.jsonl',
      };
    }),
  };
  const app = Fastify();
  app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
  registerSubtitleRoutes(app, {
    prisma,
    subtitleRequestQueue,
  } as unknown as ApiDependencies);
  return { app, requested, variantQuery, subtitleRequestQueue };
}

describe('subtitle search requests from the client', () => {
  it('queues one request per surface with the right target', async () => {
    const { app, requested } = createApp({ variantIds: [101, 102] });

    const movie = await app.inject({ method: 'POST', url: '/api/subtitles/movie/7/search' });
    expect(movie.statusCode).toBe(200);
    expect(movie.json().data).toMatchObject({ success: true, requested: 2, deduped: false });

    const episode = await app.inject({ method: 'POST', url: '/api/subtitles/episode/11/search' });
    expect(episode.statusCode).toBe(200);

    const series = await app.inject({ method: 'POST', url: '/api/subtitles/series/2/search' });
    expect(series.statusCode).toBe(200);

    const season = await app.inject({ method: 'POST', url: '/api/subtitles/series/2/season/1/search' });
    expect(season.statusCode).toBe(200);

    const collection = await app.inject({ method: 'POST', url: '/api/subtitles/collection/3/search' });
    expect(collection.statusCode).toBe(200);

    expect(requested[0]).toMatchObject({ mediaType: 'MOVIE', movieId: 7, variantIds: [101, 102] });
    expect(requested[1]).toMatchObject({ mediaType: 'EPISODE', episodeId: 11 });
    expect(requested[2]).toMatchObject({ mediaType: 'SERIES', seriesId: 2 });
    expect(requested[3]).toMatchObject({ mediaType: 'SEASON', seriesId: 2, seasonNumber: 1 });
    expect(requested[4]).toMatchObject({ mediaType: 'COLLECTION', collectionId: 3 });
    await app.close();
  });

  it('reports a deduped request honestly instead of pretending it queued again', async () => {
    const { app, subtitleRequestQueue } = createApp({ variantIds: [5] });
    subtitleRequestQueue.request.mockResolvedValueOnce({
      requested: 0,
      deduped: true,
      file: '/config/subtitle-requests.jsonl',
    });

    const response = await app.inject({ method: 'POST', url: '/api/subtitles/movie/7/search' });

    expect(response.json().data).toMatchObject({ success: true, requested: 0, deduped: true });
    expect(response.json().data.message).toContain('Already requested');
    await app.close();
  });

  it('rejects bad ids and the missing collection, and needs the queue configured', async () => {
    const { app } = createApp({ missingCollection: true });

    expect((await app.inject({ method: 'POST', url: '/api/subtitles/episode/abc/search' })).statusCode).toBe(422);
    expect((await app.inject({ method: 'POST', url: '/api/subtitles/collection/3/search' })).statusCode).toBe(404);

    const unconfigured = Fastify();
    unconfigured.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
    registerSubtitleRoutes(unconfigured, { prisma: { mediaFileVariant: { findMany: vi.fn(async () => []) } } } as unknown as ApiDependencies);
    const response = await unconfigured.inject({ method: 'POST', url: '/api/subtitles/movie/7/search' });
    expect(response.statusCode).toBe(422);
    expect(response.json().error.code).toBe('VALIDATION_ERROR');
    await app.close();
    await unconfigured.close();
  });
});
