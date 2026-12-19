import { describe, expect, it, vi } from 'vitest';
import Fastify from 'fastify';
import { registerApiErrorHandler } from '../errors';
import { registerSubtitleRoutes } from './subtitleRoutes';
import type { ApiDependencies } from '../types';

// Owner console #3 (2026-12-19): GET/PUT /api/settings/subtitles give the TV the wanted-language
// priority and provider status, and accept provider keys write-only. Unlike the SPA's
// GET /api/subtitles/providers (audit F-05), a key is never echoed back.

function createApp() {
  const settings: Record<string, any> = {
    wantedLanguages: ['en'],
    apiKeys: {
      openSubtitlesApiKey: 'SECRET-OS-KEY',
      assrtApiToken: null,
      subdlApiKey: null,
    },
  };
  const settingsService = {
    get: vi.fn(async () => structuredClone(settings)),
    update: vi.fn(async (partial: Record<string, any>) => {
      if (partial.apiKeys) {
        settings.apiKeys = { ...settings.apiKeys, ...partial.apiKeys };
      }
      if (partial.wantedLanguages !== undefined) {
        settings.wantedLanguages = partial.wantedLanguages;
      }
      return structuredClone(settings);
    }),
  };
  const subtitleProviderFactory = {
    getProviderNames: vi.fn(() => ['opensubtitles', 'assrt', 'subdl', 'embedded']),
    isProviderAvailable: vi.fn((name: string) => name !== 'subdl'),
    getProviderUnavailableReason: vi.fn((name: string) =>
      name === 'subdl' ? 'No SubDL key configured' : null,
    ),
  };
  const app = Fastify();
  const deps = {
    prisma: {},
    settingsService,
    subtitleProviderFactory,
  } as unknown as ApiDependencies;
  app.setErrorHandler((error, request, reply) =>
    registerApiErrorHandler(request, reply, error),
  );
  registerSubtitleRoutes(app, deps);
  return { app, settingsService, subtitleProviderFactory, settings };
}

describe('GET /api/settings/subtitles', () => {
  it('returns wantedLanguages + provider status without ever echoing a key', async () => {
    const { app } = createApp();

    const response = await app.inject({ method: 'GET', url: '/api/settings/subtitles' });

    expect(response.statusCode).toBe(200);
    const data = response.json().data;
    expect(data.wantedLanguages).toEqual(['en']);
    const byId = Object.fromEntries(
      data.providers.map((p: Record<string, unknown>) => [p.id, p]),
    );
    expect(byId.opensubtitles).toMatchObject({
      name: 'OpenSubtitles',
      available: true,
      configured: true,
      status: 'active',
    });
    expect(byId.assrt).toMatchObject({
      name: 'ASSRT',
      available: true,
      configured: false,
      status: 'disabled',
    });
    expect(byId.subdl).toMatchObject({
      name: 'SubDL',
      available: false,
      configured: false,
      status: 'unavailable',
      unavailableReason: 'No SubDL key configured',
    });
    expect(byId.embedded).toMatchObject({
      available: true,
      configured: true,
      status: 'active',
    });
    expect(response.body).not.toContain('SECRET');
    expect(response.body).not.toContain('apiKey');
    expect(response.body).not.toContain('settings');
  });
});

describe('PUT /api/settings/subtitles', () => {
  it('sets the wanted language priority and a provider key, returning the redacted view', async () => {
    const { app, settingsService } = createApp();

    const response = await app.inject({
      method: 'PUT',
      url: '/api/settings/subtitles',
      payload: {
        wantedLanguages: ['EN', 'zh'],
        providers: { opensubtitles: 'NEW-OS-KEY', assrt: 'NEW-ASSRT-TOKEN' },
      },
    });

    expect(response.statusCode).toBe(200);
    expect(settingsService.update).toHaveBeenCalledWith({
      wantedLanguages: ['en', 'zh'],
      apiKeys: {
        openSubtitlesApiKey: 'NEW-OS-KEY',
        assrtApiToken: 'NEW-ASSRT-TOKEN',
      },
    });
    const data = response.json().data;
    expect(data.wantedLanguages).toEqual(['en', 'zh']);
    const byId = Object.fromEntries(
      data.providers.map((p: Record<string, unknown>) => [p.id, p]),
    );
    expect(byId.opensubtitles.configured).toBe(true);
    expect(byId.assrt.configured).toBe(true);
    expect(response.body).not.toContain('NEW-OS-KEY');
    expect(response.body).not.toContain('NEW-ASSRT-TOKEN');
    expect(response.body).not.toContain('SECRET');
  });

  it('clears a key when sent null or an empty string', async () => {
    const { app, settingsService } = createApp();

    const response = await app.inject({
      method: 'PUT',
      url: '/api/settings/subtitles',
      payload: { providers: { opensubtitles: null, assrt: '' } },
    });

    expect(response.statusCode).toBe(200);
    expect(settingsService.update).toHaveBeenCalledWith({
      apiKeys: { openSubtitlesApiKey: null, assrtApiToken: null },
    });
    const data = response.json().data;
    const byId = Object.fromEntries(
      data.providers.map((p: Record<string, unknown>) => [p.id, p]),
    );
    expect(byId.opensubtitles.configured).toBe(false);
    expect(byId.opensubtitles.status).toBe('disabled');
  });

  it('updates only wantedLanguages without touching keys', async () => {
    const { app, settingsService } = createApp();

    const response = await app.inject({
      method: 'PUT',
      url: '/api/settings/subtitles',
      payload: { wantedLanguages: ['en', 'zh'] },
    });

    expect(response.statusCode).toBe(200);
    expect(settingsService.update).toHaveBeenCalledWith({ wantedLanguages: ['en', 'zh'] });
  });

  it.each([
    ['unknown provider', { providers: { notreal: 'x' } }],
    ['embedded provider key', { providers: { embedded: 'x' } }],
    ['numeric key', { providers: { opensubtitles: 123 } }],
    ['blank key', { providers: { opensubtitles: '   ' } }],
    ['providers not an object', { providers: ['opensubtitles'] }],
    ['secret root field', { apiKeys: { openSubtitlesApiKey: 'x' } }],
    ['unknown root field', { security: { authenticationRequired: true } }],
    ['not a language code', { wantedLanguages: ['english!'] }],
    ['empty language', { wantedLanguages: [''] }],
  ])('rejects invalid input: %s', async (_name, payload) => {
    const { app, settingsService } = createApp();

    const response = await app.inject({
      method: 'PUT',
      url: '/api/settings/subtitles',
      payload,
    });

    expect(response.statusCode).toBe(422);
    expect(settingsService.update).not.toHaveBeenCalled();
    expect(response.body).not.toContain('SECRET');
  });
});
