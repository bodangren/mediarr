import type { FastifyInstance } from 'fastify';
import { ValidationError } from '../../errors/domainErrors';
import { parsePaginationParams, sendPaginatedSuccess, sendSuccess } from '../contracts';
import { normalizeWantedLanguages, parseBoolean, parseDate, parseIdParam } from '../routeUtils';
import type { ApiDependencies } from '../types';
import { getEventLoopHealth } from '../../utils/eventLoopMonitor';

type Severity = 'critical' | 'warning' | 'ok';

const severityWeight: Record<Severity, number> = {
  critical: 3,
  warning: 2,
  ok: 1,
};

function computeSeverity(snapshot: {
  failureCount: number;
  lastErrorMessage?: string | null;
} | null): Severity {
  if (!snapshot) {
    return 'ok';
  }

  if (snapshot.failureCount >= 3) {
    return 'critical';
  }

  if (snapshot.failureCount > 0 || snapshot.lastErrorMessage) {
    return 'warning';
  }

  return 'ok';
}

function validateSettingsPatch(payload: unknown): void {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
    throw new ValidationError('Settings payload must be an object');
  }

  const root = payload as Record<string, unknown>;

  if (root.torrentLimits && typeof root.torrentLimits === 'object') {
    const limits = root.torrentLimits as Record<string, unknown>;
    if (
      limits.maxActiveDownloads !== undefined &&
      (typeof limits.maxActiveDownloads !== 'number' || limits.maxActiveDownloads <= 0)
    ) {
      throw new ValidationError('torrentLimits.maxActiveDownloads must be a positive number');
    }
  }

  if (root.wantedLanguages !== undefined) {
    if (!Array.isArray(root.wantedLanguages)) {
      throw new ValidationError('wantedLanguages must be an array of language codes');
    }

    const invalid = root.wantedLanguages.some(
      item => typeof item !== 'string' || item.trim().length === 0,
    );
    if (invalid) {
      throw new ValidationError('wantedLanguages must only contain non-empty strings');
    }
  }

  if (root.streaming !== undefined) {
    if (!root.streaming || typeof root.streaming !== 'object' || Array.isArray(root.streaming)) {
      throw new ValidationError('streaming must be an object');
    }

    const streaming = root.streaming as Record<string, unknown>;

    if (
      streaming.discoveryEnabled !== undefined &&
      typeof streaming.discoveryEnabled !== 'boolean'
    ) {
      throw new ValidationError('streaming.discoveryEnabled must be a boolean');
    }

    if (streaming.discoveryServiceName !== undefined) {
      if (
        typeof streaming.discoveryServiceName !== 'string' ||
        streaming.discoveryServiceName.trim().length === 0
      ) {
        throw new ValidationError('streaming.discoveryServiceName must be a non-empty string');
      }
    }

    if (streaming.defaultUserId !== undefined) {
      if (
        typeof streaming.defaultUserId !== 'string' ||
        streaming.defaultUserId.trim().length === 0
      ) {
        throw new ValidationError('streaming.defaultUserId must be a non-empty string');
      }
    }

    if (streaming.watchedThreshold !== undefined) {
      if (
        typeof streaming.watchedThreshold !== 'number' ||
        !Number.isFinite(streaming.watchedThreshold) ||
        streaming.watchedThreshold <= 0 ||
        streaming.watchedThreshold > 1
      ) {
        throw new ValidationError('streaming.watchedThreshold must be a number between 0 and 1');
      }
    }

    if (
      streaming.subtitleDirectory !== undefined &&
      streaming.subtitleDirectory !== null &&
      typeof streaming.subtitleDirectory !== 'string'
    ) {
      throw new ValidationError('streaming.subtitleDirectory must be a string or null');
    }
  }
}

function parseActivityFilters(query: Record<string, unknown>) {
  return {
    eventType: typeof query.eventType === 'string' ? query.eventType as any : undefined,
    sourceModule:
      typeof query.sourceModule === 'string' ? query.sourceModule : undefined,
    entityRef: typeof query.entityRef === 'string' ? query.entityRef : undefined,
    success:
      query.success === undefined ? undefined : parseBoolean(query.success),
    from: parseDate(query.from),
    to: parseDate(query.to),
  };
}


const CLIENT_SETTINGS_SECTIONS = [
  'wantedLanguages',
  'torrentLimits',
  'streaming',
  'mediaManagement',
  'schedulerIntervals',
  'logging',
] as const;

/**
 * Redacted settings projection for the TV (owner console #3, 2026-12-19): never apiKeys, security,
 * host, pathVisibility or update. The SPA's GET /api/settings still returns the full blob (audit
 * F-05, not changed in this program).
 */
function projectClientSettings(settings: unknown): Record<string, unknown> {
  const root = (settings ?? {}) as Record<string, unknown>;
  const projection: Record<string, unknown> = {};
  for (const section of CLIENT_SETTINGS_SECTIONS) {
    if (root[section] !== undefined) projection[section] = root[section];
  }
  return projection;
}

const CLIENT_TORRENT_LIMIT_KEYS = new Set([
  'maxActiveDownloads',
  'maxActiveSeeds',
  'globalDownloadLimitKbps',
  'globalUploadLimitKbps',
  'seedRatioLimit',
  'seedTimeLimitMinutes',
  'seedLimitAction',
]);

const CLIENT_STREAMING_KEYS = new Set(['discoveryEnabled', 'watchedThreshold']);

const CLIENT_SCHEDULER_KEYS: Record<string, { min: number; max: number }> = {
  rssSyncMinutes: { min: 1, max: 1440 },
  availabilityCheckMinutes: { min: 1, max: 1440 },
  wantedSearchMinutes: { min: 1, max: 1440 },
  torrentMonitoringSeconds: { min: 1, max: 3600 },
};

/** Strict validator for PATCH /api/settings/client: only TV-safe fields, unknown keys rejected. */
function validateClientSettingsPatch(payload: unknown): Record<string, unknown> {
  if (!payload || typeof payload !== 'object' || Array.isArray(payload)) {
    throw new ValidationError('Settings payload must be an object');
  }
  const root = payload as Record<string, unknown>;
  const allowedRoot = new Set(['wantedLanguages', 'torrentLimits', 'streaming', 'schedulerIntervals']);
  for (const key of Object.keys(root)) {
    if (!allowedRoot.has(key)) {
      throw new ValidationError(`'${key}' cannot be changed from the TV settings endpoint`);
    }
  }
  const patch: Record<string, unknown> = {};
  if (root.wantedLanguages !== undefined) {
    patch.wantedLanguages = normalizeWantedLanguages(root.wantedLanguages);
  }
  if (root.torrentLimits !== undefined) {
    const limits = root.torrentLimits;
    if (!limits || typeof limits !== 'object' || Array.isArray(limits)) {
      throw new ValidationError('torrentLimits must be an object');
    }
    const out: Record<string, unknown> = {};
    for (const [key, value] of Object.entries(limits as Record<string, unknown>)) {
      if (key === 'incompleteDirectory' || key === 'completeDirectory') {
        throw new ValidationError('Download directories cannot be changed from the TV settings endpoint');
      }
      if (!CLIENT_TORRENT_LIMIT_KEYS.has(key)) {
        throw new ValidationError(`Unknown torrentLimits field '${key}'`);
      }
      if (key === 'maxActiveDownloads' || key === 'maxActiveSeeds') {
        if (typeof value !== 'number' || !Number.isFinite(value) || value < 1 || value > 100) {
          throw new ValidationError(`torrentLimits.${key} must be a number between 1 and 100`);
        }
        out[key] = Math.floor(value);
      } else if (key === 'globalDownloadLimitKbps' || key === 'globalUploadLimitKbps') {
        if (value !== null && (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > 10_000_000)) {
          throw new ValidationError(`torrentLimits.${key} must be a non-negative number or null`);
        }
        out[key] = value === null ? null : Math.round(value);
      } else if (key === 'seedRatioLimit' || key === 'seedTimeLimitMinutes') {
        if (typeof value !== 'number' || !Number.isFinite(value) || value < 0 || value > 100_000) {
          throw new ValidationError(`torrentLimits.${key} must be a non-negative number`);
        }
        out[key] = value;
      } else if (key === 'seedLimitAction') {
        if (value !== 'pause' && value !== 'remove') {
          throw new ValidationError("torrentLimits.seedLimitAction must be 'pause' or 'remove'");
        }
        out[key] = value;
      }
    }
    patch.torrentLimits = out;
  }
  if (root.streaming !== undefined) {
    const streaming = root.streaming;
    if (!streaming || typeof streaming !== 'object' || Array.isArray(streaming)) {
      throw new ValidationError('streaming must be an object');
    }
    const out: Record<string, unknown> = {};
    for (const [key, value] of Object.entries(streaming as Record<string, unknown>)) {
      if (!CLIENT_STREAMING_KEYS.has(key)) {
        throw new ValidationError(`streaming.${key} cannot be changed from the TV settings endpoint`);
      }
      if (key === 'discoveryEnabled') {
        if (typeof value !== 'boolean') {
          throw new ValidationError('streaming.discoveryEnabled must be a boolean');
        }
        out[key] = value;
      } else if (key === 'watchedThreshold') {
        if (typeof value !== 'number' || !Number.isFinite(value) || value <= 0 || value > 1) {
          throw new ValidationError('streaming.watchedThreshold must be a number between 0 and 1');
        }
        out[key] = value;
      }
    }
    patch.streaming = out;
  }
  if (root.schedulerIntervals !== undefined) {
    const intervals = root.schedulerIntervals;
    if (!intervals || typeof intervals !== 'object' || Array.isArray(intervals)) {
      throw new ValidationError('schedulerIntervals must be an object');
    }
    const out: Record<string, unknown> = {};
    for (const [key, value] of Object.entries(intervals as Record<string, unknown>)) {
      const bounds = CLIENT_SCHEDULER_KEYS[key];
      if (!bounds) {
        throw new ValidationError(`Unknown schedulerIntervals field '${key}'`);
      }
      if (typeof value !== 'number' || !Number.isFinite(value) || value < bounds.min || value > bounds.max) {
        throw new ValidationError(`schedulerIntervals.${key} must be between ${bounds.min} and ${bounds.max}`);
      }
      out[key] = Math.round(value);
    }
    patch.schedulerIntervals = out;
  }
  return patch;
}

export function registerOperationsRoutes(
  app: FastifyInstance,
  deps: ApiDependencies,
): void {
  app.get('/api/activity', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          page: { type: ['number', 'string'] },
          pageSize: { type: ['number', 'string'] },
          eventType: { type: 'string' },
          sourceModule: { type: 'string' },
          entityRef: { type: 'string' },
          success: { type: ['boolean', 'string'] },
          from: { type: 'string' },
          to: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.activityEventRepository?.query) {
      throw new ValidationError('Activity event repository is not configured');
    }

    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const filters = parseActivityFilters(query);

    const result = await deps.activityEventRepository.query({
      ...filters,
      page: pagination.page,
      pageSize: pagination.pageSize,
    });

    return sendPaginatedSuccess(reply, result.items, {
      page: result.page,
      pageSize: result.pageSize,
      totalCount: result.total,
    });
  });

  app.delete('/api/activity', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          eventType: { type: 'string' },
          sourceModule: { type: 'string' },
          entityRef: { type: 'string' },
          success: { type: ['boolean', 'string'] },
          from: { type: 'string' },
          to: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.activityEventRepository?.clear) {
      throw new ValidationError('Activity event repository is not configured');
    }

    const query = request.query as Record<string, unknown>;
    const filters = parseActivityFilters(query);
    const deletedCount = await deps.activityEventRepository.clear(filters);

    return sendSuccess(reply, { deletedCount });
  });

  app.patch('/api/activity/:id/fail', async (request, reply) => {
    if (!deps.activityEventRepository?.markAsFailed) {
      throw new ValidationError('Activity event repository is not configured');
    }

    const params = request.params as { id?: string };
    const id = parseIdParam(params.id ?? '', 'activity event');
    const updated = await deps.activityEventRepository.markAsFailed(id);

    if (!updated) {
      throw new ValidationError('Activity event not found');
    }

    return sendSuccess(reply, updated);
  });

  app.post('/api/activity/:id/retry-import', async (request, reply) => {
    if (!deps.importManager?.retryImportByActivityEventId) {
      throw new ValidationError('Import manager is not configured');
    }

    const params = request.params as { id?: string };
    const id = parseIdParam(params.id ?? '', 'activity event');
    await deps.importManager.retryImportByActivityEventId(id);

    return sendSuccess(reply, {
      id,
      retried: true,
    });
  });

  app.get('/api/activity/export', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          eventType: { type: 'string' },
          sourceModule: { type: 'string' },
          entityRef: { type: 'string' },
          success: { type: ['boolean', 'string'] },
          from: { type: 'string' },
          to: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.activityEventRepository?.export) {
      throw new ValidationError('Activity event repository is not configured');
    }

    const query = request.query as Record<string, unknown>;
    const filters = parseActivityFilters(query);
    const items = await deps.activityEventRepository.export(filters);

    return sendSuccess(reply, {
      items,
      totalCount: items.length,
      exportedAt: new Date().toISOString(),
    });
  });

  app.get('/api/health', async (_request, reply) => {
    if (!deps.indexerRepository?.findAll) {
      throw new ValidationError('Indexer repository is not configured');
    }

    const indexers = await deps.indexerRepository.findAll();

    const snapshots = await Promise.all(indexers.map(async indexer => {
      const snapshot = deps.indexerHealthRepository?.getByIndexerId
        ? await deps.indexerHealthRepository.getByIndexerId(indexer.id)
        : null;
      const severity = computeSeverity(snapshot as any);

      return {
        indexerId: indexer.id,
        indexerName: indexer.name,
        severity,
        snapshot,
      };
    }));

    snapshots.sort((left, right) => {
      return severityWeight[right.severity] - severityWeight[left.severity];
    });

    const overall = snapshots[0]?.severity ?? 'ok';

    // Additive scheduler + event-loop health — only included when available.
    // Pre-existing health consumers that ignore these fields keep working.
    const responseBody: {
      status: typeof overall;
      indexers: typeof snapshots;
      scheduler?: ReturnType<NonNullable<typeof deps.scheduler>['getHealth']>;
      eventLoop?: ReturnType<typeof getEventLoopHealth>;
    } = {
      status: overall,
      indexers: snapshots,
    };
    if (deps.scheduler) {
      responseBody.scheduler = deps.scheduler.getHealth();
    }
    responseBody.eventLoop = getEventLoopHealth();

    return sendSuccess(reply, responseBody);
  });

  app.get('/api/settings', async (_request, reply) => {
    if (!deps.settingsService?.get) {
      throw new ValidationError('Settings service is not configured');
    }

    return sendSuccess(reply, await deps.settingsService.get());
  });

  app.patch('/api/settings', {
    schema: {
      body: {
        type: 'object',
        properties: {
          torrentLimits: { type: 'object' },
          schedulerIntervals: { type: 'object' },
          pathVisibility: { type: 'object' },
          apiKeys: { type: 'object' },
          wantedLanguages: { type: 'array', items: { type: 'string' } },
          host: { type: 'object' },
          security: { type: 'object' },
          logging: { type: 'object' },
          update: { type: 'object' },
          streaming: { type: 'object' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.settingsService?.update) {
      throw new ValidationError('Settings service is not configured');
    }

    const payload = (request.body ?? {}) as Record<string, unknown>;
    validateSettingsPatch(payload);

    const updated = await deps.settingsService.update(payload as any);
    return sendSuccess(reply, updated);
  });

  // --- TV-safe client settings (owner console #3, 2026-12-19) ---------------------------------
  // The TV reads/writes only this redacted projection; apiKeys/security/host/pathVisibility/update
  // are not in it, and download directories are not writable through it.

  app.get('/api/settings/client', async (_request, reply) => {
    if (!deps.settingsService?.get) {
      throw new ValidationError('Settings service is not configured');
    }
    return sendSuccess(reply, projectClientSettings(await deps.settingsService.get()));
  });

  app.patch('/api/settings/client', {
    schema: {
      body: {
        type: 'object',
        properties: {
          wantedLanguages: { type: 'array', items: { type: 'string' } },
          torrentLimits: { type: 'object' },
          streaming: { type: 'object' },
          schedulerIntervals: { type: 'object' },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.settingsService?.update) {
      throw new ValidationError('Settings service is not configured');
    }
    const patch = validateClientSettingsPatch(request.body ?? {});
    const updated = await deps.settingsService.update(patch as any);
    const limits = patch.torrentLimits as Record<string, unknown> | undefined;
    if (
      limits &&
      (limits.globalDownloadLimitKbps !== undefined || limits.globalUploadLimitKbps !== undefined) &&
      deps.torrentManager?.setSpeedLimits
    ) {
      // Persisted + applied right away: the settings have no separate apply step, unlike the SPA's
      // download-client PUT which applied the runtime limits separately.
      const runtime: { download?: number; upload?: number } = {};
      if (limits.globalDownloadLimitKbps !== undefined) {
        runtime.download = limits.globalDownloadLimitKbps === null
          ? -1
          : (limits.globalDownloadLimitKbps as number) * 1024;
      }
      if (limits.globalUploadLimitKbps !== undefined) {
        runtime.upload = limits.globalUploadLimitKbps === null
          ? -1
          : (limits.globalUploadLimitKbps as number) * 1024;
      }
      await deps.torrentManager.setSpeedLimits(runtime);
    }
    return sendSuccess(reply, projectClientSettings(updated));
  });
}
