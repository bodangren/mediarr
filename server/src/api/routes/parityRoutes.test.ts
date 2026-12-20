import Fastify, { type FastifyInstance } from 'fastify';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerImportRoutes } from './importRoutes';
import { registerMovieRoutes } from './movieRoutes';
import { registerSeriesRoutes } from './seriesRoutes';

const mocks = vi.hoisted(() => ({ executeImport: vi.fn() }));

vi.mock('../../services/BulkImportService', () => ({
  BulkImportService: class {
    executeImport = mocks.executeImport;
  },
}));

function buildApp(
  register: (app: FastifyInstance, deps: ApiDependencies) => void,
  deps: Record<string, unknown>,
): FastifyInstance {
  const app = Fastify({ logger: false });
  app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
  register(app, deps as unknown as ApiDependencies);
  return app;
}

const apps: FastifyInstance[] = [];
function track(app: FastifyInstance): FastifyInstance {
  apps.push(app);
  return app;
}
afterEach(async () => {
  await Promise.all(apps.splice(0).map((app) => app.close()));
});

// Owner console #6 (2026-12-20; review #2.2): SPA routes that were declared but never registered.
describe('GET /api/series/root-folders', () => {
  it('mirrors the movies route: distinct top-level roots used by series', async () => {
    const app = track(buildApp(registerSeriesRoutes, {
      prisma: {
        drizzle: {
          select: () => ({
            from: async () => [
              { path: '/data/TV/Show A/Season 1' },
              { path: '/data/TV/Show B' },
              { path: '/tv/Other Show' },
              { path: null },
              { path: '' },
            ],
          }),
        },
      },
    }));

    const response = await app.inject({ method: 'GET', url: '/api/series/root-folders' });

    expect(response.statusCode).toBe(200);
    expect(response.json().data).toEqual({ rootFolders: ['/data', '/tv'] });
  });
});

describe('POST /api/movies/:id/refresh', () => {
  const refreshAll = vi.fn();
  const refreshSeries = vi.fn();
  const refreshMovie = vi.fn(async (id: number) => {
    if (id === 999) throw new Error('Movie 999 not found');
    return id === 1;
  });

  it('refreshes one movie and reports whether a row changed', async () => {
    const app = track(buildApp(registerMovieRoutes, {
      metadataRefreshService: { refreshAll, refreshMovie, refreshSeries },
    }));

    const changed = await app.inject({ method: 'POST', url: '/api/movies/1/refresh' });
    expect(changed.statusCode).toBe(200);
    expect(changed.json().data).toEqual({ success: true, movieId: 1, changed: true });

    const unchanged = await app.inject({ method: 'POST', url: '/api/movies/2/refresh' });
    expect(unchanged.json().data).toEqual({ success: true, movieId: 2, changed: false });
    expect(refreshMovie).toHaveBeenCalledWith(1);
    expect(refreshMovie).toHaveBeenCalledWith(2);
  });

  it('turns a missing movie into 404 and a bad id into 422', async () => {
    const app = track(buildApp(registerMovieRoutes, {
      metadataRefreshService: { refreshAll, refreshMovie, refreshSeries },
    }));

    const missing = await app.inject({ method: 'POST', url: '/api/movies/999/refresh' });
    expect(missing.statusCode).toBe(404);
    expect((await app.inject({ method: 'POST', url: '/api/movies/abc/refresh' })).statusCode).toBe(422);
  });
});

describe('POST /api/series/:id/refresh', () => {
  it('refreshes one series and 404s for a missing one', async () => {
    const refreshSeries = vi.fn(async (id: number) => {
      if (id === 999) throw new Error('Series 999 not found');
      return true;
    });
    const app = track(buildApp(registerSeriesRoutes, {
      metadataRefreshService: { refreshAll: vi.fn(), refreshMovie: vi.fn(), refreshSeries },
    }));

    const ok = await app.inject({ method: 'POST', url: '/api/series/6/refresh' });
    expect(ok.statusCode).toBe(200);
    expect(ok.json().data).toEqual({ success: true, seriesId: 6, changed: true });
    expect(refreshSeries).toHaveBeenCalledWith(6);
    expect((await app.inject({ method: 'POST', url: '/api/series/999/refresh' })).statusCode).toBe(404);
  });
});

describe('POST /api/import/series and /api/import/series/bulk', () => {
  const seriesItem = (matchId: number, path: string) => ({
    folderPath: '/data/downloads/complete/Show.S01',
    mediaType: 'series' as const,
    matchId,
    files: [{ path, size: 100, extension: '.mkv' }],
    renameFiles: true,
    rootFolderPath: '/data/TV',
    qualityProfileId: 1,
  });

  function importApp(): FastifyInstance {
    return track(buildApp(registerImportRoutes, {
      prisma: {},
      metadataProvider: { searchMedia: vi.fn() },
    }));
  }

  it('imports one series item through the same executeImport path', async () => {
    mocks.executeImport.mockReset();
    mocks.executeImport.mockResolvedValue([{ ok: true }]);
    const app = importApp();
    const item = seriesItem(6, '/data/downloads/complete/Show.S01/Show.S01E01.mkv');

    const response = await app.inject({ method: 'POST', url: '/api/import/series', payload: item });

    expect(response.statusCode).toBe(200);
    expect(response.json().data).toEqual([{ ok: true }]);
    expect(mocks.executeImport).toHaveBeenCalledWith([item]);
  });

  it('rejects a non-series item (422)', async () => {
    mocks.executeImport.mockReset();
    const app = importApp();
    const movieItem = { ...seriesItem(7, '/data/downloads/complete/Movie.mkv'), mediaType: 'movie' };

    const response = await app.inject({ method: 'POST', url: '/api/import/series', payload: movieItem });

    expect(response.statusCode).toBe(422);
    expect(mocks.executeImport).not.toHaveBeenCalled();
  });

  it('imports a bulk list and rejects empty or non-series lists', async () => {
    mocks.executeImport.mockReset();
    mocks.executeImport.mockResolvedValue([{ ok: true }, { ok: true }]);
    const app = importApp();
    const items = [
      seriesItem(6, '/data/downloads/complete/Show.S01/Show.S01E01.mkv'),
      seriesItem(6, '/data/downloads/complete/Show.S01/Show.S01E02.mkv'),
    ];

    const ok = await app.inject({ method: 'POST', url: '/api/import/series/bulk', payload: { items } });
    expect(ok.statusCode).toBe(200);
    expect(mocks.executeImport).toHaveBeenCalledWith(items);

    mocks.executeImport.mockReset();
    expect((await app.inject({ method: 'POST', url: '/api/import/series/bulk', payload: { items: [] } })).statusCode).toBe(422);
    const mixed = await app.inject({
      method: 'POST',
      url: '/api/import/series/bulk',
      payload: { items: [{ ...items[0], mediaType: 'movie' }] },
    });
    expect(mixed.statusCode).toBe(422);
    expect(mocks.executeImport).not.toHaveBeenCalled();
  });
});
