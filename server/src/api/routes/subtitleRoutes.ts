import fsp from 'node:fs/promises';
import path from 'node:path';
import type { FastifyInstance } from 'fastify';
import { asc, eq, inArray } from 'drizzle-orm';
import { ValidationError, NotFoundError } from '../../errors/domainErrors';
import type { DatabaseClient } from '../../db/drizzleClient';
import * as schema from '../../db/schema';
import {
  paginateArray,
  parsePaginationParams,
  sendPaginatedSuccess,
  sendSuccess,
} from '../contracts';
import { normalizeWantedLanguages, parseIdParam } from '../routeUtils';
import type { ApiDependencies } from '../types';
import { ALLOWED_SUBTITLE_EXTENSIONS } from '../../services/providers/providerUtils';
import { subtitleUploadInputSchema } from '../../contracts/subtitle';
import { countActionableRemaining, summarizeExtractionState } from '../../services/EmbeddedSubtitleExtraction';
import { summarizeSyncState } from '../../services/SubtitleSyncService';
import {
  isChineseLanguage,
  isEnglishLanguage,
  summarizeCoverage,
  type CoverageInput,
} from '../../services/SubtitleCoverageService';
import { ViewingPriorityQuery } from '../../services/ViewingPriorityQuery';
import { rankByViewingPriority } from '../../services/ViewingPriorityService';

interface SubtitleBlacklistEntry {
  id: number;
  type: 'series' | 'movie';
  seriesId?: number;
  seriesTitle?: string;
  episodeId?: number;
  seasonNumber?: number;
  episodeNumber?: number;
  episodeTitle?: string;
  movieId?: number;
  movieTitle?: string;
  languageCode: string;
  provider: string;
  reason: string;
  timestamp: string;
  subtitlePath?: string;
}

const subtitleBlacklistStore: {
  series: SubtitleBlacklistEntry[];
  movies: SubtitleBlacklistEntry[];
} = {
  series: [],
  movies: [],
};

function parseBooleanFlag(value: string | undefined): boolean {
  if (!value) {
    return false;
  }

  const normalized = value.trim().toLowerCase();
  return normalized === 'true' || normalized === '1' || normalized === 'yes' || normalized === 'on';
}

function readFieldValue(fields: Record<string, unknown> | undefined, key: string): string | undefined {
  if (!fields) {
    return undefined;
  }

  const value = fields[key] as { value?: unknown } | undefined;
  if (!value || typeof value.value !== 'string') {
    return undefined;
  }

  return value.value;
}

function normalizeProviderId(raw: string): string {
  return raw.trim().toLowerCase();
}

function formatProviderName(providerId: string): string {
  if (providerId === 'opensubtitles') return 'OpenSubtitles';
  if (providerId === 'assrt') return 'ASSRT';
  if (providerId === 'subdl') return 'SubDL';
  if (providerId === 'embedded') return 'Embedded';
  return providerId;
}

type ProviderCredentialKey = 'openSubtitlesApiKey' | 'assrtApiToken' | 'subdlApiKey';

function providerCredentialKey(providerId: string): ProviderCredentialKey | null {
  if (providerId === 'opensubtitles') return 'openSubtitlesApiKey';
  if (providerId === 'assrt') return 'assrtApiToken';
  if (providerId === 'subdl') return 'subdlApiKey';
  return null;
}

function toLanguageFilter(query: Record<string, unknown>): string | null {
  if (typeof query.languageCode !== 'string') {
    return null;
  }

  const trimmed = query.languageCode.trim().toLowerCase();
  return trimmed.length > 0 ? trimmed : null;
}

function parseDateInput(value: unknown): Date | null {
  if (typeof value !== 'string' || value.trim().length === 0) {
    return null;
  }

  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

function isFetchableState(state: unknown): state is 'PENDING' | 'FAILED' {
  return state === 'PENDING' || state === 'FAILED';
}

function toPriorityBucketFilter(query: Record<string, unknown>): string | null {
  const raw = query.bucket;
  const value = Array.isArray(raw) ? raw[0] : raw;
  if (value === undefined || value === null || value === '') return null;
  const bucket = String(value);
  const allowed = ['continue-watching', 'recently-watched', 'recently-added', 'backfill'];
  if (!allowed.includes(bucket)) {
    throw new ValidationError(`bucket must be one of ${allowed.join(', ')}`);
  }
  return bucket;
}

/**
 * Order wanted entries by the shared viewing-priority model (track
 * feature_subtitle_coverage_priority_20261108). Falls back to added-date ordering when a unit-test
 * prisma mock has no drizzle handle.
 */
async function orderByViewingPriority<T extends { addedAt: Date | null }>(
  prisma: { drizzle?: unknown } | undefined,
  kind: 'movie' | 'episode',
  entries: T[],
  idOf: (entry: T) => number,
): Promise<Array<T & { priority: { bucket: string; rank: number } }>> {
  if (entries.length === 0) return [];
  const subjects = entries.map((entry) => ({ kind, id: idOf(entry), addedAt: entry.addedAt }));
  const ranked = prisma?.drizzle
    ? await new ViewingPriorityQuery(prisma.drizzle as never).rank(subjects)
    : rankByViewingPriority(
        subjects.map((subject) => ({ ...subject, lastWatchedAt: null, isWatched: false, progress: null })),
      );

  const byId = new Map(entries.map((entry) => [idOf(entry), entry]));
  return ranked.flatMap((entry) => {
    const original = byId.get(entry.id);
    if (!original) return [];
    return [{ ...original, priority: { bucket: entry.priority.bucket, rank: entry.priority.rank } }];
  });
}


interface SubtitleProviderSettingsView {
  id: string;
  name: string;
  available: boolean;
  configured: boolean;
  status: 'active' | 'disabled' | 'unavailable';
  unavailableReason: string | null;
}

/**
 * TV-safe subtitle settings view (owner console #3, 2026-12-19): wanted languages + provider
 * status. Never includes API keys — unlike GET /api/subtitles/providers, which echoes them (audit
 * F-05; not changed in this program).
 */
function buildSubtitleSettingsView(
  deps: ApiDependencies,
  settings: unknown,
): { wantedLanguages: string[]; providers: SubtitleProviderSettingsView[] } {
  const root = (settings ?? {}) as Record<string, unknown>;
  const apiKeys = (root.apiKeys ?? {}) as Record<string, unknown>;
  const factory = deps.subtitleProviderFactory;
  const names = factory?.getProviderNames ? factory.getProviderNames() : [];
  const providers: SubtitleProviderSettingsView[] = names.map(name => {
    const id = normalizeProviderId(name);
    const keyName = providerCredentialKey(id);
    const configuredValue = keyName && typeof apiKeys[keyName] === 'string'
      ? (apiKeys[keyName] as string).trim()
      : '';
    const available = factory?.isProviderAvailable ? factory.isProviderAvailable(name) : false;
    const configured = id === 'embedded' ? true : configuredValue.length > 0;
    return {
      id,
      name: formatProviderName(id),
      available,
      configured,
      status: !available ? 'unavailable' : configured ? 'active' : 'disabled',
      unavailableReason: factory?.getProviderUnavailableReason
        ? factory.getProviderUnavailableReason(name)
        : null,
    };
  });
  const wantedLanguages = Array.isArray(root.wantedLanguages)
    ? root.wantedLanguages.filter((value): value is string => typeof value === 'string')
    : [];
  return { wantedLanguages, providers };
}

export function registerSubtitleRoutes(
  app: FastifyInstance,
  deps: ApiDependencies,
): void {
  app.get('/api/subtitles/movie/:id/variants', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.listMovieVariantInventory) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const id = parseIdParam((request.params as { id: string }).id, 'movie');
    const inventory = await deps.subtitleInventoryApiService.listMovieVariantInventory(id);

    return sendSuccess(reply, inventory);
  });

  app.get('/api/subtitles/episode/:id/variants', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.listEpisodeVariantInventory) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const id = parseIdParam((request.params as { id: string }).id, 'episode');
    const inventory = await deps.subtitleInventoryApiService.listEpisodeVariantInventory(id);

    return sendSuccess(reply, inventory);
  });

  app.post('/api/subtitles/search', {
    schema: {
      body: {
        type: 'object',
        properties: {
          movieId: { type: 'number' },
          episodeId: { type: 'number' },
          variantId: { type: 'number' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.manualSearch) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const body = request.body as {
      movieId?: number;
      episodeId?: number;
      variantId?: number;
    };

    if (!body.variantId && !body.movieId && !body.episodeId) {
      throw new ValidationError('variantId, movieId, or episodeId is required');
    }

    const candidates = await deps.subtitleInventoryApiService.manualSearch(body);
    return sendSuccess(reply, candidates);
  });

  app.post('/api/subtitles/download', {
    schema: {
      body: {
        type: 'object',
        required: ['candidate'],
        properties: {
          movieId: { type: 'number' },
          episodeId: { type: 'number' },
          variantId: { type: 'number' },
          candidate: {
            type: 'object',
            required: ['languageCode', 'isForced', 'isHi', 'provider', 'score'],
            properties: {
              languageCode: { type: 'string' },
              isForced: { type: 'boolean' },
              isHi: { type: 'boolean' },
              provider: { type: 'string' },
              score: { type: 'number' },
              extension: { type: 'string' },
            },
          },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.manualDownload) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const body = request.body as {
      movieId?: number;
      episodeId?: number;
      variantId?: number;
      candidate: {
        languageCode: string;
        isForced: boolean;
        isHi: boolean;
        provider: string;
        score: number;
        extension?: string;
      };
    };

    if (!body.variantId && !body.movieId && !body.episodeId) {
      throw new ValidationError('variantId, movieId, or episodeId is required');
    }

    const result = await deps.subtitleInventoryApiService.manualDownload(body);
    return sendSuccess(reply, result);
  });

  app.post('/api/subtitles/upload', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.uploadSubtitle) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const filePart = await request.file();
    if (!filePart) {
      throw new ValidationError('Subtitle file is required');
    }

    const extension = `.${filePart.filename.split('.').pop()?.toLowerCase() ?? ''}`;
    if (!ALLOWED_SUBTITLE_EXTENSIONS.has(extension)) {
      throw new ValidationError('Only subtitle files are supported (.srt, .ass, .ssa, .sub, .vtt)');
    }

    const fields = filePart.fields as Record<string, unknown>;
    const language = readFieldValue(fields, 'language');
    const mediaIdRaw = readFieldValue(fields, 'mediaId');
    const mediaId = Number.parseInt(mediaIdRaw ?? '', 10);
    const mediaType = readFieldValue(fields, 'mediaType');

    // Validate core fields using shared Zod schema
    const validation = subtitleUploadInputSchema.safeParse({
      mediaId,
      mediaType,
      language,
      forced: parseBooleanFlag(readFieldValue(fields, 'forced')),
      hearingImpaired: parseBooleanFlag(readFieldValue(fields, 'hearingImpaired')),
    });

    if (!validation.success) {
      throw new ValidationError(
        `Invalid upload input: ${validation.error.errors.map(e => e.message).join(', ')}`,
      );
    }

    const content = await filePart.toBuffer();
    const subtitle = await deps.subtitleInventoryApiService.uploadSubtitle({
      originalFilename: filePart.filename,
      content,
      ...validation.data,
    });

    return sendSuccess(reply, subtitle, 201);
  });

  app.put('/api/subtitles/movies/bulk', {
    schema: {
      body: {
        type: 'object',
        required: ['movieIds', 'languageProfileId'],
        properties: {
          movieIds: {
            type: 'array',
            items: { type: 'number' },
            minItems: 1,
          },
          languageProfileId: { type: 'number' },
        },
      },
    },
  }, async (request, reply) => {
    const database = deps.prisma as DatabaseClient;
    if (!database.drizzle || typeof database.drizzle.transaction !== 'function') {
      throw new ValidationError('Movie data source is not configured');
    }

    const body = request.body as {
      movieIds: number[];
      languageProfileId: number;
    };

    if (!Array.isArray(body.movieIds) || body.movieIds.length === 0) {
      throw new ValidationError('movieIds must be a non-empty array');
    }

    if (typeof body.languageProfileId !== 'number' || body.languageProfileId <= 0) {
      throw new ValidationError('languageProfileId must be a positive number');
    }

    const result = database.drizzle.transaction((tx) => {
      return tx
        .update(schema.movies)
        .set({ languageProfileId: body.languageProfileId })
        .where(inArray(schema.movies.id, body.movieIds))
        .run();
    });

    return sendSuccess(reply, {
      success: true,
      message: 'Bulk subtitle profile update completed',
      updatedCount: result.changes,
      failedCount: 0,
    });
  });

  app.get('/api/subtitles/providers', async (_request, reply) => {
    if (!deps.subtitleProviderFactory?.getProviderNames || !deps.settingsService?.get) {
      throw new ValidationError('Subtitle provider dependencies are not configured');
    }

    const settings = await deps.settingsService.get();
    const apiKeys = settings.apiKeys as unknown as Record<string, unknown>;

    const providers = deps.subtitleProviderFactory.getProviderNames().map(name => {
      const keyName = providerCredentialKey(name);
      const configuredValue = keyName && typeof apiKeys[keyName] === 'string'
        ? (apiKeys[keyName] as string)
        : null;
      const available = deps.subtitleProviderFactory!.isProviderAvailable(name);
      const unavailableReason = deps.subtitleProviderFactory!.getProviderUnavailableReason(name);
      const enabled = available && Boolean(
        name === 'embedded' || (configuredValue && configuredValue.trim().length > 0),
      );

      return {
        id: name,
        name: formatProviderName(name),
        enabled,
        type: name === 'embedded' ? 'embedded' : 'api',
        settings: {
          apiKey: configuredValue,
        },
        status: available ? (enabled ? 'active' : 'disabled') : 'unavailable',
        unavailableReason,
      };
    });

    return sendSuccess(reply, providers);
  });

  app.get('/api/subtitles/providers/:id', async (request, reply) => {
    if (!deps.subtitleProviderFactory?.getProviderNames || !deps.settingsService?.get) {
      throw new ValidationError('Subtitle provider dependencies are not configured');
    }

    const id = normalizeProviderId((request.params as { id?: string }).id ?? '');
    if (!deps.subtitleProviderFactory.getProviderNames().includes(id)) {
      throw new ValidationError(`Subtitle provider '${id}' not found`);
    }

    const settings = await deps.settingsService.get();
    const keyName = providerCredentialKey(id);
    const apiKeys = settings.apiKeys as unknown as Record<string, unknown>;
    const configuredValue = keyName && typeof apiKeys[keyName] === 'string'
      ? (apiKeys[keyName] as string)
      : null;

    const available = deps.subtitleProviderFactory.isProviderAvailable(id);
    const unavailableReason = deps.subtitleProviderFactory.getProviderUnavailableReason(id);

    return sendSuccess(reply, {
      id,
      name: formatProviderName(id),
      enabled: available && Boolean(
        id === 'embedded' || (configuredValue && configuredValue.trim().length > 0),
      ),
      type: id === 'embedded' ? 'embedded' : 'api',
      settings: {
        apiKey: configuredValue,
      },
      status: available
        ? (id === 'embedded' || configuredValue ? 'active' : 'disabled')
        : 'unavailable',
      unavailableReason,
    });
  });

  app.put('/api/subtitles/providers/:id', async (request, reply) => {
    if (!deps.subtitleProviderFactory?.getProviderNames || !deps.settingsService?.get || !deps.settingsService?.update) {
      throw new ValidationError('Subtitle provider dependencies are not configured');
    }

    const id = normalizeProviderId((request.params as { id?: string }).id ?? '');
    if (!deps.subtitleProviderFactory.getProviderNames().includes(id)) {
      throw new ValidationError(`Subtitle provider '${id}' not found`);
    }

    if (id === 'embedded') {
      return sendSuccess(reply, {
        id,
        name: formatProviderName(id),
        enabled: false,
        type: 'embedded',
        settings: {},
        status: 'unavailable',
        unavailableReason: deps.subtitleProviderFactory.getProviderUnavailableReason(id),
      });
    }

    const body = (request.body ?? {}) as Record<string, unknown>;
    const keyName = providerCredentialKey(id);
    if (!keyName) {
      throw new ValidationError(`Subtitle provider '${id}' does not support credential updates`);
    }

    const apiKey = typeof body.apiKey === 'string' ? body.apiKey.trim() : null;
    await deps.settingsService.update({
      apiKeys: {
        [keyName]: apiKey && apiKey.length > 0 ? apiKey : null,
      } as Record<string, string | null>,
    } as any);

    return sendSuccess(reply, {
      id,
      name: formatProviderName(id),
      enabled: Boolean(apiKey && apiKey.length > 0),
      type: 'api',
      settings: {
        apiKey: apiKey && apiKey.length > 0 ? apiKey : null,
      },
      status: apiKey && apiKey.length > 0 ? 'active' : 'disabled',
    });
  });

  app.post('/api/subtitles/providers/:id/test', async (request, reply) => {
    if (!deps.subtitleProviderFactory?.resolveManualProvider) {
      throw new ValidationError('Subtitle provider factory is not configured');
    }

    const id = normalizeProviderId((request.params as { id?: string }).id ?? '');

    if (!deps.subtitleProviderFactory.isProviderAvailable(id)) {
      return sendSuccess(reply, {
        success: false,
        message: deps.subtitleProviderFactory.getProviderUnavailableReason(id)
          ?? `Subtitle provider '${id}' is unavailable`,
      });
    }

    try {
      const provider = deps.subtitleProviderFactory.resolveManualProvider(id);
      const result = await provider.search({
        variant: {
          id: 0,
          path: '/tmp/test.mkv',
          releaseName: 'Interstellar 2014',
        },
        audioTracks: [],
      });

      return sendSuccess(reply, {
        success: true,
        message: `Provider test succeeded (${result.length} candidates)`,
      });
    } catch (error) {
      return sendSuccess(reply, {
        success: false,
        message: error instanceof Error ? error.message : 'Provider test failed',
      });
    }
  });

  app.post('/api/subtitles/providers/:id/reset', async (request, reply) => {
    if (!deps.settingsService?.update || !deps.subtitleProviderFactory?.getProviderNames) {
      throw new ValidationError('Subtitle provider dependencies are not configured');
    }

    const id = normalizeProviderId((request.params as { id?: string }).id ?? '');
    if (!deps.subtitleProviderFactory.getProviderNames().includes(id)) {
      throw new ValidationError(`Subtitle provider '${id}' not found`);
    }

    const keyName = providerCredentialKey(id);
    if (!keyName) {
      const available = deps.subtitleProviderFactory.isProviderAvailable(id);
      return sendSuccess(reply, {
        id,
        name: formatProviderName(id),
        enabled: available && id === 'embedded',
        type: id === 'embedded' ? 'embedded' : 'api',
        settings: {},
        status: available && id === 'embedded' ? 'active' : 'unavailable',
        unavailableReason: deps.subtitleProviderFactory.getProviderUnavailableReason(id),
      });
    }

    await deps.settingsService.update({
      apiKeys: {
        [keyName]: null,
      } as Record<string, null>,
    } as any);

    return sendSuccess(reply, {
      id,
      name: formatProviderName(id),
      enabled: false,
      type: 'api',
      settings: {
        apiKey: null,
      },
      status: 'disabled',
    });
  });

  app.get('/api/subtitles/wanted/series', async (request, reply) => {
    const prisma = deps.prisma as any;
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const languageFilter = toLanguageFilter(query);

    const missing = await prisma.variantMissingSubtitle.findMany({
      include: {
        variant: {
          include: {
            episode: {
              include: {
                season: {
                  include: {
                    series: true,
                  },
                },
              },
            },
          },
        },
      },
      orderBy: { id: 'asc' },
    });

    const grouped = new Map<number, {
      seriesId: number;
      seriesTitle: string;
      seasonNumber: number;
      episodeNumber: number;
      episodeId: number;
      episodeTitle: string;
      missingLanguages: Set<string>;
      lastSearch?: string;
      addedAt: Date | null;
    }>();

    for (const item of missing) {
      const episode = item.variant?.episode;
      const season = episode?.season;
      const series = season?.series;
      if (!episode || !season || !series) {
        continue;
      }
      if (languageFilter && item.languageCode !== languageFilter) {
        continue;
      }

      const existing = grouped.get(episode.id) ?? {
        seriesId: series.id,
        seriesTitle: series.title,
        seasonNumber: episode.seasonNumber,
        episodeNumber: episode.episodeNumber,
        episodeId: episode.id,
        episodeTitle: episode.title,
        missingLanguages: new Set<string>(),
        addedAt: series.added ?? null,
      };

      existing.missingLanguages.add(item.languageCode);
      grouped.set(episode.id, existing);
    }

    const entries = [...grouped.values()].map(entry => ({
      seriesId: entry.seriesId,
      seriesTitle: entry.seriesTitle,
      seasonNumber: entry.seasonNumber,
      episodeNumber: entry.episodeNumber,
      episodeId: entry.episodeId,
      episodeTitle: entry.episodeTitle,
      missingLanguages: [...entry.missingLanguages].sort(),
      lastSearch: entry.lastSearch,
      addedAt: entry.addedAt,
    }));

    const bucketFilter = toPriorityBucketFilter(query);
    const orderedSeriesEntries = (await orderByViewingPriority(prisma, 'episode', entries, entry => entry.episodeId))
      .filter(entry => bucketFilter === null || entry.priority.bucket === bucketFilter);
    const paged = paginateArray(orderedSeriesEntries, pagination.page, pagination.pageSize);
    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  app.get('/api/subtitles/wanted/movies', async (request, reply) => {
    const prisma = deps.prisma as any;
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const languageFilter = toLanguageFilter(query);

    const missing = await prisma.variantMissingSubtitle.findMany({
      include: {
        variant: {
          include: {
            movie: true,
          },
        },
      },
      orderBy: { id: 'asc' },
    });

    const grouped = new Map<number, {
      movieId: number;
      movieTitle: string;
      year?: number;
      missingLanguages: Set<string>;
      lastSearch?: string;
      addedAt: Date | null;
    }>();

    for (const item of missing) {
      const movie = item.variant?.movie;
      if (!movie) {
        continue;
      }
      if (languageFilter && item.languageCode !== languageFilter) {
        continue;
      }

      const existing = grouped.get(movie.id) ?? {
        movieId: movie.id,
        movieTitle: movie.title,
        year: movie.year,
        missingLanguages: new Set<string>(),
        addedAt: movie.added ?? null,
      };

      existing.missingLanguages.add(item.languageCode);
      grouped.set(movie.id, existing);
    }

    const entries = [...grouped.values()].map(entry => ({
      movieId: entry.movieId,
      movieTitle: entry.movieTitle,
      year: entry.year,
      missingLanguages: [...entry.missingLanguages].sort(),
      lastSearch: entry.lastSearch,
      addedAt: entry.addedAt,
    }));

    const bucketFilter = toPriorityBucketFilter(query);
    const orderedMovieEntries = (await orderByViewingPriority(prisma, 'movie', entries, entry => entry.movieId))
      .filter(entry => bucketFilter === null || entry.priority.bucket === bucketFilter);
    const paged = paginateArray(orderedMovieEntries, pagination.page, pagination.pageSize);
    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  /** How far the background Chinese-subtitle timing pass has got (B2c). */
  app.get('/api/subtitles/sync/status', async (_request, reply) => {
    const prisma = deps.prisma as any;
    const configDir = process.env.CONFIG_DIR ?? '/config';
    let raw: unknown = null;
    try {
      raw = JSON.parse(await fsp.readFile(path.join(configDir, 'subtitle-sync-state.json'), 'utf-8'));
    } catch {
      raw = null;
    }
    const now = new Date();
    const summary = summarizeSyncState(raw, now, 24);
    // A 3-hour window reflects the current (fast) cadence; the 24-hour number lags behind it.
    const shortSummary = summarizeSyncState(raw, now, 3);
    // Only Chinese subtitle sidecars are sync candidates, not every media file.
    const candidates = await prisma.variantSubtitleTrack.count({
      where: {
        languageCode: { in: ['zho', 'chi', 'zh', 'cmn'] },
        filePath: { not: null },
        NOT: { filePath: '' },
      },
    });
    const remaining = Math.max(0, candidates - summary.attempted);
    return sendSuccess(reply, {
      ...summary,
      candidates,
      remaining,
      recentPerHour: shortSummary.perHour,
      rateWindowHours: 3,
      etaHours: shortSummary.perHour > 0
        ? Math.ceil(remaining / shortSummary.perHour)
        : (summary.perHour > 0 ? Math.ceil(remaining / summary.perHour) : null),
    });
  });

  app.get('/api/subtitles/extraction/status', async (_request, reply) => {
    const prisma = deps.prisma as any;
    const configDir = process.env.CONFIG_DIR ?? '/config';
    let raw: unknown = null;
    try {
      raw = JSON.parse(await fsp.readFile(path.join(configDir, 'subtitle-extract-state.json'), 'utf-8'));
    } catch {
      raw = null;
    }
    const state = summarizeExtractionState(raw);
    const pendingRows = await prisma.variantSubtitleTrack.findMany({
      where: {
        source: 'EMBEDDED',
        languageCode: { in: ['chi', 'zho', 'zh', 'cmn'] },
        filePath: { equals: null },
        codec: { in: ['subrip', 'ass', 'mov_text', 'webvtt', 'text', 'srt'] },
      },
      select: { id: true },
    });
    const { actionable, capped } = countActionableRemaining(
      (pendingRows as Array<{ id: number }>).map((row) => row.id),
      raw,
    );
    return sendSuccess(reply, { ...state, queueRemaining: actionable, capped });
  });

  app.get('/api/subtitles/coverage', async (_request, reply) => {
    const prisma = deps.prisma as any;
    const [movies, episodes, variants, tracks] = await Promise.all([
      prisma.movie.findMany({ select: { id: true, added: true, path: true } }),
      prisma.episode.findMany({ select: { id: true, added: true, path: true } }),
      prisma.mediaFileVariant.findMany({ select: { id: true, movieId: true, episodeId: true } }),
      prisma.variantSubtitleTrack.findMany({ select: { variantId: true, languageCode: true } }),
    ]);

    const languagesByVariant = new Map<number, { chinese: boolean; english: boolean }>();
    for (const track of tracks as Array<{ variantId: number; languageCode: string | null }>) {
      const entry = languagesByVariant.get(track.variantId) ?? { chinese: false, english: false };
      if (isChineseLanguage(track.languageCode)) entry.chinese = true;
      if (isEnglishLanguage(track.languageCode)) entry.english = true;
      languagesByVariant.set(track.variantId, entry);
    }

    const coverageByItem = new Map<string, { chinese: boolean; english: boolean }>();
    for (const variant of variants as Array<{ id: number; movieId: number | null; episodeId: number | null }>) {
      const languages = languagesByVariant.get(variant.id);
      if (!languages) continue;
      const key = variant.movieId != null
        ? `movie:${variant.movieId}`
        : variant.episodeId != null
          ? `episode:${variant.episodeId}`
          : null;
      if (key === null) continue;
      const entry = coverageByItem.get(key) ?? { chinese: false, english: false };
      entry.chinese = entry.chinese || languages.chinese;
      entry.english = entry.english || languages.english;
      coverageByItem.set(key, entry);
    }

    const toDate = (value: unknown): Date | null => {
      if (value == null) return null;
      if (value instanceof Date) return value;
      const numeric = Number(value);
      if (!Number.isFinite(numeric)) return null;
      // Timestamps may arrive in seconds (sqlite) or milliseconds (drizzle mode: timestamp).
      return new Date(numeric > 1e12 ? numeric : numeric * 1000);
    };

    const subjects: Array<{ kind: 'movie' | 'episode'; id: number; addedAt: Date | null }> = [
      ...(movies as Array<{ id: number; added: unknown; path: string | null }>)
        .filter((movie) => movie.path != null)
        .map((movie) => ({ kind: 'movie' as const, id: movie.id, addedAt: toDate(movie.added) })),
      ...(episodes as Array<{ id: number; added: unknown; path: string | null }>)
        .filter((episode) => episode.path != null)
        .map((episode) => ({ kind: 'episode' as const, id: episode.id, addedAt: toDate(episode.added) })),
    ];

    const ranked = await new ViewingPriorityQuery(prisma.drizzle).rank(subjects);
    const items: CoverageInput[] = ranked.map((entry) => {
      const coverage = coverageByItem.get(`${entry.kind}:${entry.id}`) ?? { chinese: false, english: false };
      return {
        kind: entry.kind,
        id: entry.id,
        bucket: entry.priority.bucket,
        hasChinese: coverage.chinese,
        hasEnglish: coverage.english,
      };
    });

    return sendSuccess(reply, summarizeCoverage(items));
  });

  app.get('/api/subtitles/wanted/count', async (_request, reply) => {
    const prisma = deps.prisma as any;

    const missing = await prisma.variantMissingSubtitle.findMany({
      include: {
        variant: {
          select: {
            movieId: true,
            episodeId: true,
          },
        },
      },
    });

    const seriesEpisodeIds = new Set<number>();
    const movieIds = new Set<number>();

    for (const item of missing) {
      const episodeId = item.variant?.episodeId as number | null | undefined;
      const movieId = item.variant?.movieId as number | null | undefined;

      if (episodeId) {
        seriesEpisodeIds.add(episodeId);
      }
      if (movieId) {
        movieIds.add(movieId);
      }
    }

    const seriesCount = seriesEpisodeIds.size;
    const moviesCount = movieIds.size;

    return sendSuccess(reply, {
      seriesCount,
      moviesCount,
      totalCount: seriesCount + moviesCount,
    });
  });

  app.post('/api/subtitles/wanted/series/search', async (_request, reply) => {
    if (!deps.subtitleAutomationService?.runAutomationCycle) {
      throw new ValidationError('Subtitle automation service is not configured');
    }

    const stats = await deps.subtitleAutomationService.runAutomationCycle();
    return sendSuccess(reply, {
      triggered: true,
      count: stats.wantedQueued,
    });
  });

  app.post('/api/subtitles/wanted/movies/search', async (_request, reply) => {
    if (!deps.subtitleAutomationService?.runAutomationCycle) {
      throw new ValidationError('Subtitle automation service is not configured');
    }

    const stats = await deps.subtitleAutomationService.runAutomationCycle();
    return sendSuccess(reply, {
      triggered: true,
      count: stats.wantedQueued,
    });
  });

  app.post('/api/subtitles/wanted/series/:id/search', async (request, reply) => {
    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');
    const body = (request.body ?? {}) as { languageCode?: string };

    const prisma = deps.prisma as any;
    const episodes = await prisma.episode.findMany({
      where: { seriesId },
      select: { id: true },
    });

    if (deps.subtitleAutomationService?.onEpisodeImported) {
      for (const episode of episodes) {
        await deps.subtitleAutomationService.onEpisodeImported(episode.id);
      }
    }

    return sendSuccess(reply, {
      triggered: true,
      seriesId,
      languageCode: body.languageCode ?? 'any',
    });
  });

  app.post('/api/subtitles/wanted/movies/:id/search', async (request, reply) => {
    if (!deps.subtitleAutomationService?.onMovieImported) {
      throw new ValidationError('Subtitle automation service is not configured');
    }

    const movieId = parseIdParam((request.params as { id?: string }).id ?? '', 'movie');
    const body = (request.body ?? {}) as { languageCode?: string };

    await deps.subtitleAutomationService.onMovieImported(movieId);
    return sendSuccess(reply, {
      triggered: true,
      movieId,
      languageCode: body.languageCode ?? 'any',
    });
  });

  app.get('/api/subtitles/history', async (request, reply) => {
    const prisma = deps.prisma as any;
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const typeFilter = typeof query.type === 'string' ? query.type : null;
    const actionFilter = typeof query.action === 'string' ? query.action.toLowerCase() : null;
    const providerFilter = typeof query.provider === 'string' ? query.provider.toLowerCase() : null;
    const languageFilter = typeof query.languageCode === 'string' ? query.languageCode.toLowerCase() : null;

    const rows = await prisma.subtitleHistory.findMany({
      include: {
        variant: {
          include: {
            movie: true,
            episode: {
              include: {
                season: {
                  include: {
                    series: true,
                  },
                },
              },
            },
          },
        },
      },
      orderBy: { createdAt: 'desc' },
    });

    const startDate = parseDateInput(query.startDate);
    const endDate = parseDateInput(query.endDate);

    const items = rows
      .map((row: any) => {
        const variant = row.variant;
        const movie = variant?.movie;
        const episode = variant?.episode;
        const season = episode?.season;
        const series = season?.series;

        const type = movie ? 'movie' : 'series';
        const message = String(row.message ?? '').toLowerCase();
        const action = message.includes('manual')
          ? 'manual'
          : message.includes('upload')
            ? 'upload'
            : message.includes('upgrade')
              ? 'upgrade'
              : 'download';

        return {
          id: row.id,
          type,
          seriesId: series?.id,
          movieId: movie?.id,
          episodeId: episode?.id,
          seriesTitle: series?.title,
          movieTitle: movie?.title,
          seasonNumber: episode?.seasonNumber,
          episodeNumber: episode?.episodeNumber,
          episodeTitle: episode?.title,
          languageCode: row.languageCode,
          provider: row.provider ?? 'unknown',
          score: row.score ?? 0,
          action,
          timestamp: row.createdAt.toISOString(),
          filePath: row.storedPath ?? undefined,
        };
      })
      .filter((item: Record<string, any>) => {
        if (typeFilter === 'series' && item.type !== 'series') return false;
        if (typeFilter === 'movies' && item.type !== 'movie') return false;
        if (actionFilter && item.action !== actionFilter) return false;
        if (providerFilter && item.provider.toLowerCase() !== providerFilter) return false;
        if (languageFilter && item.languageCode.toLowerCase() !== languageFilter) return false;

        if (startDate || endDate) {
          const timestamp = new Date(item.timestamp);
          if (startDate && timestamp < startDate) return false;
          if (endDate && timestamp > endDate) return false;
        }

        return true;
      });

    const paged = paginateArray(items, pagination.page, pagination.pageSize);
    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  app.delete('/api/subtitles/history', async (request, reply) => {
    const prisma = deps.prisma as any;
    const query = request.query as Record<string, unknown>;
    const typeFilter = typeof query.type === 'string' ? query.type : null;

    if (!typeFilter) {
      const result = await prisma.subtitleHistory.deleteMany({ where: {} });
      return sendSuccess(reply, { deletedCount: result.count });
    }

    const rows = await prisma.subtitleHistory.findMany({
      select: {
        id: true,
        variant: {
          select: {
            movieId: true,
            episodeId: true,
          },
        },
      },
    });

    const ids = rows
      .filter((row: any) => {
        if (typeFilter === 'series') {
          return Boolean(row.variant?.episodeId);
        }
        if (typeFilter === 'movies') {
          return Boolean(row.variant?.movieId);
        }
        return true;
      })
      .map((row: any) => row.id);

    if (ids.length === 0) {
      return sendSuccess(reply, { deletedCount: 0 });
    }

    const result = await prisma.subtitleHistory.deleteMany({
      where: {
        id: { in: ids },
      },
    });

    return sendSuccess(reply, { deletedCount: result.count });
  });

  app.get('/api/subtitles/history/stats', async (request, reply) => {
    const prisma = deps.prisma as any;
    const query = request.query as Record<string, unknown>;
    const periodRaw = typeof query.period === 'string' ? query.period : 'month';
    const period = ['day', 'week', 'month', 'year'].includes(periodRaw) ? periodRaw : 'month';
    const providerFilter = typeof query.provider === 'string' ? query.provider.toLowerCase() : null;
    const languageFilter = typeof query.languageCode === 'string' ? query.languageCode.toLowerCase() : null;
    const actionFilter = typeof query.action === 'string' ? query.action.toLowerCase() : null;

    const now = new Date();
    const start = new Date(now);
    if (period === 'day') {
      start.setDate(start.getDate() - 1);
    } else if (period === 'week') {
      start.setDate(start.getDate() - 7);
    } else if (period === 'month') {
      start.setMonth(start.getMonth() - 1);
    } else {
      start.setFullYear(start.getFullYear() - 1);
    }

    const rows = await prisma.subtitleHistory.findMany({
      include: {
        variant: {
          select: {
            movieId: true,
            episodeId: true,
          },
        },
      },
      where: {
        createdAt: {
          gte: start,
        },
      },
    });

    const byDay = new Map<string, { series: number; movies: number }>();
    const byProvider = new Map<string, number>();
    const byLanguage = new Map<string, number>();

    for (const row of rows) {
      const provider = row.provider ?? 'unknown';
      const language = row.languageCode;
      const message = String(row.message ?? '').toLowerCase();
      const action = message.includes('manual')
        ? 'manual'
        : message.includes('upload')
          ? 'upload'
          : message.includes('upgrade')
            ? 'upgrade'
            : 'download';

      if (providerFilter && provider.toLowerCase() !== providerFilter) {
        continue;
      }
      if (languageFilter && language.toLowerCase() !== languageFilter) {
        continue;
      }
      if (actionFilter && action !== actionFilter) {
        continue;
      }

      const day = row.createdAt.toISOString().slice(0, 10);
      const current = byDay.get(day) ?? { series: 0, movies: 0 };
      if (row.variant?.episodeId) {
        current.series += 1;
      } else {
        current.movies += 1;
      }
      byDay.set(day, current);

      byProvider.set(provider, (byProvider.get(provider) ?? 0) + 1);

      byLanguage.set(language, (byLanguage.get(language) ?? 0) + 1);
    }

    const downloads = [...byDay.entries()]
      .sort(([left], [right]) => left.localeCompare(right))
      .map(([date, value]) => ({
        date,
        series: value.series,
        movies: value.movies,
      }));

    const byProviderItems = [...byProvider.entries()]
      .map(([provider, count]) => ({ provider, count }))
      .sort((left, right) => right.count - left.count);

    const byLanguageItems = [...byLanguage.entries()]
      .map(([language, count]) => ({ language, count }))
      .sort((left, right) => right.count - left.count);

    return sendSuccess(reply, {
      period,
      downloads,
      byProvider: byProviderItems,
      byLanguage: byLanguageItems,
    });
  });

  app.get('/api/subtitles/blacklist/series', async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const providerFilter = typeof query.provider === 'string' ? query.provider.toLowerCase() : null;
    const languageFilter = typeof query.languageCode === 'string' ? query.languageCode.toLowerCase() : null;
    const filtered = subtitleBlacklistStore.series.filter(item => {
      if (providerFilter && item.provider.toLowerCase() !== providerFilter) {
        return false;
      }
      if (languageFilter && item.languageCode.toLowerCase() !== languageFilter) {
        return false;
      }
      return true;
    });

    const paged = paginateArray(filtered, pagination.page, pagination.pageSize);
    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  app.get('/api/subtitles/blacklist/movies', async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const providerFilter = typeof query.provider === 'string' ? query.provider.toLowerCase() : null;
    const languageFilter = typeof query.languageCode === 'string' ? query.languageCode.toLowerCase() : null;
    const filtered = subtitleBlacklistStore.movies.filter(item => {
      if (providerFilter && item.provider.toLowerCase() !== providerFilter) {
        return false;
      }
      if (languageFilter && item.languageCode.toLowerCase() !== languageFilter) {
        return false;
      }
      return true;
    });

    const paged = paginateArray(filtered, pagination.page, pagination.pageSize);
    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  app.delete('/api/subtitles/blacklist/:id', async (request, reply) => {
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'subtitle blacklist');

    const before = subtitleBlacklistStore.series.length + subtitleBlacklistStore.movies.length;
    subtitleBlacklistStore.series = subtitleBlacklistStore.series.filter(item => item.id !== id);
    subtitleBlacklistStore.movies = subtitleBlacklistStore.movies.filter(item => item.id !== id);
    const after = subtitleBlacklistStore.series.length + subtitleBlacklistStore.movies.length;

    return sendSuccess(reply, { deletedCount: before - after });
  });

  app.delete('/api/subtitles/blacklist/series', async (_request, reply) => {
    const deletedCount = subtitleBlacklistStore.series.length;
    subtitleBlacklistStore.series = [];
    return sendSuccess(reply, { deletedCount });
  });

  app.delete('/api/subtitles/blacklist/movies', async (_request, reply) => {
    const deletedCount = subtitleBlacklistStore.movies.length;
    subtitleBlacklistStore.movies = [];
    return sendSuccess(reply, { deletedCount });
  });

  app.get('/api/subtitles/series/:id/variants', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.listEpisodeVariantInventory) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const prisma = deps.prisma as any;
    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');

    const episodes = await prisma.episode.findMany({
      where: { seriesId },
      orderBy: [{ seasonNumber: 'asc' }, { episodeNumber: 'asc' }],
      select: {
        id: true,
        seasonNumber: true,
        episodeNumber: true,
      },
    });

    const results = [] as Array<{
      seriesId: number;
      seasonNumber: number;
      episodes: Array<{
        episodeId: number;
        seasonNumber: number;
        episodeNumber: number;
        subtitleTracks: Array<{
          languageCode: string;
          isForced: boolean;
          isHi: boolean;
          path: string;
          provider: string;
        }>;
        missingSubtitles: string[];
      }>;
    }>;

    for (const episode of episodes) {
      const inventory = await deps.subtitleInventoryApiService.listEpisodeVariantInventory(episode.id);
      const subtitleTracks = inventory.flatMap(variant =>
        variant.subtitleTracks
          .filter(track => Boolean(track.languageCode) && Boolean(track.path))
          .map(track => ({
            id: track.id,
            languageCode: track.languageCode ?? 'unknown',
            isForced: track.isForced,
            isHi: track.isHi,
            path: track.path,
            provider: track.provider,
          })),
      );

      const missingLanguages = Array.from(
        new Set(
          inventory.flatMap(variant => variant.missingSubtitles.map(item => item.languageCode)),
        ),
      ).sort();

      let seasonBucket = results.find(item => item.seasonNumber === episode.seasonNumber);
      if (!seasonBucket) {
        seasonBucket = {
          seriesId,
          seasonNumber: episode.seasonNumber,
          episodes: [],
        };
        results.push(seasonBucket);
      }

      seasonBucket.episodes.push({
        episodeId: episode.id,
        seasonNumber: episode.seasonNumber,
        episodeNumber: episode.episodeNumber,
        subtitleTracks,
        missingSubtitles: missingLanguages,
      });
    }

    return sendSuccess(reply, results.sort((left, right) => left.seasonNumber - right.seasonNumber));
  });

  app.get('/api/subtitles/episodes/:id', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.listEpisodeVariantInventory) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const episodeId = parseIdParam((request.params as { id?: string }).id ?? '', 'episode');
    const prisma = deps.prisma as any;
    const episode = await prisma.episode.findUnique({
      where: { id: episodeId },
      select: {
        id: true,
        seasonNumber: true,
        episodeNumber: true,
      },
    });

    if (!episode) {
      throw new ValidationError('Episode not found');
    }

    const inventory = await deps.subtitleInventoryApiService.listEpisodeVariantInventory(episodeId);
    const subtitleTracks = inventory.flatMap(variant =>
      variant.subtitleTracks
        .filter(track => Boolean(track.languageCode) && Boolean(track.path))
        .map(track => ({
          id: track.id,
          languageCode: track.languageCode ?? 'unknown',
          isForced: track.isForced,
          isHi: track.isHi,
          path: track.path,
          provider: track.provider,
        })),
    );

    const missingSubtitles = Array.from(
      new Set(inventory.flatMap(variant => variant.missingSubtitles.map(item => item.languageCode))),
    ).sort();

    return sendSuccess(reply, {
      episodeId,
      seasonNumber: episode.seasonNumber,
      episodeNumber: episode.episodeNumber,
      subtitleTracks,
      missingSubtitles,
    });
  });

  app.delete('/api/subtitles/:id', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.deleteSubtitleTrack) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'subtitle');
    try {
      await deps.subtitleInventoryApiService.deleteSubtitleTrack(id);
    } catch (error) {
      if (error instanceof Error && error.message === 'Subtitle track not found') {
        return sendSuccess(reply, {
          success: false,
          message: 'Subtitle track not found',
        }, 404);
      }
      throw error;
    }

    return sendSuccess(reply, {
      success: true,
      deletedId: id,
    });
  });

  app.post('/api/subtitles/movie/:id/sync', async (request, reply) => {
    if (!deps.subtitleAutomationService?.onMovieImported) {
      throw new ValidationError('Subtitle automation service is not configured');
    }

    const movieId = parseIdParam((request.params as { id?: string }).id ?? '', 'movie');
    const stats = await deps.subtitleAutomationService.onMovieImported(movieId);

    return sendSuccess(reply, {
      success: true,
      message: 'Movie subtitle sync completed',
      episodesUpdated: stats.variantsScanned,
    });
  });

  app.post('/api/subtitles/movie/:id/scan', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.scanMovieDisk) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const movieId = parseIdParam((request.params as { id?: string }).id ?? '', 'movie');
    const result = await deps.subtitleInventoryApiService.scanMovieDisk(movieId);

    return sendSuccess(reply, {
      success: true,
      message: 'Movie subtitle scan completed',
      subtitlesFound: result.subtitlesFound,
      newSubtitles: result.newSubtitles,
    });
  });

  /**
   * POST /api/subtitles/movie/:id/match-sidecars
   * Preview (default) or apply the safe copy of Chinese sidecars that were named for an older
   * release. `{ dryRun: false }` or `{ apply: true }` performs the copy; the default never writes.
   */
  app.post('/api/subtitles/movie/:id/match-sidecars', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.matchMovieSidecars) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const movieId = parseIdParam((request.params as { id?: string }).id ?? '', 'movie');
    const body = (request.body ?? {}) as { dryRun?: boolean; apply?: boolean };
    const dryRun = body.apply === true ? false : body.dryRun !== false;
    const result = await deps.subtitleInventoryApiService.matchMovieSidecars(movieId, { dryRun });

    return sendSuccess(reply, {
      success: true,
      dryRun,
      matched: result.matched,
      unmatched: result.unmatched,
    });
  });

  /**
   * Subtitles are acquired by the operator through the zimuku browser SOP — provider APIs were
   * deliberately removed. A client "Search subtitles" click must therefore queue a durable request
   * the operator consumes, not call the dead provider automation (which answered "0 downloaded"
   * with no provider and looked like a broken button to the owner).
   */
  const queueSubtitleRequest = async (
    target: Parameters<NonNullable<ApiDependencies['subtitleRequestQueue']>['request']>[0],
  ) => {
    const queue = deps.subtitleRequestQueue;
    if (!queue) {
      throw new ValidationError('Subtitle request queue is not configured');
    }
    return queue.request(target);
  };

  const mediaVariantIds = async (where: Record<string, unknown>): Promise<number[]> => {
    const variants = (await (deps.prisma as any).mediaFileVariant?.findMany({
      where,
      select: { id: true },
    })) as Array<{ id: number }> | undefined;
    return (variants ?? []).map((variant) => variant.id);
  };

  const queuedReply = (
    reply: Parameters<typeof sendSuccess>[0],
    result: { requested: number; deduped: boolean },
  ) => sendSuccess(reply, {
    success: true,
    requested: result.requested,
    deduped: result.deduped,
    message: result.deduped
      ? 'Already requested — the operator will fetch these subtitles'
      : `Requested ${result.requested} subtitle file(s) — the operator will fetch them from zimuku`,
  });

  app.post('/api/subtitles/movie/:id/search', async (request, reply) => {
    const movieId = parseIdParam((request.params as { id?: string }).id ?? '', 'movie');
    const variantIds = await mediaVariantIds({ movieId });
    const result = await queueSubtitleRequest({ mediaType: 'MOVIE', movieId, variantIds });
    return queuedReply(reply, result);
  });

  /**
   * Owner request 2026-11-29: "Search subtitles" context menu on episodes. The series/season routes
   * iterate episodes; this is the single-episode surface used by the episode context menu.
   */
  app.post('/api/subtitles/episode/:episodeId/search', async (request, reply) => {
    const episodeId = parseIdParam((request.params as { episodeId?: string }).episodeId ?? '', 'episode');
    const episode = await (deps.prisma as any).episode?.findUnique({ where: { id: episodeId }, select: { id: true } });
    if (!episode) {
      throw new NotFoundError(`Episode ${episodeId} not found`);
    }
    const variantIds = await mediaVariantIds({ episodeId });
    const result = await queueSubtitleRequest({ mediaType: 'EPISODE', episodeId, variantIds });
    return queuedReply(reply, result);
  });

  /**
   * Owner request 2026-11-29: "Search subtitles" context menu on collections — run the movie
   * automation for every movie in the collection that actually has a file.
   */
  app.post('/api/subtitles/collection/:collectionId/search', async (request, reply) => {
    const collectionId = parseIdParam((request.params as { collectionId?: string }).collectionId ?? '', 'collection');
    const prisma = deps.prisma as any;
    const collection = await prisma.collection?.findUnique({ where: { id: collectionId }, select: { id: true } });
    if (!collection) {
      throw new NotFoundError(`Collection ${collectionId} not found`);
    }
    const movies = await prisma.movie?.findMany({
      where: { collectionId, fileVariants: { some: {} } },
      select: { id: true },
    }) as Array<{ id: number }> | undefined;
    const movieIds = (movies ?? []).map((movie) => movie.id);
    const variantIds = movieIds.length > 0 ? await mediaVariantIds({ movieId: { in: movieIds } }) : [];
    const result = await queueSubtitleRequest({
      mediaType: 'COLLECTION',
      collectionId,
      variantIds,
    });
    return queuedReply(reply, result);
  });

  app.post('/api/subtitles/series/:id/sync', async (request, reply) => {
    if (!deps.subtitleAutomationService?.onEpisodeImported) {
      throw new ValidationError('Subtitle automation service is not configured');
    }

    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');
    const prisma = deps.prisma as any;
    const episodes = await prisma.episode.findMany({
      where: { seriesId },
      select: { id: true },
    });

    let episodesUpdated = 0;
    for (const episode of episodes) {
      const stats = await deps.subtitleAutomationService.onEpisodeImported(episode.id);
      episodesUpdated += stats.variantsScanned;
    }

    return sendSuccess(reply, {
      success: true,
      message: 'Series subtitle sync completed',
      episodesUpdated,
    });
  });

  app.post('/api/subtitles/series/:id/scan', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.scanEpisodeDisk) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');
    const prisma = deps.prisma as any;
    const episodes = await prisma.episode.findMany({
      where: { seriesId },
      select: { id: true },
    });

    let subtitlesFound = 0;
    let newSubtitles = 0;
    for (const episode of episodes) {
      const result = await deps.subtitleInventoryApiService.scanEpisodeDisk(episode.id);
      subtitlesFound += result.subtitlesFound;
      newSubtitles += result.newSubtitles;
    }

    return sendSuccess(reply, {
      success: true,
      message: 'Series subtitle scan completed',
      subtitlesFound,
      newSubtitles,
    });
  });

  /**
   * POST /api/subtitles/series/:id/match-sidecars
   * Series-wide orphaned-sidecar match. See the movie route for the dry-run contract.
   */
  app.post('/api/subtitles/series/:id/match-sidecars', async (request, reply) => {
    if (!deps.subtitleInventoryApiService?.matchSeriesSidecars) {
      throw new ValidationError('Subtitle inventory API service is not configured');
    }

    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');
    const body = (request.body ?? {}) as { dryRun?: boolean; apply?: boolean };
    const dryRun = body.apply === true ? false : body.dryRun !== false;
    const prisma = deps.prisma as any;
    const episodes = await prisma.episode.findMany({
      where: { seriesId },
      select: { id: true },
    });
    const result = await deps.subtitleInventoryApiService.matchSeriesSidecars(
      episodes.map((episode: { id: number }) => episode.id),
      { dryRun },
    );

    return sendSuccess(reply, {
      success: true,
      dryRun,
      matched: result.matched,
      unmatched: result.unmatched,
    });
  });

  app.post('/api/subtitles/series/:id/search', async (request, reply) => {
    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');
    const prisma = deps.prisma as any;
    const episodes = await prisma.episode.findMany({
      where: { seriesId },
      select: { id: true },
    });
    const episodeIds = (episodes ?? []).map((episode: { id: number }) => episode.id);
    const variantIds = episodeIds.length > 0 ? await mediaVariantIds({ episodeId: { in: episodeIds } }) : [];
    const result = await queueSubtitleRequest({ mediaType: 'SERIES', seriesId, variantIds });
    return queuedReply(reply, result);
  });

  app.post<{ Params: { id: string; season: string } }>('/api/subtitles/series/:id/season/:season/search', {
    schema: {
      params: {
        type: 'object',
        required: ['id', 'season'],
        properties: {
          id: { type: 'string' },
          season: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');
    const seasonNumber = parseInt((request.params as { season?: string }).season ?? '', 10);
    if (isNaN(seasonNumber)) throw new ValidationError('Invalid season number');

    const prisma = deps.prisma as any;
    const episodes = await prisma.episode.findMany({
      where: { seriesId, seasonNumber },
      select: { id: true },
    });
    const episodeIds = (episodes ?? []).map((episode: { id: number }) => episode.id);
    const variantIds = episodeIds.length > 0 ? await mediaVariantIds({ episodeId: { in: episodeIds } }) : [];
    const result = await queueSubtitleRequest({ mediaType: 'SEASON', seriesId, seasonNumber, variantIds });
    return queuedReply(reply, result);
  });

  // --- TV-safe subtitle settings (owner console #3, 2026-12-19) --------------------------------
  // GET/PUT /api/settings/subtitles: wanted-language priority and provider status/keys. Keys are
  // write-only here (never echoed); the SPA's provider endpoint keeps its existing shape.

  app.get('/api/settings/subtitles', async (_request, reply) => {
    if (!deps.settingsService?.get) {
      throw new ValidationError('Settings service is not configured');
    }
    return sendSuccess(reply, buildSubtitleSettingsView(deps, await deps.settingsService.get()));
  });

  app.put('/api/settings/subtitles', async (request, reply) => {
    if (!deps.settingsService?.get || !deps.settingsService?.update) {
      throw new ValidationError('Settings service is not configured');
    }
    const body = (request.body ?? {}) as Record<string, unknown>;
    for (const key of Object.keys(body)) {
      if (key !== 'wantedLanguages' && key !== 'providers') {
        throw new ValidationError(`'${key}' cannot be changed from the subtitle settings endpoint`);
      }
    }
    const patch: Record<string, unknown> = {};
    if (body.wantedLanguages !== undefined) {
      patch.wantedLanguages = normalizeWantedLanguages(body.wantedLanguages);
    }
    if (body.providers !== undefined) {
      if (!body.providers || typeof body.providers !== 'object' || Array.isArray(body.providers)) {
        throw new ValidationError('providers must be an object keyed by provider id');
      }
      if (!deps.subtitleProviderFactory?.getProviderNames) {
        throw new ValidationError('Subtitle provider dependencies are not configured');
      }
      const names = deps.subtitleProviderFactory.getProviderNames();
      const apiKeyPatch: Record<string, string | null> = {};
      for (const [rawId, rawValue] of Object.entries(body.providers as Record<string, unknown>)) {
        const id = normalizeProviderId(rawId);
        if (!names.includes(id)) {
          throw new ValidationError(`Subtitle provider '${rawId}' not found`);
        }
        if (id === 'embedded') {
          throw new ValidationError('The embedded subtitle provider has no key to set');
        }
        const keyName = providerCredentialKey(id);
        if (!keyName) {
          throw new ValidationError(`Subtitle provider '${id}' does not support credential updates`);
        }
        if (rawValue === null || rawValue === '') {
          apiKeyPatch[keyName] = null;
          continue;
        }
        if (typeof rawValue !== 'string' || rawValue.trim().length === 0) {
          throw new ValidationError(`Provider '${id}' key must be a non-empty string or null`);
        }
        if (rawValue.trim().length > 512) {
          throw new ValidationError(`Provider '${id}' key is too long`);
        }
        apiKeyPatch[keyName] = rawValue.trim();
      }
      if (Object.keys(apiKeyPatch).length > 0) {
        patch.apiKeys = apiKeyPatch;
      }
    }
    const updated = Object.keys(patch).length > 0
      ? await deps.settingsService.update(patch as any)
      : await deps.settingsService.get();
    return sendSuccess(reply, buildSubtitleSettingsView(deps, updated));
  });

  // --- Subtitle language profiles (owner console #6, 2026-12-20; review #18) ----------------
  // The SPA's routeMap/components call GET/POST/PUT/DELETE /api/subtitles/language-profiles; the
  // DB only had languageProfileId columns and no profile table. A profile is
  // {id, name, languages:[{languageCode,isForced,isHi,audioExclude,score}], cutoff, upgradeAllowed}.
  const languageProfileHandle = (): any => (deps.prisma as unknown as { drizzle?: any })?.drizzle;

  function normalizeLanguageProfileBody(raw: unknown): {
    name?: string;
    languages?: Array<{
      languageCode: string;
      isForced: boolean;
      isHi: boolean;
      audioExclude: boolean;
      score: number | null;
    }>;
    cutoff?: number | null;
    upgradeAllowed?: boolean;
  } {
    const body = (raw ?? {}) as Record<string, unknown>;
    const out: {
      name?: string;
      languages?: Array<{
        languageCode: string;
        isForced: boolean;
        isHi: boolean;
        audioExclude: boolean;
        score: number | null;
      }>;
      cutoff?: number | null;
      upgradeAllowed?: boolean;
    } = {};
    if (body.name !== undefined) {
      if (typeof body.name !== 'string' || body.name.trim().length === 0) {
        throw new ValidationError('name must be a non-empty string');
      }
      out.name = body.name.trim();
    }
    if (body.languages !== undefined) {
      if (!Array.isArray(body.languages)) throw new ValidationError('languages must be an array');
      out.languages = body.languages.map((entry, index) => {
        if (!entry || typeof entry !== 'object') {
          throw new ValidationError(`languages[${index}] must be an object`);
        }
        const item = entry as Record<string, unknown>;
        const code = typeof item.languageCode === 'string' ? item.languageCode.trim() : '';
        if (code.length === 0) {
          throw new ValidationError(`languages[${index}].languageCode must be a non-empty string`);
        }
        const asBool = (key: string): boolean => {
          const value = item[key];
          if (value === undefined) return false;
          if (typeof value !== 'boolean') throw new ValidationError(`languages[${index}].${key} must be a boolean`);
          return value;
        };
        let score: number | null = null;
        if (item.score !== undefined && item.score !== null) {
          if (typeof item.score !== 'number' || Number.isNaN(item.score)) {
            throw new ValidationError(`languages[${index}].score must be a number`);
          }
          score = item.score;
        }
        return {
          languageCode: code,
          isForced: asBool('isForced'),
          isHi: asBool('isHi'),
          audioExclude: asBool('audioExclude'),
          score,
        };
      });
    }
    if (body.cutoff !== undefined) {
      if (body.cutoff !== null && (typeof body.cutoff !== 'number' || !Number.isFinite(body.cutoff))) {
        throw new ValidationError('cutoff must be a number or null');
      }
      out.cutoff = body.cutoff === null ? null : Math.trunc(body.cutoff as number);
    }
    if (body.upgradeAllowed !== undefined) {
      if (typeof body.upgradeAllowed !== 'boolean') throw new ValidationError('upgradeAllowed must be a boolean');
      out.upgradeAllowed = body.upgradeAllowed;
    }
    return out;
  }

  app.get('/api/subtitles/language-profiles', async (_request, reply) => {
    const drizzle = languageProfileHandle();
    if (!drizzle) throw new ValidationError('Database is not available');
    const rows = await drizzle
      .select()
      .from(schema.subtitleLanguageProfiles)
      .orderBy(asc(schema.subtitleLanguageProfiles.id));
    return sendSuccess(reply, rows);
  });

  app.post('/api/subtitles/language-profiles', async (request, reply) => {
    const drizzle = languageProfileHandle();
    if (!drizzle) throw new ValidationError('Database is not available');
    const parsed = normalizeLanguageProfileBody(request.body);
    if (!parsed.name) throw new ValidationError('name is required');
    const existing = (await drizzle
      .select({ id: schema.subtitleLanguageProfiles.id })
      .from(schema.subtitleLanguageProfiles)
      .where(eq(schema.subtitleLanguageProfiles.name, parsed.name))
      .limit(1))[0];
    if (existing) {
      return reply.code(409).send({
        ok: false,
        error: { code: 'CONFLICT', message: `A language profile named "${parsed.name}" already exists` },
      });
    }
    const row = (await drizzle
      .insert(schema.subtitleLanguageProfiles)
      .values({
        name: parsed.name,
        languages: parsed.languages ?? [],
        cutoff: parsed.cutoff ?? null,
        upgradeAllowed: parsed.upgradeAllowed ?? true,
      })
      .returning())[0];
    return reply.code(201).send({ ok: true, data: row });
  });

  app.put('/api/subtitles/language-profiles/:id', async (request, reply) => {
    const drizzle = languageProfileHandle();
    if (!drizzle) throw new ValidationError('Database is not available');
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'language profile');
    const parsed = normalizeLanguageProfileBody(request.body);
    const existing = (await drizzle
      .select({ id: schema.subtitleLanguageProfiles.id })
      .from(schema.subtitleLanguageProfiles)
      .where(eq(schema.subtitleLanguageProfiles.id, id))
      .limit(1))[0];
    if (!existing) throw new NotFoundError(`Language profile ${id} not found`);
    const update: Record<string, unknown> = {};
    if (parsed.name !== undefined) {
      const clash = (await drizzle
        .select({ id: schema.subtitleLanguageProfiles.id })
        .from(schema.subtitleLanguageProfiles)
        .where(eq(schema.subtitleLanguageProfiles.name, parsed.name))
        .limit(1))[0];
      if (clash && clash.id !== id) {
        return reply.code(409).send({
          ok: false,
          error: { code: 'CONFLICT', message: `A language profile named "${parsed.name}" already exists` },
        });
      }
      update.name = parsed.name;
    }
    if (parsed.languages !== undefined) update.languages = parsed.languages;
    if (parsed.cutoff !== undefined) update.cutoff = parsed.cutoff;
    if (parsed.upgradeAllowed !== undefined) update.upgradeAllowed = parsed.upgradeAllowed;
    if (Object.keys(update).length > 0) {
      await drizzle
        .update(schema.subtitleLanguageProfiles)
        .set(update)
        .where(eq(schema.subtitleLanguageProfiles.id, id));
    }
    const row = (await drizzle
      .select()
      .from(schema.subtitleLanguageProfiles)
      .where(eq(schema.subtitleLanguageProfiles.id, id))
      .limit(1))[0];
    return sendSuccess(reply, row);
  });

  app.delete('/api/subtitles/language-profiles/:id', async (request, reply) => {
    const drizzle = languageProfileHandle();
    if (!drizzle) throw new ValidationError('Database is not available');
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'language profile');
    const existing = (await drizzle
      .select({ id: schema.subtitleLanguageProfiles.id })
      .from(schema.subtitleLanguageProfiles)
      .where(eq(schema.subtitleLanguageProfiles.id, id))
      .limit(1))[0];
    if (!existing) throw new NotFoundError(`Language profile ${id} not found`);
    await drizzle
      .delete(schema.subtitleLanguageProfiles)
      .where(eq(schema.subtitleLanguageProfiles.id, id));
    return sendSuccess(reply, { success: true, id });
  });
}
