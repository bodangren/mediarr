import fs from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import Fastify from 'fastify';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerSystemRoutes } from './systemRoutes';

// Owner console #5 (2026-12-19): GET /api/system/storage lists every library root (Movies, TV,
// Adult, Music, YouTube, downloads), the DB size and the backups summary. The old
// /api/dashboard/disk-space covered only Movies and TV.

function createApp(deps: Partial<ApiDependencies> = {}) {
  const app = Fastify();
  app.setErrorHandler((error, request, reply) =>
    registerApiErrorHandler(request, reply, error));
  registerSystemRoutes(app, { prisma: {}, ...deps } as ApiDependencies);
  return app;
}

function settingsService(settings: Record<string, unknown>) {
  return {
    get: async () => settings,
  } as unknown as ApiDependencies['settingsService'];
}

describe('GET /api/system/storage', () => {
  let dir: string;
  let savedEnv: Record<string, string | undefined>;

  beforeEach(async () => {
    dir = await fs.mkdtemp(path.join(os.tmpdir(), 'storage-test-'));
    savedEnv = {
      DATABASE_URL: process.env.DATABASE_URL,
      MUSIC_DIR: process.env.MUSIC_DIR,
      YOUTUBE_DIR: process.env.YOUTUBE_DIR,
    };
  });

  afterEach(async () => {
    for (const [key, value] of Object.entries(savedEnv)) {
      if (value === undefined) delete process.env[key];
      else process.env[key] = value;
    }
    await fs.rm(dir, { recursive: true, force: true });
  });

  it('lists every configured root with df usage, DB size and the backups summary', async () => {
    const movies = path.join(dir, 'Movies');
    const tv = path.join(dir, 'TV');
    const adult = path.join(dir, 'Adult');
    const music = path.join(dir, 'Music');
    const youtube = path.join(dir, 'Youtube');
    const downloads = path.join(dir, 'downloads');
    for (const folder of [movies, tv, adult, music, youtube, downloads]) {
      await fs.mkdir(folder, { recursive: true });
    }
    const dbPath = path.join(dir, 'mediarr.db');
    await fs.writeFile(dbPath, Buffer.alloc(4096, 1));
    process.env.DATABASE_URL = `file:${dbPath}`;
    process.env.MUSIC_DIR = music;
    process.env.YOUTUBE_DIR = youtube;

    const backupDir = path.join(dir, 'backups');
    const app = createApp({
      settingsService: settingsService({
        mediaManagement: {
          movieRootFolder: movies,
          tvRootFolder: tv,
          adultRootFolder: adult,
        },
        // Incomplete == complete must be listed once.
        torrentLimits: {
          completeDirectory: downloads,
          incompleteDirectory: downloads,
        },
      }),
      backupService: {
        list: async () => [
          { path: path.join(backupDir, 'a.db'), size: 1000 },
          { path: path.join(backupDir, 'b.db'), size: 2000 },
        ],
      } as unknown as ApiDependencies['backupService'],
    });

    const response = await app.inject({ method: 'GET', url: '/api/system/storage' });
    expect(response.statusCode).toBe(200);
    const data = response.json().data;

    expect(data.roots.map((root: { label: string }) => root.label)).toEqual([
      'Movies',
      'TV Shows',
      'Adult',
      'Music',
      'YouTube',
      'Downloads',
    ]);
    for (const root of data.roots) {
      expect(root.exists).toBe(true);
      expect(typeof root.total).toBe('number');
      expect(typeof root.free).toBe('number');
      expect(typeof root.usedPercent).toBe('number');
      expect(root.total).toBeGreaterThan(0);
    }
    expect(data.db).toEqual({ path: dbPath, sizeBytes: 4096 });
    expect(data.backups).toEqual({ dir: backupDir, count: 2, sizeBytes: 3000 });
  });

  it('reports a missing root as not found, omits unconfigured roots and tolerates no backups', async () => {
    const missingMovies = path.join(dir, 'missing-movies');
    const missingMusic = path.join(dir, 'missing-music');
    const missingYoutube = path.join(dir, 'missing-youtube');
    process.env.DATABASE_URL = `file:${path.join(dir, 'nope.db')}`;
    process.env.MUSIC_DIR = missingMusic;
    process.env.YOUTUBE_DIR = missingYoutube;

    const app = createApp({
      settingsService: settingsService({
        mediaManagement: { movieRootFolder: missingMovies },
        torrentLimits: {},
      }),
    });

    const response = await app.inject({ method: 'GET', url: '/api/system/storage' });
    expect(response.statusCode).toBe(200);
    const data = response.json().data;

    expect(data.roots.map((root: { label: string }) => root.label)).toEqual([
      'Movies',
      'Music',
      'YouTube',
    ]);
    expect(data.roots[0]).toMatchObject({
      label: 'Movies',
      path: missingMovies,
      exists: false,
      total: null,
      free: null,
      usedPercent: null,
    });
    expect(data.roots[1]).toMatchObject({ label: 'Music', exists: false });
    expect(data.roots[2]).toMatchObject({ label: 'YouTube', exists: false });
    expect(data.db).toEqual({ path: path.join(dir, 'nope.db'), sizeBytes: null });
    expect(data.backups).toEqual({ dir: '/config/backups', count: 0, sizeBytes: 0 });
  });

  it('returns 422 when the settings service is not configured', async () => {
    const app = createApp({});
    const response = await app.inject({ method: 'GET', url: '/api/system/storage' });
    expect(response.statusCode).toBe(422);
  });
});
