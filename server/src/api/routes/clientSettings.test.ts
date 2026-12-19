import { describe, expect, it, vi } from 'vitest';
import Fastify from 'fastify';
import { registerApiErrorHandler } from '../errors';
import { registerOperationsRoutes } from './operationsRoutes';
import type { ApiDependencies } from '../types';

// Owner console #3 (2026-12-19): GET/PATCH /api/settings/client are the TV's redacted settings
// surface — no apiKeys/security/host/pathVisibility/update, no download directories, strict
// validation, and a speed-limit change is applied to the running torrent manager immediately.

const FULL_SETTINGS = {
  torrentLimits: {
    maxActiveDownloads: 3,
    maxActiveSeeds: 3,
    globalDownloadLimitKbps: null,
    globalUploadLimitKbps: null,
    incompleteDirectory: '/data/downloads/incomplete',
    completeDirectory: '/data/downloads/complete',
    seedRatioLimit: 0,
    seedTimeLimitMinutes: 0,
    seedLimitAction: 'pause',
  },
  schedulerIntervals: {
    rssSyncMinutes: 15,
    availabilityCheckMinutes: 30,
    torrentMonitoringSeconds: 5,
    wantedSearchMinutes: 60,
  },
  pathVisibility: { showDownloadPath: true, showMediaPath: true },
  apiKeys: {
    openSubtitlesApiKey: 'SECRET-OS-KEY',
    assrtApiToken: 'SECRET-ASSRT',
    subdlApiKey: null,
  },
  wantedLanguages: ['en'],
  host: { bindAddress: '0.0.0.0', port: 5174 },
  security: {
    authenticationRequired: false,
    authenticationMethod: 'none',
    apiKey: 'SECRET-API-KEY',
  },
  logging: { level: 'info', logToFile: true, logFilePath: '/config/mediarr.log' },
  update: { channel: 'stable', autoUpdateEnabled: false, mechanicsEnabled: false },
  mediaManagement: {
    movieRootFolder: '/data/Movies',
    tvRootFolder: '/data/TV',
    adultRootFolder: '/data/Adult',
    movieNamingPattern: '{Movie.Title}',
    seriesNamingPattern: '{Series.Title}',
  },
  streaming: {
    discoveryEnabled: true,
    discoveryServiceName: 'Mediarr',
    defaultUserId: 'lan-default',
    watchedThreshold: 0.9,
    subtitleDirectory: null,
  },
};

function createApp() {
  const settings: Record<string, any> = structuredClone(FULL_SETTINGS);
  const settingsService = {
    get: vi.fn(async () => structuredClone(settings)),
    update: vi.fn(async (partial: Record<string, any>) => {
      Object.assign(settings, structuredClone(partial));
      return structuredClone(settings);
    }),
  };
  const torrentManager = { setSpeedLimits: vi.fn() };
  const app = Fastify();
  const deps = {
    prisma: {},
    settingsService,
    torrentManager,
  } as unknown as ApiDependencies;
  app.setErrorHandler((error, request, reply) =>
    registerApiErrorHandler(request, reply, error),
  );
  registerOperationsRoutes(app, deps);
  return { app, settingsService, torrentManager, settings };
}

describe('GET /api/settings/client — redacted TV settings', () => {
  it('returns the TV-safe projection and never the secrets', async () => {
    const { app, settingsService } = createApp();

    const response = await app.inject({ method: 'GET', url: '/api/settings/client' });

    expect(response.statusCode).toBe(200);
    const data = response.json().data;
    expect(data.wantedLanguages).toEqual(['en']);
    expect(data.torrentLimits.maxActiveDownloads).toBe(3);
    expect(data.streaming.watchedThreshold).toBe(0.9);
    expect(data.mediaManagement.movieRootFolder).toBe('/data/Movies');
    expect(data.schedulerIntervals.rssSyncMinutes).toBe(15);
    expect(data.logging.level).toBe('info');
    expect(data.apiKeys).toBeUndefined();
    expect(data.security).toBeUndefined();
    expect(data.host).toBeUndefined();
    expect(data.pathVisibility).toBeUndefined();
    expect(data.update).toBeUndefined();
    expect(response.body).not.toContain('SECRET');
    expect(settingsService.update).not.toHaveBeenCalled();
  });
});

describe('PATCH /api/settings/client — TV-safe writes', () => {
  it('accepts wantedLanguages/torrentLimits/streaming and returns the redacted projection', async () => {
    const { app, settingsService } = createApp();

    const response = await app.inject({
      method: 'PATCH',
      url: '/api/settings/client',
      payload: {
        wantedLanguages: ['EN', 'zh-cn'],
        torrentLimits: { maxActiveDownloads: 5, globalDownloadLimitKbps: 5120 },
        streaming: { watchedThreshold: 0.85 },
      },
    });

    expect(response.statusCode).toBe(200);
    expect(settingsService.update).toHaveBeenCalledWith({
      wantedLanguages: ['en', 'zh-cn'],
      torrentLimits: { maxActiveDownloads: 5, globalDownloadLimitKbps: 5120 },
      streaming: { watchedThreshold: 0.85 },
    });
    const data = response.json().data;
    expect(data.wantedLanguages).toEqual(['en', 'zh-cn']);
    expect(data.torrentLimits.globalDownloadLimitKbps).toBe(5120);
    expect(data.streaming.watchedThreshold).toBe(0.85);
    expect(data.apiKeys).toBeUndefined();
    expect(response.body).not.toContain('SECRET');
  });

  it('applies a speed-limit change to the running torrent manager immediately', async () => {
    const { app, torrentManager } = createApp();

    const response = await app.inject({
      method: 'PATCH',
      url: '/api/settings/client',
      payload: { torrentLimits: { globalDownloadLimitKbps: 2048, globalUploadLimitKbps: null } },
    });

    expect(response.statusCode).toBe(200);
    expect(torrentManager.setSpeedLimits).toHaveBeenCalledWith({
      download: 2048 * 1024,
      upload: -1,
    });
  });

  it('does not touch the torrent manager when no speed limit changed', async () => {
    const { app, torrentManager } = createApp();

    const response = await app.inject({
      method: 'PATCH',
      url: '/api/settings/client',
      payload: { torrentLimits: { seedRatioLimit: 1.5 } },
    });

    expect(response.statusCode).toBe(200);
    expect(torrentManager.setSpeedLimits).not.toHaveBeenCalled();
  });

  it.each([
    ['apiKeys', { apiKeys: { openSubtitlesApiKey: 'new-key' } }],
    ['security', { security: { authenticationRequired: true } }],
    ['host', { host: { port: 8080 } }],
    ['update', { update: { channel: 'develop' } }],
    ['pathVisibility', { pathVisibility: { showMediaPath: false } }],
    ['mediaManagement', { mediaManagement: { movieRootFolder: '/' } }],
    ['logging', { logging: { level: 'debug' } }],
  ])('rejects a server-only section: %s', async (_name, payload) => {
    const { app, settingsService } = createApp();

    const response = await app.inject({
      method: 'PATCH',
      url: '/api/settings/client',
      payload,
    });

    expect(response.statusCode).toBe(422);
    expect(settingsService.update).not.toHaveBeenCalled();
  });

  it.each([
    ['complete directory', { torrentLimits: { completeDirectory: '/tmp' } }],
    ['incomplete directory', { torrentLimits: { incompleteDirectory: '/tmp' } }],
    ['negative download limit', { torrentLimits: { globalDownloadLimitKbps: -5 } }],
    ['zero active downloads', { torrentLimits: { maxActiveDownloads: 0 } }],
    ['bad seed action', { torrentLimits: { seedLimitAction: 'explode' } }],
    ['watched threshold above 1', { streaming: { watchedThreshold: 2 } }],
    ['subtitleDirectory', { streaming: { subtitleDirectory: '/srv/subtitles' } }],
    ['unknown streaming field', { streaming: { defaultUserId: 'x' } }],
    ['empty language', { wantedLanguages: [''] }],
    ['not a language code', { wantedLanguages: ['en; rm -rf /'] }],
    ['zero scheduler interval', { schedulerIntervals: { rssSyncMinutes: 0 } }],
  ])('rejects unsafe or invalid input: %s', async (_name, payload) => {
    const { app, settingsService } = createApp();

    const response = await app.inject({
      method: 'PATCH',
      url: '/api/settings/client',
      payload,
    });

    expect(response.statusCode).toBe(422);
    expect(settingsService.update).not.toHaveBeenCalled();
    // Nothing may have been written (the secret values are untouched too).
    expect(response.body).not.toContain('SECRET');
  });
});
