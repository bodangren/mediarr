import Fastify, { type FastifyInstance } from 'fastify';
import { afterEach, describe, expect, it } from 'vitest';
import * as schema from '../../db/schema';
import { isCutoffUnmet, pickBestVariant, qualityResolution } from '../../services/CutoffUnmet';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerCutoffUnmetRoutes } from './cutoffUnmetRoutes';

const profileHD = {
  id: 4,
  name: 'HD-1080p',
  cutoff: 9,
  items: [
    ...Array.from({ length: 9 }, () => ({ quality: { name: 'x', resolution: 0 } })),
    { quality: { name: 'HDTV-1080p', resolution: 1080 } },
  ],
};
const profileAny = {
  id: 1,
  name: 'Any',
  cutoff: 1,
  items: [
    { quality: { name: 'Unknown', resolution: 0 } },
    { quality: { name: 'SDTV', resolution: 480 } },
  ],
};

const apps: FastifyInstance[] = [];
function appWith(rows: {
  movies?: any[];
  episodes?: any[];
  series?: any[];
  variants?: any[];
  profiles?: any[];
}): FastifyInstance {
  const tables = new Map<unknown, unknown>([
    [schema.movies, rows.movies ?? []],
    [schema.qualityProfiles, rows.profiles ?? []],
    [schema.mediaFileVariants, rows.variants ?? []],
    [schema.episodes, rows.episodes ?? []],
    [schema.series, rows.series ?? []],
  ]);
  const db = { select: () => ({ from: async (table: unknown) => tables.get(table) ?? [] }) };
  const app = Fastify({ logger: false });
  app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
  registerCutoffUnmetRoutes(app, { prisma: { drizzle: db } } as unknown as ApiDependencies);
  apps.push(app);
  return app;
}
afterEach(async () => {
  await Promise.all(apps.splice(0).map((app) => app.close()));
});

// Owner console #6 (2026-12-20; review #19): real cutoff-unmet comparison + the two SPA routes.
describe('Cutoff-unmet comparison', () => {
  it('parses resolutions and compares against the profile cutoff item', () => {
    expect(qualityResolution('1080p')).toBe(1080);
    expect(qualityResolution('720P')).toBe(720);
    expect(qualityResolution('Bluray-2160p')).toBe(2160);
    expect(qualityResolution('')).toBe(0);
    expect(isCutoffUnmet('720p', profileHD)).toEqual({ unmet: true, current: '720p', cutoff: 'HDTV-1080p' });
    expect(isCutoffUnmet('1080p', profileHD)).toEqual({ unmet: false, current: '1080p', cutoff: 'HDTV-1080p' });
    expect(isCutoffUnmet('', profileHD)).toEqual({ unmet: false, current: 'Unknown', cutoff: 'HDTV-1080p' });
    expect(isCutoffUnmet('720p', profileAny).unmet).toBe(false);
    expect(isCutoffUnmet('240p', profileAny).unmet).toBe(true);
    expect(isCutoffUnmet('720p', undefined).unmet).toBe(false);
    expect(pickBestVariant([{ quality: '720p', id: 1 }, { quality: '1080p', id: 2 }])?.id).toBe(2);
  });
});

describe('GET /api/movies/cutoff-unmet + /api/episodes/cutoff-unmet', () => {
  it('lists only files below the cutoff with the SPA shapes', async () => {
    const app = appWith({
      profiles: [profileHD, profileAny],
      movies: [
        { id: 1, title: 'Low Movie', year: 2001, posterUrl: null, monitored: true, qualityProfileId: 4, path: '/data/Movies/Low' },
        { id: 2, title: 'High Movie', year: 2002, posterUrl: null, monitored: true, qualityProfileId: 4, path: '/data/Movies/High' },
        { id: 3, title: 'Unknown Movie', year: 2003, posterUrl: null, monitored: true, qualityProfileId: 4, path: '/data/Movies/Unknown' },
        { id: 4, title: 'Any Movie', year: 2004, posterUrl: null, monitored: false, qualityProfileId: 1, path: '/data/Movies/Any' },
        { id: 5, title: 'Missing Movie', year: 2005, posterUrl: null, monitored: true, qualityProfileId: 4, path: null },
      ],
      series: [{ id: 6, title: 'Show', monitored: true, qualityProfileId: 4 }],
      episodes: [
        { id: 21, seriesId: 6, seasonNumber: 1, episodeNumber: 1, title: 'Pilot', monitored: true, path: '/data/TV/Show/S01E01.mkv', airDateUtc: new Date('2020-01-01T00:00:00Z') },
        { id: 22, seriesId: 6, seasonNumber: 1, episodeNumber: 2, title: 'Good', monitored: true, path: '/data/TV/Show/S01E02.mkv', airDateUtc: null },
        { id: 23, seriesId: 6, seasonNumber: 1, episodeNumber: 3, title: 'Missing', monitored: true, path: null, airDateUtc: null },
      ],
      variants: [
        { id: 11, movieId: 1, episodeId: null, path: '/data/Movies/Low/low.mkv', fileSize: 1000, quality: '720p' },
        { id: 12, movieId: 2, episodeId: null, path: '/data/Movies/High/high.mkv', fileSize: 2000, quality: '1080p' },
        { id: 13, movieId: 3, episodeId: null, path: '/data/Movies/Unknown/u.mkv', fileSize: 3000, quality: '' },
        { id: 14, movieId: 4, episodeId: null, path: '/data/Movies/Any/a.mkv', fileSize: 4000, quality: '720p' },
        { id: 24, movieId: null, episodeId: 21, path: '/data/TV/Show/S01E01.mkv', fileSize: 500, quality: '720p' },
        { id: 25, movieId: null, episodeId: 22, path: '/data/TV/Show/S01E02.mkv', fileSize: 600, quality: '1080p' },
      ],
    });

    const movies = await app.inject({ method: 'GET', url: '/api/movies/cutoff-unmet' });
    expect(movies.statusCode).toBe(200);
    const movieBody = movies.json();
    expect(movieBody.data).toHaveLength(1);
    expect(movieBody.data[0]).toMatchObject({
      id: 1,
      movieId: 1,
      title: 'Low Movie',
      year: 2001,
      monitored: true,
      currentQuality: '720p',
      cutoffQuality: 'HDTV-1080p',
      qualityProfileId: 4,
      qualityProfileName: 'HD-1080p',
      fileId: 11,
      filePath: '/data/Movies/Low/low.mkv',
      fileSize: 1000,
    });

    const unmonitored = await app.inject({ method: 'GET', url: '/api/movies/cutoff-unmet?monitored=false' });
    expect(unmonitored.json().data).toEqual([]);

    const episodes = await app.inject({ method: 'GET', url: '/api/episodes/cutoff-unmet' });
    expect(episodes.statusCode).toBe(200);
    expect(episodes.json().data).toHaveLength(1);
    expect(episodes.json().data[0]).toMatchObject({
      id: 21,
      seriesId: 6,
      seriesTitle: 'Show',
      seasonNumber: 1,
      episodeNumber: 1,
      episodeTitle: 'Pilot',
      currentQuality: '720p',
      cutoffQuality: 'HDTV-1080p',
      airDate: '2020-01-01T00:00:00.000Z',
    });
  });
});
