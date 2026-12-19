import fs from 'node:fs/promises';
import path from 'node:path';
import type { FastifyInstance } from 'fastify';
import { sendSuccess } from '../contracts';
import { ValidationError } from '../../errors/domainErrors';
import { assertFound, parseIdParam } from '../routeUtils';
import { isPathWithinRoots } from '../utils/pathValidation';
import { ExistingLibraryScanner } from '../../services/ExistingLibraryScanner';
import { SubtitleVariantRepository } from '../../repositories/SubtitleVariantRepository';
import type { ApiDependencies } from '../types';

const LINKABLE_VIDEO_EXTENSIONS = new Set([
  '.mkv',
  '.mp4',
  '.avi',
  '.ts',
  '.m4v',
  '.mov',
  '.wmv',
]);

interface MediaRoots {
  movieRoot: string;
  tvRoot: string;
  all: string[];
}

async function resolveMediaRoots(deps: ApiDependencies): Promise<MediaRoots> {
  const settings = deps.settingsService ? await deps.settingsService.get() : null;
  const mediaManagement = ((settings as any)?.mediaManagement ?? {}) as Record<string, unknown>;
  const movieRoot = typeof mediaManagement.movieRootFolder === 'string' ? mediaManagement.movieRootFolder : '';
  const tvRoot = typeof mediaManagement.tvRootFolder === 'string' ? mediaManagement.tvRootFolder : '';
  const adultRoot = typeof mediaManagement.adultRootFolder === 'string' ? mediaManagement.adultRootFolder : '';
  return {
    movieRoot,
    tvRoot,
    all: [movieRoot, tvRoot, adultRoot].filter(value => value.length > 0),
  };
}

/**
 * Owner console #4 (2026-12-19): the path must be inside a configured media root, and its
 * symlink-resolved real path must stay inside a root too. Unlike the older routes (audit F-01/F-03,
 * not changed in this program) this check looks through symlinks before anything is deleted.
 */
async function assertRealPathInsideRoots(
  candidate: string,
  roots: string[],
  what: string,
): Promise<string> {
  if (!isPathWithinRoots(candidate, roots)) {
    throw new ValidationError(`${what} must be inside a configured media root folder`);
  }
  let realCandidate: string;
  try {
    realCandidate = await fs.realpath(candidate);
  } catch {
    throw new ValidationError(`${what} does not exist`);
  }
  const realRoots: string[] = [];
  for (const root of roots) {
    try {
      realRoots.push(await fs.realpath(root));
    } catch {
      // A configured root that does not exist cannot contain anything.
    }
  }
  if (!isPathWithinRoots(realCandidate, realRoots)) {
    throw new ValidationError(`${what} resolves outside the configured media root folders`);
  }
  return realCandidate;
}

async function findDuplicateMovieFiles(
  deps: ApiDependencies,
): Promise<Array<{ label: string; files: string[] }>> {
  const prisma = deps.prisma as any;
  const variants: Array<{ movieId: number | null; path: string | null }> =
    (await prisma.mediaFileVariant?.findMany?.({
      where: { mediaType: 'MOVIE' },
      select: { movieId: true, path: true },
    })) ?? [];
  const byMovie = new Map<number, string[]>();
  for (const variant of variants) {
    if (!variant.movieId || !variant.path) continue;
    const list = byMovie.get(variant.movieId) ?? [];
    list.push(variant.path);
    byMovie.set(variant.movieId, list);
  }
  const duplicateIds = [...byMovie.entries()]
    .filter(([, files]) => files.length > 1)
    .map(([id]) => id);
  if (duplicateIds.length === 0) return [];
  const movies: Array<{ id: number; title: string; year: number | null }> =
    (await prisma.movie?.findMany?.({
      where: { id: { in: duplicateIds } },
      select: { id: true, title: true, year: true },
    })) ?? [];
  const labelById = new Map(movies.map(movie => [movie.id, movie.year ? `${movie.title} (${movie.year})` : movie.title]));
  return duplicateIds
    .map(id => ({
      label: labelById.get(id) ?? `Movie ${id}`,
      files: (byMovie.get(id) ?? []).sort(),
    }))
    .sort((a, b) => a.label.localeCompare(b.label));
}

async function findUnknownMovieFolders(
  deps: ApiDependencies,
  movieRoot: string,
): Promise<Array<{ title: string; files: string[] }>> {
  if (!movieRoot) return [];
  try {
    const scan = await new ExistingLibraryScanner().scan(movieRoot);
    const prisma = deps.prisma as any;
    const movies: Array<{ path: string | null }> = (await prisma.movie?.findMany?.({ select: { path: true } })) ?? [];
    const variants: Array<{ path: string | null }> =
      (await prisma.mediaFileVariant?.findMany?.({ where: { mediaType: 'MOVIE' }, select: { path: true } })) ?? [];
    const known = new Set<string>();
    for (const row of [...movies, ...variants]) {
      if (row.path) known.add(path.resolve(row.path));
    }
    const unknown: Array<{ title: string; files: string[] }> = [];
    for (const folder of scan.folders) {
      const files = folder.files
        .map(file => file.path)
        .filter(filePath => !known.has(path.resolve(filePath)));
      if (files.length === 0) continue;
      unknown.push({
        title: folder.parsedTitle ?? path.basename(folder.path),
        files: files.sort(),
      });
    }
    return unknown.sort((a, b) => a.title.localeCompare(b.title));
  } catch (error) {
    console.warn('[Library] Could not list unknown movie folders:', error);
    return [];
  }
}

export function registerLibraryRoutes(
  app: FastifyInstance,
  deps: ApiDependencies,
): void {
  app.post('/api/library/scan', async (_request, reply) => {
    if (!deps.libraryScanService) {
      return reply.code(500).send({ ok: false, error: 'Library scan service is not configured' });
    }

    const settings = deps.settingsService ? await deps.settingsService.get() : null;
    const movieRootFolder = (settings as any)?.mediaManagement?.movieRootFolder ?? '';
    const tvRootFolder = (settings as any)?.mediaManagement?.tvRootFolder ?? '';

    const result = await deps.libraryScanService.scanAll({ movieRootFolder, tvRootFolder });

    return sendSuccess(reply, result);
  });

  // --- Owner console #4 (2026-12-19): the SPA's Rescan / Delete-duplicate / Add-link buttons
  // --- called routes that never existed (404). Shapes follow the SPA's MoviesLibraryPage /
  // --- SeriesLibraryPage usage.

  app.post('/api/library/rescan/movies', async (_request, reply) => {
    if (!deps.libraryScanService?.scanAll) {
      throw new ValidationError('Library scan service is not configured');
    }
    const roots = await resolveMediaRoots(deps);
    if (!roots.movieRoot) {
      throw new ValidationError('Movie root folder is not configured');
    }
    const scan = await deps.libraryScanService.scanAll({
      movieRootFolder: roots.movieRoot,
      tvRootFolder: '',
    });
    const [duplicates, unknownMovies] = await Promise.all([
      findDuplicateMovieFiles(deps),
      findUnknownMovieFolders(deps, roots.movieRoot),
    ]);
    return sendSuccess(reply, {
      filesLinked: scan.moviesAdded,
      staleCleared: scan.moviesMissing,
      skipped: scan.tvEpisodesUnregistered ?? 0,
      duplicates,
      unknownMovies,
      durationMs: scan.durationMs,
    });
  });

  app.post('/api/library/rescan/tv', async (_request, reply) => {
    if (!deps.libraryScanService?.scanAll) {
      throw new ValidationError('Library scan service is not configured');
    }
    const roots = await resolveMediaRoots(deps);
    if (!roots.tvRoot) {
      throw new ValidationError('TV root folder is not configured');
    }
    const scan = await deps.libraryScanService.scanAll({
      movieRootFolder: '',
      tvRootFolder: roots.tvRoot,
    });
    return sendSuccess(reply, {
      filesLinked: scan.tvEpisodesAdded,
      staleCleared: scan.tvEpisodesMissing,
      skipped: scan.tvEpisodesUnregistered ?? 0,
      duplicates: [],
      unknownMovies: [],
      durationMs: scan.durationMs,
    });
  });

  app.delete('/api/library/file', {
    schema: {
      body: {
        type: 'object',
        required: ['path'],
        properties: {
          path: { type: 'string', minLength: 1 },
        },
      },
    },
  }, async (request, reply) => {
    const body = (request.body ?? {}) as { path?: string };
    const candidate = typeof body.path === 'string' ? body.path.trim() : '';
    if (!candidate) {
      throw new ValidationError('path is required');
    }
    const roots = await resolveMediaRoots(deps);
    if (roots.all.length === 0) {
      throw new ValidationError('No media root folders are configured');
    }
    const realPath = await assertRealPathInsideRoots(candidate, roots.all, 'File');
    const prisma = deps.prisma as any;
    // The DB stores the configured-root form (e.g. /data/Movies/... where /data is a symlink), so
    // match either spelling of the same file.
    const variant = await prisma.mediaFileVariant?.findFirst?.({
      where: { OR: [{ path: candidate }, { path: realPath }] },
      select: { id: true, mediaType: true, movieId: true, episodeId: true, path: true },
    });
    if (!variant) {
      throw new ValidationError('File is not a registered library file');
    }
    const ownerFilter = variant.movieId
      ? { movieId: variant.movieId }
      : variant.episodeId
        ? { episodeId: variant.episodeId }
        : null;
    if (ownerFilter) {
      const siblings = (await prisma.mediaFileVariant?.count?.({
        where: { ...ownerFilter, mediaType: variant.mediaType },
      })) ?? 0;
      if (siblings <= 1) {
        throw new ValidationError(
          'Refusing to delete the only file for this title — delete the title instead',
        );
      }
    }
    const stat = await fs.stat(realPath).catch(() => null);
    if (!stat?.isFile()) {
      throw new ValidationError('File does not exist');
    }
    await fs.unlink(realPath);
    await prisma.mediaFileVariant.delete({ where: { id: variant.id } });
    return sendSuccess(reply, { deleted: true, path: candidate, variantId: variant.id });
  });

  app.post('/api/library/link-movie', {
    schema: {
      body: {
        type: 'object',
        required: ['movieId', 'path'],
        properties: {
          movieId: { type: ['number', 'string'] },
          path: { type: 'string', minLength: 1 },
        },
      },
    },
  }, async (request, reply) => {
    const body = (request.body ?? {}) as { movieId?: number | string; path?: string };
    const movieId = parseIdParam(String(body.movieId ?? ''), 'movie');
    const candidate = typeof body.path === 'string' ? body.path.trim() : '';
    if (!candidate) {
      throw new ValidationError('path is required');
    }
    const prisma = deps.prisma as any;
    const movie = await prisma.movie?.findUnique?.({
      where: { id: movieId },
      select: { id: true, title: true, path: true },
    });
    assertFound(movie, `Movie ${movieId} not found`);
    const roots = await resolveMediaRoots(deps);
    if (!roots.movieRoot) {
      throw new ValidationError('Movie root folder is not configured');
    }
    const realPath = await assertRealPathInsideRoots(candidate, [roots.movieRoot], 'File');
    if (!LINKABLE_VIDEO_EXTENSIONS.has(path.extname(realPath).toLowerCase())) {
      throw new ValidationError('Only video files can be linked to a movie');
    }
    const stat = await fs.stat(realPath);
    if (!stat.isFile()) {
      throw new ValidationError('path must be a video file');
    }
    // Keep the configured-root spelling (e.g. /data/Movies/...) in the DB, like existing rows.
    const resolvedCandidate = path.resolve(candidate);
    const folder = path.dirname(resolvedCandidate);
    await prisma.movie.update({ where: { id: movieId }, data: { path: folder } });
    const variantRepo = new SubtitleVariantRepository(prisma);
    await variantRepo.upsertVariant({
      mediaType: 'MOVIE',
      movieId,
      path: resolvedCandidate,
      fileSize: Number(stat.size),
    });
    return sendSuccess(reply, {
      linked: true,
      movieId,
      path: resolvedCandidate,
      moviePath: folder,
    });
  });
}
