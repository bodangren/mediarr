import { describe, expect, it, vi, beforeEach, afterEach } from 'vitest';
import Fastify from 'fastify';
import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { registerApiErrorHandler } from '../errors';
import { registerLibraryRoutes } from './libraryRoutes';
import type { ApiDependencies } from '../types';

// Owner console #4 (2026-12-19): the SPA's Rescan / Delete-duplicate / Add-link buttons called
// routes that never existed (404). These tests pin the new contracts and the safety rules of the
// new library/file + library/link-movie routes (media roots, symlink escapes, refusing to delete
// the only file of a title).

let tmpRoot: string;
let movieRoot: string;

async function makeMovieFile(relative: string): Promise<string> {
  const target = path.join(movieRoot, relative);
  await fs.mkdir(path.dirname(target), { recursive: true });
  await fs.writeFile(target, 'not really a video');
  return target;
}

function createApp(overrides: {
  prisma?: Record<string, any>;
  scanSummary?: Record<string, unknown>;
  scanAll?: ReturnType<typeof vi.fn>;
} = {}) {
  const prisma = overrides.prisma ?? {};
  const scanAll =
    overrides.scanAll ??
    vi.fn(async () => ({
      moviesAdded: 2,
      moviesMissing: 1,
      tvEpisodesAdded: 3,
      tvEpisodesMissing: 4,
      subtitleFilesDetected: 0,
      durationMs: 12,
      tvEpisodesUnregistered: 5,
      ...(overrides.scanSummary ?? {}),
    }));
  const settingsService = {
    get: vi.fn(async () => ({
      mediaManagement: {
        movieRootFolder: movieRoot,
        tvRootFolder: path.join(tmpRoot, 'TV'),
        adultRootFolder: '',
      },
      torrentLimits: { completeDirectory: '' },
    })),
  };
  const deps = {
    prisma,
    settingsService,
    libraryScanService: { scanAll },
  } as unknown as ApiDependencies;
  const app = Fastify();
  app.setErrorHandler((error, request, reply) =>
    registerApiErrorHandler(request, reply, error),
  );
  registerLibraryRoutes(app, deps);
  return { app, prisma, scanAll, settingsService };
}

beforeEach(async () => {
  tmpRoot = await fs.mkdtemp(path.join(os.tmpdir(), 'mediarr-library-'));
  movieRoot = path.join(tmpRoot, 'Movies');
  await fs.mkdir(movieRoot, { recursive: true });
});

afterEach(async () => {
  await fs.rm(tmpRoot, { recursive: true, force: true });
});

describe('POST /api/library/rescan/movies + /tv', () => {
  it('rescans only the movie root and reports the SPA shape', async () => {
    const { app, scanAll } = createApp({
      prisma: {
        movie: { findMany: vi.fn(async () => []) },
        mediaFileVariant: { findMany: vi.fn(async () => []) },
      },
    });

    const response = await app.inject({ method: 'POST', url: '/api/library/rescan/movies' });

    expect(response.statusCode).toBe(200);
    expect(scanAll).toHaveBeenCalledWith({ movieRootFolder: movieRoot, tvRootFolder: '' });
    const data = response.json().data;
    expect(data.filesLinked).toBe(2);
    expect(data.staleCleared).toBe(1);
    expect(data.skipped).toBe(5);
    expect(data.duplicates).toEqual([]);
    expect(data.unknownMovies).toEqual([]);
  });

  it('lists movies with more than one file as duplicates', async () => {
    const { app } = createApp({
      prisma: {
        movie: {
          findMany: vi.fn(async () => [{ id: 7, title: 'Alien: Earth', year: 2025 }]),
        },
        mediaFileVariant: {
          findMany: vi.fn(async () => [
            { movieId: 7, path: '/data/Movies/Alien Earth/a.mkv' },
            { movieId: 7, path: '/data/Movies/Alien Earth/b.mkv' },
          ]),
        },
      },
    });

    const response = await app.inject({ method: 'POST', url: '/api/library/rescan/movies' });

    expect(response.statusCode).toBe(200);
    expect(response.json().data.duplicates).toEqual([
      { label: 'Alien: Earth (2025)', files: ['/data/Movies/Alien Earth/a.mkv', '/data/Movies/Alien Earth/b.mkv'] },
    ]);
  });

  it('lists video files in the movie root that no movie/variant claims as unknown movies', async () => {
    const file = await makeMovieFile('Some Unknown Film (1999)/Some.Unknown.Film.1999.mkv');
    const knownFile = await makeMovieFile('Known Film (2000)/Known.Film.2000.mkv');
    const { app } = createApp({
      prisma: {
        movie: { findMany: vi.fn(async () => [{ path: path.dirname(knownFile) }, { path: knownFile }]) },
        mediaFileVariant: { findMany: vi.fn(async () => [{ path: knownFile }]) },
      },
    });

    const response = await app.inject({ method: 'POST', url: '/api/library/rescan/movies' });

    expect(response.statusCode).toBe(200);
    const unknown = response.json().data.unknownMovies as Array<{ title: string; files: string[] }>;
    expect(unknown).toHaveLength(1);
    expect(unknown[0]!.files).toContain(file);
  });

  it('rescans only the TV root for /tv and maps the episode counters', async () => {
    const { app, scanAll } = createApp();

    const response = await app.inject({ method: 'POST', url: '/api/library/rescan/tv' });

    expect(response.statusCode).toBe(200);
    const tvRoot = path.join(tmpRoot, 'TV');
    expect(scanAll).toHaveBeenCalledWith({ movieRootFolder: '', tvRootFolder: tvRoot });
    const data = response.json().data;
    expect(data.filesLinked).toBe(3);
    expect(data.staleCleared).toBe(4);
    expect(data.skipped).toBe(5);
  });
});

describe('DELETE /api/library/file', () => {
  function prismaWithVariant(overrides: { siblings?: number; variantFound?: boolean } = {}) {
    const file = path.join(movieRoot, 'Alien Earth (2025)', 'b.mkv');
    return {
      file,
      prisma: {
        mediaFileVariant: {
          findFirst: vi.fn(async () =>
            overrides.variantFound === false
              ? null
              : { id: 31, mediaType: 'MOVIE', movieId: 7, episodeId: null, path: file },
          ),
          count: vi.fn(async () => overrides.siblings ?? 2),
          delete: vi.fn(async () => ({ id: 31 })),
        },
      },
    };
  }

  it('deletes a duplicate library file and its variant row', async () => {
    const { file, prisma } = prismaWithVariant();
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, 'video');
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'DELETE',
      url: '/api/library/file',
      payload: { path: file },
    });

    expect(response.statusCode).toBe(200);
    expect(response.json().data.deleted).toBe(true);
    expect(prisma.mediaFileVariant.delete).toHaveBeenCalledWith({ where: { id: 31 } });
    await expect(fs.stat(file)).rejects.toThrow();
  });

  it('refuses to delete the only file of a title', async () => {
    const { file, prisma } = prismaWithVariant({ siblings: 1 });
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, 'video');
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'DELETE',
      url: '/api/library/file',
      payload: { path: file },
    });

    expect(response.statusCode).toBe(422);
    expect(response.json().error.message).toContain('only file');
    expect(prisma.mediaFileVariant.delete).not.toHaveBeenCalled();
    await expect(fs.stat(file)).resolves.toBeTruthy();
  });

  it('rejects a path outside the configured media roots', async () => {
    const { prisma } = prismaWithVariant();
    const outside = path.join(tmpRoot, 'outside.txt');
    await fs.writeFile(outside, 'keep me');
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'DELETE',
      url: '/api/library/file',
      payload: { path: outside },
    });

    expect(response.statusCode).toBe(422);
    expect(response.json().error.message).toContain('configured media root');
    await expect(fs.stat(outside)).resolves.toBeTruthy();
    expect(prisma.mediaFileVariant.delete).not.toHaveBeenCalled();
  });

  it('rejects a symlink inside the library that points outside the roots', async () => {
    const { prisma } = prismaWithVariant();
    const outsideDir = path.join(tmpRoot, 'outside');
    await fs.mkdir(outsideDir, { recursive: true });
    const outsideFile = path.join(outsideDir, 'victim.txt');
    await fs.writeFile(outsideFile, 'keep me');
    const linkPath = path.join(movieRoot, 'Alien Earth (2025)', 'link.mkv');
    await fs.mkdir(path.dirname(linkPath), { recursive: true });
    await fs.symlink(outsideFile, linkPath);
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'DELETE',
      url: '/api/library/file',
      payload: { path: linkPath },
    });

    expect(response.statusCode).toBe(422);
    expect(response.json().error.message).toContain('resolves outside');
    await expect(fs.stat(outsideFile)).resolves.toBeTruthy();
    expect(prisma.mediaFileVariant.delete).not.toHaveBeenCalled();
  });

  it('rejects a file that is not a registered library variant', async () => {
    const { file } = prismaWithVariant();
    const { prisma } = prismaWithVariant({ variantFound: false });
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, 'video');
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'DELETE',
      url: '/api/library/file',
      payload: { path: file },
    });

    expect(response.statusCode).toBe(422);
    expect(response.json().error.message).toContain('not a registered library file');
    await expect(fs.stat(file)).resolves.toBeTruthy();
  });
});

describe('POST /api/library/link-movie', () => {
  function prismaForMovie() {
    return {
      movie: {
        findUnique: vi.fn(async () => ({ id: 42, title: 'Unlinked Film', path: null })),
        update: vi.fn(async () => ({})),
      },
      mediaFileVariant: {
        findFirst: vi.fn(async () => null),
        create: vi.fn(async () => ({ id: 1, path: 'x' })),
        update: vi.fn(async () => ({ id: 1, path: 'x' })),
      },
      // SubtitleVariantRepository.upsertVariant goes through drizzle's insert chain.
      drizzle: {
        insert: vi.fn(() => ({
          values: vi.fn(() => ({
            onConflictDoUpdate: vi.fn(() => ({
              returning: vi.fn(async () => [{ id: 1, path: 'x' }]),
            })),
          })),
        })),
      },
    };
  }

  it('links a video file in the movie root to the movie and sets the folder as its path', async () => {
    const file = await makeMovieFile('Unlinked Film (2026)/Unlinked.Film.2026.1080p.mkv');
    const prisma = prismaForMovie();
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'POST',
      url: '/api/library/link-movie',
      payload: { movieId: 42, path: file },
    });

    expect(response.statusCode).toBe(200);
    const data = response.json().data;
    expect(data.linked).toBe(true);
    expect(data.moviePath).toBe(path.dirname(file));
    expect(prisma.movie.update).toHaveBeenCalledWith({
      where: { id: 42 },
      data: { path: path.dirname(file) },
    });
  });

  it('rejects a file outside the movie root', async () => {
    const outside = path.join(tmpRoot, 'elsewhere', 'film.mkv');
    await fs.mkdir(path.dirname(outside), { recursive: true });
    await fs.writeFile(outside, 'video');
    const prisma = prismaForMovie();
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'POST',
      url: '/api/library/link-movie',
      payload: { movieId: 42, path: outside },
    });

    expect(response.statusCode).toBe(422);
    expect(prisma.movie.update).not.toHaveBeenCalled();
  });

  it('rejects a non-video file', async () => {
    const txt = await makeMovieFile('Unlinked Film (2026)/notes.txt');
    const prisma = prismaForMovie();
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'POST',
      url: '/api/library/link-movie',
      payload: { movieId: 42, path: txt },
    });

    expect(response.statusCode).toBe(422);
    expect(response.json().error.message).toContain('Only video files');
    expect(prisma.movie.update).not.toHaveBeenCalled();
  });

  it('rejects an unknown movie', async () => {
    const file = await makeMovieFile('Unlinked Film (2026)/film.mkv');
    const prisma = {
      movie: { findUnique: vi.fn(async () => null), update: vi.fn() },
      mediaFileVariant: { findFirst: vi.fn(), create: vi.fn(), update: vi.fn() },
    };
    const { app } = createApp({ prisma });

    const response = await app.inject({
      method: 'POST',
      url: '/api/library/link-movie',
      payload: { movieId: 999, path: file },
    });

    expect(response.statusCode).toBe(404);
    expect(prisma.movie.update).not.toHaveBeenCalled();
  });
});

// Owner console #6 (2026-12-20; review #2.2): DELETE /api/movies/:id/files/:fileId — per-file
// delete by variant id (the SPA's movieApi declared it; the server had no route).
describe('DELETE /api/movies/:id/files/:fileId', () => {
  function prismaWithFile(overrides: { siblings?: number; found?: boolean; movieFound?: boolean } = {}) {
    const file = path.join(movieRoot, 'Alien Earth (2025)', 'b.mkv');
    return {
      file,
      prisma: {
        movie: {
          findUnique: vi.fn(async () => (overrides.movieFound === false ? null : { id: 7, title: 'Alien Earth' })),
        },
        mediaFileVariant: {
          findUnique: vi.fn(async () =>
            overrides.found === false
              ? null
              : { id: 31, movieId: 7, mediaType: 'MOVIE', path: file },
          ),
          count: vi.fn(async () => overrides.siblings ?? 2),
          delete: vi.fn(async () => ({ id: 31 })),
        },
      },
    };
  }

  it('deletes one duplicate file by variant id and reports it', async () => {
    const { file, prisma } = prismaWithFile();
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, 'video');
    const { app } = createApp({ prisma });

    const response = await app.inject({ method: 'DELETE', url: '/api/movies/7/files/31' });

    expect(response.statusCode).toBe(200);
    expect(response.json().data).toEqual({ deleted: true, movieId: 7, fileId: 31, path: file });
    expect(prisma.mediaFileVariant.delete).toHaveBeenCalledWith({ where: { id: 31 } });
    await expect(fs.stat(file)).rejects.toThrow();
  });

  it('refuses to delete the only file of the movie', async () => {
    const { file, prisma } = prismaWithFile({ siblings: 1 });
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, 'video');
    const { app } = createApp({ prisma });

    const response = await app.inject({ method: 'DELETE', url: '/api/movies/7/files/31' });

    expect(response.statusCode).toBe(422);
    expect(response.json().error.message).toContain('only file');
    expect(prisma.mediaFileVariant.delete).not.toHaveBeenCalled();
    await expect(fs.stat(file)).resolves.toBeTruthy();
  });

  it('404s for an unknown file, a file of another movie and an unknown movie', async () => {
    const { file, prisma } = prismaWithFile({ found: false });
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, 'video');
    const { app } = createApp({ prisma });

    expect((await app.inject({ method: 'DELETE', url: '/api/movies/7/files/31' })).statusCode).toBe(404);
    expect((await app.inject({ method: 'DELETE', url: '/api/movies/7/files/abc' })).statusCode).toBe(422);

    const otherPrisma = prismaWithFile();
    otherPrisma.prisma.mediaFileVariant.findUnique.mockResolvedValue({
      id: 31,
      movieId: 8,
      mediaType: 'MOVIE',
      path: file,
    } as never);
    const other = createApp({ prisma: otherPrisma.prisma });
    expect((await other.app.inject({ method: 'DELETE', url: '/api/movies/7/files/31' })).statusCode).toBe(404);

    const missingMovie = createApp({ prisma: prismaWithFile({ movieFound: false }).prisma });
    expect((await missingMovie.app.inject({ method: 'DELETE', url: '/api/movies/7/files/31' })).statusCode).toBe(404);
  });
});
