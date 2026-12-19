import { describe, expect, it, vi } from 'vitest';
import Fastify from 'fastify';
import { registerApiErrorHandler } from '../errors';
import { registerMovieRoutes } from './movieRoutes';
import { registerSeriesRoutes } from './seriesRoutes';
import type { ApiDependencies } from '../types';

// Owner console #4 (2026-12-19): "fix match" — re-link a wrong metadata match to the right
// TMDB/TVDB id. Movie rematch updates identity + metadata only; series rematch also removes the
// old show's episodes and upserts the new show's episodes from metadata.

function createApp(register: (app: any, deps: ApiDependencies) => void, deps: Record<string, any>) {
  const app = Fastify();
  app.setErrorHandler((error, request, reply) =>
    registerApiErrorHandler(request, reply, error),
  );
  register(app, deps as unknown as ApiDependencies);
  return app;
}

describe('POST /api/movies/:id/rematch', () => {
  function deps(): Record<string, any> {
    return {
      prisma: {
        movie: {
          findUnique: vi.fn(async () => ({ id: 7, tmdbId: 1, title: 'Wrong Film' })),
          update: vi.fn(async () => ({})),
        },
      },
      metadataProvider: {
        getMediaDetails: vi.fn(async () => ({
          mediaType: 'MOVIE',
          tmdbId: 603,
          title: 'The Matrix',
          year: 1999,
          overview: 'Neo learns the truth.',
          imdbId: 'tt0133093',
          images: [
            { coverType: 'poster', url: 'https://image.tmdb.org/t/p/w500/poster.jpg' },
            { coverType: 'backdrop', url: 'https://image.tmdb.org/t/p/w1280/backdrop.jpg' },
          ],
        })),
      },
    };
  }

  it('updates the movie identity and metadata from the chosen TMDB id', async () => {
    const d = deps();
    const app = createApp(registerMovieRoutes, d);

    const response = await app.inject({
      method: 'POST',
      url: '/api/movies/7/rematch',
      payload: { tmdbId: 603 },
    });

    expect(response.statusCode).toBe(200);
    expect(d.metadataProvider.getMediaDetails).toHaveBeenCalledWith({
      mediaType: 'MOVIE',
      tmdbId: 603,
    });
    expect(d.prisma.movie.update).toHaveBeenCalledWith({
      where: { id: 7 },
      data: {
        tmdbId: 603,
        title: 'The Matrix',
        year: 1999,
        overview: 'Neo learns the truth.',
        imdbId: 'tt0133093',
        posterUrl: 'https://image.tmdb.org/t/p/w500/poster.jpg',
        backdropUrl: 'https://image.tmdb.org/t/p/w1280/backdrop.jpg',
      },
    });
    expect(response.json().data).toMatchObject({
      id: 7,
      title: 'The Matrix',
      tmdbId: 603,
    });
  });

  it('returns 404 for an unknown movie', async () => {
    const d = deps();
    d.prisma.movie.findUnique = vi.fn(async () => null);
    const app = createApp(registerMovieRoutes, d);

    const response = await app.inject({
      method: 'POST',
      url: '/api/movies/999/rematch',
      payload: { tmdbId: 603 },
    });

    expect(response.statusCode).toBe(404);
    expect(d.prisma.movie.update).not.toHaveBeenCalled();
  });

  it('rejects a non-positive tmdbId at the schema', async () => {
    const d = deps();
    const app = createApp(registerMovieRoutes, d);

    const response = await app.inject({
      method: 'POST',
      url: '/api/movies/7/rematch',
      payload: { tmdbId: 0 },
    });

    expect(response.statusCode).toBe(422);
    expect(d.metadataProvider.getMediaDetails).not.toHaveBeenCalled();
  });
});

describe('POST /api/series/:id/rematch', () => {
  function deps(): Record<string, any> {
    return {
      prisma: {
        series: {
          findUnique: vi.fn(async () => ({
            id: 5,
            tvdbId: 100,
            tmdbId: 200,
            title: 'Wrong Show',
            path: null,
          })),
          update: vi.fn(async () => ({})),
        },
        season: {
          upsert: vi.fn(async ({ create }: any) => ({ id: 500 + Number(create.seasonNumber) })),
        },
        episode: {
          findMany: vi.fn(async () => [
            { id: 61, tvdbId: 1001 },
            { id: 62, tvdbId: 1002 },
          ]),
          deleteMany: vi.fn(async () => ({ count: 1 })),
          upsert: vi.fn(async () => ({})),
          count: vi.fn(async () => 2),
        },
        mediaFileVariant: {
          findMany: vi.fn(async () => []),
        },
      },
      metadataProvider: {
        getSeriesDetails: vi.fn(async () => ({
          series: {
            tvdbId: 300,
            title: 'Right Show',
            year: 2020,
            overview: 'The right show.',
            network: 'HBO',
            images: [{ coverType: 'Poster', url: 'https://artworks.thetvdb.com/poster.jpg' }],
          },
          episodes: [
            {
              id: 9001,
              tvdbId: 9001,
              seasonNumber: 1,
              episodeNumber: 1,
              title: 'Pilot',
              airDateUtc: '2020-01-01',
            },
            {
              id: 9002,
              tvdbId: 1002,
              seasonNumber: 1,
              episodeNumber: 2,
              title: 'Kept Episode',
              airDateUtc: '2020-01-08',
            },
          ],
        })),
      },
    };
  }

  it('updates identity/metadata, removes the old show episodes and upserts the new ones', async () => {
    const d = deps();
    const app = createApp(registerSeriesRoutes, d);

    const response = await app.inject({
      method: 'POST',
      url: '/api/series/5/rematch',
      payload: { tvdbId: 300 },
    });

    expect(response.statusCode).toBe(200);
    expect(d.metadataProvider.getSeriesDetails).toHaveBeenCalledWith(300);
    expect(d.prisma.series.update).toHaveBeenCalledWith({
      where: { id: 5 },
      data: {
        tvdbId: 300,
        title: 'Right Show',
        year: 2020,
        overview: 'The right show.',
        network: 'HBO',
        posterUrl: 'https://artworks.thetvdb.com/poster.jpg',
      },
    });
    // Episode 61 (tvdbId 1001) is not part of the new show -> removed with its variants (cascade);
    // episode 62 shares tvdbId 1002 with a new episode -> kept and refreshed by the upsert.
    expect(d.prisma.episode.deleteMany).toHaveBeenCalledWith({
      where: { id: { in: [61] } },
    });
    expect(d.prisma.episode.upsert).toHaveBeenCalledTimes(2);
    expect(d.prisma.episode.upsert).toHaveBeenCalledWith(
      expect.objectContaining({ where: { tvdbId: 9001 } }),
    );
    expect(response.json().data).toMatchObject({
      id: 5,
      title: 'Right Show',
      tvdbId: 300,
      episodesUpdated: 2,
      episodesRemoved: 1,
    });
  });

  it('returns 404 for an unknown series', async () => {
    const d = deps();
    d.prisma.series.findUnique = vi.fn(async () => null);
    const app = createApp(registerSeriesRoutes, d);

    const response = await app.inject({
      method: 'POST',
      url: '/api/series/999/rematch',
      payload: { tvdbId: 300 },
    });

    expect(response.statusCode).toBe(404);
    expect(d.metadataProvider.getSeriesDetails).not.toHaveBeenCalled();
  });

  it('rejects a non-positive tvdbId at the schema', async () => {
    const d = deps();
    const app = createApp(registerSeriesRoutes, d);

    const response = await app.inject({
      method: 'POST',
      url: '/api/series/5/rematch',
      payload: { tvdbId: 0 },
    });

    expect(response.statusCode).toBe(422);
    expect(d.prisma.series.update).not.toHaveBeenCalled();
  });
});
