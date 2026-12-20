import Fastify from 'fastify';
import { describe, expect, it } from 'vitest';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerDiscoverRoutes } from './discoverRoutes';

function appFor(deps: Record<string, unknown>) {
  const app = Fastify({ logger: false });
  app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
  registerDiscoverRoutes(app, deps as unknown as ApiDependencies);
  return app;
}

// Owner console #6 (2026-12-20; review #13/#14): the SPA's discover API had no backend route.
describe('Discover movies routes', () => {
  it('proxies metadata search and maps to the DiscoverMovie shape with inLibrary', async () => {
    const calls: unknown[] = [];
    const app = appFor({
      metadataProvider: {
        searchMedia: async (req: unknown) => {
          calls.push(req);
          return [
            {
              mediaType: 'MOVIE',
              tmdbId: 603,
              title: 'The Matrix',
              year: 1999,
              overview: 'A computer hacker learns the truth.',
              images: [
                { coverType: 'poster', url: 'https://img.example/poster.jpg' },
                { coverType: 'backdrop', url: 'https://img.example/backdrop.jpg' },
              ],
            },
            { mediaType: 'MOVIE', tmdbId: 604, title: 'The Matrix Reloaded', year: 2003, overview: '', images: [] },
          ];
        },
      },
      prisma: { movie: { findMany: async () => [{ tmdbId: 603 }] } },
    });
    const res = await app.inject({ method: 'GET', url: '/api/discover/movies/search?query=matrix' });
    expect(res.statusCode).toBe(200);
    expect(calls).toEqual([{ term: 'matrix', mediaType: 'MOVIE' }]);
    const results = res.json().data.results;
    expect(results).toHaveLength(2);
    expect(results[0]).toEqual({
      id: 603,
      tmdbId: 603,
      title: 'The Matrix',
      year: 1999,
      overview: 'A computer hacker learns the truth.',
      posterUrl: 'https://img.example/poster.jpg',
      backdropUrl: 'https://img.example/backdrop.jpg',
      genres: [],
      ratings: { tmdb: 0 },
      releaseDate: '1999-01-01',
      inLibrary: true,
    });
    expect(results[1].inLibrary).toBe(false);
    await app.close();
  });

  it('lists a discover mode through the metadata provider', async () => {
    const modes: string[] = [];
    const app = appFor({
      metadataProvider: {
        searchMedia: async () => [],
        getMovieList: async (mode: string) => {
          modes.push(mode);
          return [
            {
              id: 550,
              title: 'Fight Club',
              overview: 'An insomniac office worker.',
              release_date: '1999-10-15',
              poster_path: '/p.jpg',
              backdrop_path: '/b.jpg',
              vote_average: 8.4,
            },
          ];
        },
      },
      prisma: { movie: { findMany: async () => [] } },
    });
    const res = await app.inject({ method: 'GET', url: '/api/discover/movies?mode=top-rated' });
    expect(res.statusCode).toBe(200);
    expect(modes).toEqual(['top-rated']);
    expect(res.json().data[0]).toEqual({
      id: 550,
      tmdbId: 550,
      title: 'Fight Club',
      year: 1999,
      overview: 'An insomniac office worker.',
      posterUrl: 'https://image.tmdb.org/t/p/w500/p.jpg',
      backdropUrl: 'https://image.tmdb.org/t/p/w1280/b.jpg',
      genres: [],
      ratings: { tmdb: 8.4 },
      releaseDate: '1999-10-15',
      inLibrary: false,
    });
    await app.close();
  });

  it('validates mode and reports a missing TMDB key as 502', async () => {
    const app = appFor({
      metadataProvider: {
        searchMedia: async () => [],
        getMovieList: async () => {
          throw new Error('TMDB API Key is missing. Please configure it in settings.');
        },
      },
      prisma: { movie: { findMany: async () => [] } },
    });
    expect((await app.inject({ method: 'GET', url: '/api/discover/movies?mode=bogus' })).statusCode).toBe(422);
    const noKey = await app.inject({ method: 'GET', url: '/api/discover/movies?mode=popular' });
    expect(noKey.statusCode).toBe(502);
    expect(noKey.json().error.code).toBe('PROVIDER_UNAVAILABLE');
    await app.close();
  });
});
