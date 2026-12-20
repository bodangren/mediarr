import Fastify, { type FastifyInstance } from 'fastify';
import multipart from '@fastify/multipart';
import { registerApiErrorHandler } from './errors';
import { ApiEventHub } from './eventHub';
import { registerBackupRoutes } from './routes/backupRoutes';
import { registerBlocklistRoutes } from './routes/blocklistRoutes';
import { registerCollectionRoutes } from './routes/collectionRoutes';
import { registerCategorySettingsRoutes } from './routes/categorySettingsRoutes';
import { registerCustomFormatRoutes } from './routes/customFormatRoutes';
import { registerDownloadClientRoutes } from './routes/downloadClientRoutes';
import { registerEventsRoutes } from './routes/eventsRoutes';
import { registerTestRoutes } from './routes/testRoutes';
import { registerClientErrorRoutes } from './routes/clientErrorRoutes';
import { registerReportRoutes } from './routes/reportRoutes';
import { compressJsonPayload } from './responseCompression';
import { registerFilesystemRoutes } from './routes/filesystemRoutes';
import { registerFilterRoutes } from './routes/filterRoutes';
import { registerImportListRoutes } from './routes/importListRoutes';
import { registerImportRoutes } from './routes/importRoutes';
import { registerLibraryRoutes } from './routes/libraryRoutes';
import { registerAdultLibraryRoutes } from './routes/adultLibraryRoutes';
import { registerYoutubeRoutes } from './routes/youtubeRoutes';
import { registerMusicRoutes } from './routes/musicRoutes';
import { registerIndexerRoutes } from './routes/indexerRoutes';

import { registerLogsRoutes } from './routes/logsRoutes';
import { registerMediaRoutes } from './routes/mediaRoutes';
import { registerMediaSettingsRoutes } from './routes/mediaSettingsRoutes';
import { registerMovieRoutes } from './routes/movieRoutes';
import { registerLibrarySearchRoutes } from './routes/librarySearchRoutes';
import { registerNotificationRoutes } from './routes/notificationRoutes';
import { registerOperationsRoutes } from './routes/operationsRoutes';
import { registerProxySettingsRoutes } from './routes/proxySettingsRoutes';
import { registerQualityProfileRoutes } from './routes/qualityProfileRoutes';
import { registerReleaseRoutes } from './routes/releaseRoutes';
import { registerSeriesRoutes } from './routes/seriesRoutes';
import { registerEpisodeThumbnailRoutes } from './routes/episodeThumbnailRoutes';
import { registerPlaybackRoutes } from './routes/playbackRoutes';
import { registerCalendarRoutes } from './routes/calendarRoutes';
import { registerDashboardRoutes } from './routes/dashboardRoutes';
import { registerStatsRoutes } from './routes/statsRoutes';
import { registerSubtitleRoutes } from './routes/subtitleRoutes';
import { registerDiscoverRoutes } from './routes/discoverRoutes';
import { registerInboxRoutes } from './routes/inboxRoutes';
import { registerCutoffUnmetRoutes } from './routes/cutoffUnmetRoutes';
import { registerTagRoutes } from './routes/tagRoutes';
import { registerSystemRoutes } from './routes/systemRoutes';
import { registerTorrentRoutes } from './routes/torrentRoutes';
import { registerUpdatesRoutes } from './routes/updatesRoutes';
import { registerSetupRoutes } from './routes/setupRoutes';
import { registerImageRoutes } from './routes/imageRoutes';
import { registerClientUpdateRoutes } from './routes/clientUpdateRoutes';
import { registerMetadataRoutes } from './routes/metadataRoutes';
import { registerSchedulerRoutes } from './routes/schedulerRoutes';
import type { ApiDependencies, ApiServerOptions } from './types';

interface PollState {
  lastActivityId?: number;
  lastHealthSignature?: string;
}

function stableSignature(value: unknown): string {
  return JSON.stringify(value, (_key, entry) => {
    if (entry instanceof Date) {
      return entry.toISOString();
    }

    return entry;
  });
}

async function pollTorrentStats(
  deps: ApiDependencies,
  eventHub: ApiEventHub,
): Promise<void> {
  if (!deps.torrentManager?.getTorrentsStatus) {
    return;
  }

  const stats = await deps.torrentManager.getTorrentsStatus();
  eventHub.publish('torrent:stats', stats);
}

async function pollActivity(
  deps: ApiDependencies,
  eventHub: ApiEventHub,
  state: PollState,
): Promise<void> {
  if (!deps.activityEventRepository?.query) {
    return;
  }

  const queried = await deps.activityEventRepository.query({
    page: 1,
    pageSize: 20,
  });

  if (queried.items.length === 0) {
    return;
  }

  const newest = queried.items[0];
  if (state.lastActivityId === undefined) {
    if (newest?.id !== undefined) {
      state.lastActivityId = newest.id;
    }
    return;
  }

  const freshItems = queried.items
    .filter(item => item.id > (state.lastActivityId ?? 0))
    .sort((left, right) => left.id - right.id);

  for (const event of freshItems) {
    eventHub.publish('activity:new', event);
    state.lastActivityId = event.id;
  }
}

async function pollHealth(
  deps: ApiDependencies,
  eventHub: ApiEventHub,
  state: PollState,
): Promise<void> {
  if (!deps.indexerRepository?.findAll || !deps.indexerHealthRepository?.getByIndexerId) {
    return;
  }

  const indexers = await deps.indexerRepository.findAll();
  const health = await Promise.all(indexers.map(async indexer => ({
    indexerId: indexer.id,
    indexerName: indexer.name,
    snapshot: await deps.indexerHealthRepository!.getByIndexerId(indexer.id),
  })));

  const signature = stableSignature(health);

  if (state.lastHealthSignature === undefined) {
    state.lastHealthSignature = signature;
    return;
  }

  if (signature !== state.lastHealthSignature) {
    eventHub.publish('health:update', health);
    state.lastHealthSignature = signature;
  }
}

export function createApiServer(
  dependencies: ApiDependencies,
  options: ApiServerOptions = {},
): FastifyInstance {
  const app = Fastify({
    logger: options.logger ?? false,
    // SPA/TV clients keep SSE and keep-alive connections open; without this Fastify's close() waits
    // for them indefinitely and blocks systemd restarts (measured 2026-11-09: app.close() hung >5 s).
    forceCloseConnections: true,
    ajv: {
      customOptions: {
        allowUnionTypes: true,
      },
    },
  });

  const eventHub = dependencies.eventHub ?? new ApiEventHub(options.heartbeatIntervalMs ?? 30000);

  app.setErrorHandler((error, request, reply) => {
    return registerApiErrorHandler(request, reply, error);
  });

  app.register(multipart, {
    limits: {
      fileSize: 10 * 1024 * 1024,
      files: 1,
    },
  });

  registerSeriesRoutes(app, dependencies);
  registerEpisodeThumbnailRoutes(app, dependencies);
  registerPlaybackRoutes(app, dependencies);
  registerCalendarRoutes(app, dependencies);
  registerDashboardRoutes(app, dependencies);
  registerStatsRoutes(app, dependencies);
  registerMovieRoutes(app, dependencies);
  registerLibrarySearchRoutes(app, dependencies);
  registerMediaRoutes(app, dependencies);

  // -arr domain routes stay dark in slim mode: they are not registered at all,
  // so unmatched requests return 404 instead of hitting a partially
  // initialised handler. Full mode (default) registers everything, unchanged.
  if (!options.slimMode) {
    registerReleaseRoutes(app, dependencies);
    registerTorrentRoutes(app, dependencies);
    registerIndexerRoutes(app, dependencies);
    registerSubtitleRoutes(app, dependencies);
  }

  registerDiscoverRoutes(app, dependencies);
  registerInboxRoutes(app, dependencies);
  registerCutoffUnmetRoutes(app, dependencies);
  registerTagRoutes(app, dependencies);

  registerOperationsRoutes(app, dependencies);
  registerProxySettingsRoutes(app, dependencies);

  if (!options.slimMode) {
    registerCategorySettingsRoutes(app, dependencies);
  }

  registerEventsRoutes(app, eventHub);
  registerSystemRoutes(app, dependencies, eventHub);
  registerBackupRoutes(app, dependencies);
  registerLogsRoutes(app, dependencies);
  registerUpdatesRoutes(app, dependencies);
  registerSetupRoutes(app, dependencies);

  if (!options.slimMode) {
    registerNotificationRoutes(app, dependencies);
    registerBlocklistRoutes(app, dependencies);
    registerQualityProfileRoutes(app, dependencies);
    registerDownloadClientRoutes(app, dependencies);
  }

  registerMediaSettingsRoutes(app, dependencies);
  registerImageRoutes(app, dependencies);
  registerClientUpdateRoutes(app);
  registerMetadataRoutes(app, dependencies);

  if (dependencies.scheduler && dependencies.settingsService && dependencies.taskExecutionsRepository) {
    dependencies.scheduler.setTaskExecutionsRepository(dependencies.taskExecutionsRepository);

    registerSchedulerRoutes(app, {
      scheduler: dependencies.scheduler,
      settingsService: dependencies.settingsService,
      taskExecutionsRepository: dependencies.taskExecutionsRepository,
    });
  } else if (dependencies.scheduler) {
    throw new Error('Scheduler API requires settings and task execution repositories');
  }

  if (!options.slimMode) {
    registerCustomFormatRoutes(app, dependencies);
    registerImportListRoutes(app, dependencies);
  }

  registerFilterRoutes(app, dependencies);
  registerCollectionRoutes(app, dependencies);
  registerFilesystemRoutes(app, dependencies);
  registerImportRoutes(app, dependencies);
  registerLibraryRoutes(app, dependencies);
  registerAdultLibraryRoutes(app, dependencies);
  registerYoutubeRoutes(app, dependencies);
  registerMusicRoutes(app, dependencies);
  registerTestRoutes(app, eventHub);
  // TV client error ingestion: available in every mode, including slim.
  registerClientErrorRoutes(app);
  registerReportRoutes(app);

  const pollState: PollState = {};
  const intervals: NodeJS.Timeout[] = [];

  app.addHook('onReady', async () => {
    intervals.push(
      setInterval(() => {
        void pollTorrentStats(dependencies, eventHub).catch(error => {
          console.error('Failed to poll torrent stats:', error);
        });
      }, options.torrentStatsIntervalMs ?? 5000),
    );

    intervals.push(
      setInterval(() => {
        void pollActivity(dependencies, eventHub, pollState).catch(error => {
          console.error('Failed to poll activity:', error);
        });
      // 1 s was aggressive: each poll is a query against a table that can hold
      // hundreds of thousands of rows. 5 s still feels live over SSE.
      }, options.activityPollIntervalMs ?? 5000),
    );

    intervals.push(
      setInterval(() => {
        void pollHealth(dependencies, eventHub, pollState).catch(error => {
          console.error('Failed to poll health:', error);
        });
      }, options.healthPollIntervalMs ?? 3000),
    );
  });

  app.addHook('onClose', async () => {
    for (const timer of intervals) {
      clearInterval(timer);
    }

    eventHub.close();
  });

  app.addHook('onSend', async (request, reply, payload) => compressJsonPayload(request, reply, payload));

  return app;
}
