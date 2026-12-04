import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import Fastify, { type FastifyInstance } from 'fastify';
import { registerApiErrorHandler } from '../errors';
import { registerPlaybackRoutes } from './playbackRoutes';
import type { ApiDependencies } from '../types';

interface TestContext {
  app: FastifyInstance;
  deps: Omit<ApiDependencies, 'playbackService'> & { playbackService: Record<string, any> };
}

function createApp(overrides: Partial<Record<string, any>> = {}): TestContext {
  const playbackService: Record<string, any> = {
    resolveStreamSource: vi.fn(),
    buildManifest: vi.fn(),
    getContinueWatching: vi.fn(),
    getNextUp: vi.fn(),
    recordHeartbeat: vi.fn(),
    resolveSubtitleTrack: vi.fn(),
    ...overrides.playbackService,
  };

  const deps = {
    prisma: {},
    playbackService,
    ...overrides,
  } as Omit<ApiDependencies, 'playbackService'> & { playbackService: Record<string, any> };

  const app = Fastify();
  app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
  registerPlaybackRoutes(app, deps as unknown as ApiDependencies);

  return { app, deps };
}

describe('playbackRoutes', () => {
  let tempDir: string;

  beforeEach(async () => {
    tempDir = await fs.mkdtemp(path.join(os.tmpdir(), 'mediarr-playback-'));
  });

  afterEach(async () => {
    await fs.rm(tempDir, { recursive: true, force: true });
  });

  it('streams full media file with Accept-Ranges headers', async () => {
    const movieFile = path.join(tempDir, 'sample.mp4');
    await fs.writeFile(movieFile, '0123456789');

    const { app, deps } = createApp();
    deps.playbackService.resolveStreamSource.mockResolvedValue({
      mediaType: 'MOVIE',
      mediaId: 1,
      title: 'Sample Movie',
      filePath: movieFile,
    });

    const response = await app.inject({
      method: 'GET',
      url: '/api/stream/1?type=movie',
    });

    expect(response.statusCode).toBe(200);
    expect(response.headers['accept-ranges']).toBe('bytes');
    expect(response.headers['content-length']).toBe('10');
    expect(response.body).toBe('0123456789');
    expect(deps.playbackService.resolveStreamSource).toHaveBeenCalledWith({
      mediaType: 'MOVIE',
      mediaId: 1,
    });

    await app.close();
  });

  it('supports partial content requests via Range header', async () => {
    const movieFile = path.join(tempDir, 'sample.mkv');
    await fs.writeFile(movieFile, '0123456789');

    const { app, deps } = createApp();
    deps.playbackService.resolveStreamSource.mockResolvedValue({
      mediaType: 'MOVIE',
      mediaId: 1,
      title: 'Sample Movie',
      filePath: movieFile,
    });

    const response = await app.inject({
      method: 'GET',
      url: '/api/stream/1?type=movie',
      headers: {
        range: 'bytes=2-5',
      },
    });

    expect(response.statusCode).toBe(206);
    expect(response.headers['content-range']).toBe('bytes 2-5/10');
    expect(response.headers['content-length']).toBe('4');
    expect(response.body).toBe('2345');

    await app.close();
  });

  it('returns 416 for invalid ranges', async () => {
    const movieFile = path.join(tempDir, 'sample.mp4');
    await fs.writeFile(movieFile, '0123456789');

    const { app, deps } = createApp();
    deps.playbackService.resolveStreamSource.mockResolvedValue({
      mediaType: 'MOVIE',
      mediaId: 1,
      title: 'Sample Movie',
      filePath: movieFile,
    });

    const response = await app.inject({
      method: 'GET',
      url: '/api/stream/1?type=movie',
      headers: {
        range: 'bytes=200-300',
      },
    });

    expect(response.statusCode).toBe(416);
    expect(response.headers['content-range']).toBe('bytes */10');

    await app.close();
  });

  it('returns playback manifest with stream and subtitle URLs', async () => {
    const { app, deps } = createApp();
    deps.playbackService.buildManifest.mockResolvedValue({
      streamUrl: '/api/stream/2?type=episode',
      metadata: {
        mediaType: 'EPISODE',
        mediaId: 2,
        title: 'Show S01E01 - Pilot',
        overview: 'Episode overview',
        posterUrl: 'https://image.tmdb.org/t/p/w500/test.jpg',
        backdropUrl: null,
      },
      subtitles: [
        {
          id: 44,
          languageCode: 'en',
          isForced: false,
          isHi: false,
          format: 'srt',
          url: '/api/playback/subtitles/44',
        },
      ],
      resume: null,
    });

    const response = await app.inject({
      method: 'GET',
      url: '/api/playback/2?type=episode&userId=living-room',
    });

    expect(response.statusCode).toBe(200);
    expect(response.json().data.streamUrl).toBe('/api/stream/2?type=episode');
    expect(deps.playbackService.buildManifest).toHaveBeenCalledWith({
      mediaType: 'EPISODE',
      mediaId: 2,
      userId: 'living-room',
    });

    await app.close();
  });

  it('returns continue watching items with default limit', async () => {
    const { app, deps } = createApp();
    deps.playbackService.getContinueWatching.mockResolvedValue([
      {
        mediaType: 'MOVIE',
        mediaId: 2,
        title: 'Dune',
        position: 1200,
        duration: 7200,
        progress: 0.1666,
        isWatched: false,
        lastWatched: '2026-04-09T00:00:00.000Z',
      },
    ]);

    const response = await app.inject({
      method: 'GET',
      url: '/api/playback/continue-watching',
    });

    expect(response.statusCode).toBe(200);
    expect(response.json().data).toHaveLength(1);
    expect(response.json().data[0].title).toBe('Dune');
    expect(deps.playbackService.getContinueWatching).toHaveBeenCalledWith(20);

    await app.close();
  });


  it('returns the series-level next-up row ordered by recency', async () => {
    const { app, deps } = createApp();
    deps.playbackService.getNextUp.mockResolvedValue([
      {
        seriesId: 7,
        title: 'Firefly',
        posterUrl: '/api/series/7/poster',
        backdropUrl: null,
        year: 2002,
        watchedCount: 2,
        totalCount: 14,
        nextEpisode: { episodeId: 41, seasonNumber: 1, episodeNumber: 3, title: 'Bushwhacked' },
        lastWatchedAt: 1795300000000,
      },
    ]);

    const response = await app.inject({ method: 'GET', url: '/api/playback/next-up' });

    expect(response.statusCode).toBe(200);
    const body = response.json().data;
    expect(body).toHaveLength(1);
    expect(body[0].title).toBe('Firefly');
    expect(body[0].nextEpisode).toEqual({ episodeId: 41, seasonNumber: 1, episodeNumber: 3, title: 'Bushwhacked' });
    expect(deps.playbackService.getNextUp).toHaveBeenCalledWith(20);

    await app.close();
  });

  it('passes a custom next-up limit through', async () => {
    const { app, deps } = createApp();
    deps.playbackService.getNextUp.mockResolvedValue([]);

    const response = await app.inject({ method: 'GET', url: '/api/playback/next-up?limit=5' });

    expect(response.statusCode).toBe(200);
    expect(deps.playbackService.getNextUp).toHaveBeenCalledWith(5);

    await app.close();
  });

  it('uses custom continue-watching limit from query string', async () => {
    const { app, deps } = createApp();
    deps.playbackService.getContinueWatching.mockResolvedValue([]);

    const response = await app.inject({
      method: 'GET',
      url: '/api/playback/continue-watching?limit=5',
    });

    expect(response.statusCode).toBe(200);
    expect(deps.playbackService.getContinueWatching).toHaveBeenCalledWith(5);

    await app.close();
  });

  it('persists playback progress heartbeats', async () => {
    const { app, deps } = createApp();
    deps.playbackService.recordHeartbeat.mockResolvedValue({
      mediaType: 'MOVIE',
      mediaId: 1,
      userId: 'lan-default',
      position: 120,
      duration: 600,
      progress: 0.2,
      isWatched: false,
      lastWatched: '2026-03-05T00:00:00.000Z',
    });

    const response = await app.inject({
      method: 'POST',
      url: '/api/playback/progress',
      payload: {
        type: 'movie',
        mediaId: 1,
        position: 120,
        duration: 600,
      },
    });

    expect(response.statusCode).toBe(200);
    expect(response.json().data.progress).toBe(0.2);
    expect(deps.playbackService.recordHeartbeat).toHaveBeenCalledWith({
      mediaType: 'MOVIE',
      mediaId: 1,
      userId: undefined,
      position: 120,
      duration: 600,
    });

    await app.close();
  });

  it('serves subtitle sidecar files', async () => {
    const subtitleFile = path.join(tempDir, 'movie.en.srt');
    await fs.writeFile(subtitleFile, '1\n00:00:01,000 --> 00:00:03,000\nHello\n');

    const { app, deps } = createApp();
    deps.playbackService.resolveSubtitleTrack.mockResolvedValue({
      id: 99,
      filePath: subtitleFile,
      format: 'srt',
      languageCode: 'en',
      isForced: false,
      isHi: false,
    });

    const response = await app.inject({
      method: 'GET',
      url: '/api/playback/subtitles/99',
    });

    expect(response.statusCode).toBe(200);
    expect(response.headers['content-type']).toContain('application/x-subrip');
    expect(response.body).toContain('Hello');
    expect(deps.playbackService.resolveSubtitleTrack).toHaveBeenCalledWith(99);

    await app.close();
  });

  it('marks a movie watched and unwatched through one route', async () => {
    const { app, deps } = createApp({
      playbackService: {
        markWatched: vi.fn(async (input: Record<string, unknown>) => ({
          mediaType: 'MOVIE', mediaId: input.mediaId, userId: 'lan-default',
          position: 5400, duration: 5400, progress: 1, isWatched: true,
          lastWatched: '2026-11-08T12:00:00.000Z',
        })),
        markUnwatched: vi.fn(async (input: Record<string, unknown>) => ({
          mediaType: 'MOVIE', mediaId: input.mediaId, userId: 'lan-default',
          position: 0, duration: 5400, progress: 0, isWatched: false,
          lastWatched: '2026-11-08T12:00:00.000Z',
        })),
      },
    });

    const watched = await app.inject({
      method: 'POST',
      url: '/api/playback/382/watched?type=movie',
      payload: { watched: true },
    });
    expect(watched.statusCode).toBe(200);
    expect(watched.json().data.isWatched).toBe(true);
    expect(deps.playbackService.markWatched).toHaveBeenCalledWith(
      expect.objectContaining({ mediaType: 'MOVIE', mediaId: 382 }),
    );

    const unwatched = await app.inject({
      method: 'POST',
      url: '/api/playback/382/watched?type=movie',
      payload: { watched: false },
    });
    expect(unwatched.json().data.isWatched).toBe(false);
    expect(deps.playbackService.markUnwatched).toHaveBeenCalled();

    await app.close();
  });

  it('returns validation error when playback service is missing', async () => {
    const consoleSpy = vi.spyOn(console, 'error').mockImplementation(() => {});
    const app = Fastify();
    app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
    registerPlaybackRoutes(app, { prisma: {} as any });

    const response = await app.inject({
      method: 'GET',
      url: '/api/playback/1?type=movie',
    });

    expect(response.statusCode).toBe(422);
    expect(response.json().error.code).toBe('VALIDATION_ERROR');

    await app.close();
    consoleSpy.mockRestore();
  });
});

describe('series/season watched routes', () => {
  function fakeDrizzle(episodeIds: number[]) {
    const written: Array<Record<string, unknown>> = [];
    const rows = episodeIds.map((id) => ({ id }));
    let columns: Record<string, unknown> | null = null;
    const chain: any = {
      from: () => chain,
      innerJoin: () => chain,
      where: () => chain,
      limit: async () => [] as Array<Record<string, unknown>>,
      then: (resolve: (rows: Array<Record<string, unknown>>) => unknown) =>
        resolve(columns && 'id' in columns ? rows : []),
    };
    const drizzle = {
      select: (selected: Record<string, unknown>) => {
        columns = selected;
        return chain;
      },
      insert: () => ({
        values: (values: Record<string, unknown>) => ({
          onConflictDoUpdate: async () => {
            written.push(values);
          },
        }),
      }),
    };
    return { drizzle, written };
  }

  it('marks every downloaded episode of a series watched', async () => {
    const { drizzle, written } = fakeDrizzle([11, 12]);
    const { app } = createApp({ prisma: { drizzle } });

    const response = await app.inject({
      method: 'POST',
      url: '/api/playback/series/7/watched',
      payload: { watched: true },
    });

    expect(response.statusCode).toBe(200);
    expect(response.json().data).toMatchObject({ seriesId: 7, watched: true, episodes: 2 });
    expect(written).toHaveLength(2);
    expect(written[0]).toMatchObject({ mediaId: 11, isWatched: true, progress: 1 });
    expect(written[1]).toMatchObject({ mediaId: 12, isWatched: true, progress: 1 });
  });

  it('marks every downloaded episode of a season unwatched', async () => {
    const { drizzle, written } = fakeDrizzle([21]);
    const { app } = createApp({ prisma: { drizzle } });

    const response = await app.inject({
      method: 'POST',
      url: '/api/playback/season/3/watched',
      payload: { watched: false },
    });

    expect(response.statusCode).toBe(200);
    expect(response.json().data).toMatchObject({ seasonId: 3, watched: false, episodes: 1 });
    expect(written[0]).toMatchObject({ mediaId: 21, isWatched: false, progress: 0, position: 0 });
  });

  it('rejects a non-positive season id', async () => {
    const { app } = createApp({ prisma: { drizzle: {} } });
    const response = await app.inject({
      method: 'POST',
      url: '/api/playback/season/0/watched',
      payload: { watched: true },
    });
    expect(response.statusCode).toBe(422);
  });
});
