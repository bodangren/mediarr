import path from 'node:path';
import { existsSync } from 'node:fs';
import { appendFile, copyFile, mkdir, readdir, readFile, rename, stat, unlink, writeFile } from 'node:fs/promises';
import type { DatabaseClient } from './db/drizzleClient';
import type { ApiDependencies } from './api/types';
import { ApiEventHub } from './api/eventHub';
import { ActivityEventRepository } from './repositories/ActivityEventRepository';
import { TaskExecutionsRepository } from './repositories/TaskExecutionsRepository';
import {
  type AppSettingsPayload,
  AppSettingsRepository,
} from './repositories/AppSettingsRepository';
import { CollectionRepository } from './repositories/CollectionRepository';
import { CustomFormatRepository } from './repositories/CustomFormatRepository';
import { DownloadClientRepository } from './repositories/DownloadClientRepository';
import { ImportListRepository } from './repositories/ImportListRepository';
import { IndexerHealthRepository } from './repositories/IndexerHealthRepository';
import { IndexerRepository } from './repositories/IndexerRepository';
import { MediaRepository } from './repositories/MediaRepository';
import { NotificationRepository } from './repositories/NotificationRepository';
import { PlaybackRepository } from './repositories/PlaybackRepository';
import { QualityProfileRepository } from './repositories/QualityProfileRepository';
import { SubtitleVariantRepository } from './repositories/SubtitleVariantRepository';
import { TorrentRepository } from './repositories/TorrentRepository';
import { seedCategories } from './seeds/categories';
import { seedQualityDefinitions, seedQualityProfiles } from './seeds/qualities';
import { seedSmartDefaults } from './seeds/smartDefaults';
import { ActivityEventEmitter } from './services/ActivityEventEmitter';
import { runMusicLibraryScan } from './services/MusicLibraryScan';
import { runAdultLibraryImport } from './services/AdultLibraryScan';
import { ImportManager } from './services/ImportManager';
import { Organizer } from './services/Organizer';
import { CollectionService } from './services/CollectionService';
import { SimilarTitlesService } from './services/SimilarTitlesService';
import { SubtitleRequestQueue } from './services/SubtitleRequestQueue';
import {
  DataDirectoryInitializer,
  resolveRequiredDataDirectories,
} from './services/DataDirectoryInitializer';
import {
  createRuntimeTorrentManager,
  type TorrentRuntimePaths,
} from './services/createRuntimeTorrentManager';
import {
  BrowserAcceptanceIndexer,
  BrowserAcceptanceTorrentManager,
} from './services/BrowserAcceptanceAcquisitionFixture';
import {
  ImportListProviderRegistry,
  ImportListSyncService,
  TMDBListProvider,
  TMDBPopularProvider,
} from './services/importLists';
import { MediaSearchService } from './services/MediaSearchService';
import { MediaService } from './services/MediaService';
import { MetadataProvider } from './services/MetadataProvider';
import { MetadataRefreshService } from './services/MetadataRefreshService';
import { BrowserAcceptanceMetadataProvider } from './services/BrowserAcceptanceMetadataProvider';
import { BrowserAcceptanceSubtitleProvider } from './services/BrowserAcceptanceSubtitleProvider';
import { PlaybackService } from './services/PlaybackService';
import { OpenSubtitlesProvider } from './services/providers/OpenSubtitlesProvider';
import { AssrtProvider } from './services/providers/AssrtProvider';
import { SubdlProvider } from './services/providers/SubdlProvider';
import { RssSyncService } from './services/RssSyncService';
import { type SchedulerStateRepository, Scheduler } from './services/Scheduler';
import {
  MEDIA_FILE_EXTENSIONS,
  SubtitleSyncService,
  findSidecarCandidates,
  orderCandidatesByRecentPlayback,
} from './services/SubtitleSyncService';
import { extractEmbeddedChineseSubtitles } from './services/EmbeddedSubtitleExtraction';
import { normalizeSubtitleFiles } from './services/SubtitleScriptNormalizer';
import { backfillMovieCollections } from './services/collectionBackfill';
import { FfsubsyncAligner } from './services/FfsubsyncAligner';
import { listMediaFilesRecursive, reconcileYoutubePaths } from './services/YoutubePathReconcile';
import { dedupeYoutubeRows } from './services/YoutubeDedupe';
import { backfillYoutubeDates } from './services/YoutubeDates';
import { runPodcastRetention } from './services/YoutubePodcastRetentionRunner';
import { backfillAdultDerivedTags } from './services/AdultSeriesTags';
import { planPodcastQueueTrim } from './services/YoutubePodcastRetention';
import { executeQuarantine, planQuarantine } from './services/QuarantineService';
import { sweepEmbeddedTracks } from './services/EmbeddedTrackSweep';
import { BilingualSubtitleService } from './services/BilingualSubtitleService';
import { ensureLibraryRegistry } from './services/LibraryRegistry';
import { and, asc, eq, inArray, isNull, or, sql } from 'drizzle-orm';
import * as dbSchema from './db/schema';
import { orderSubtitlePathsByPriority } from './services/SubtitlePathPriority';
import { MiniMaxTranslator } from './services/MiniMaxTranslator';
import { XiaomiTranslator } from './services/XiaomiTranslator';
import { FallbackTranslator } from './services/FallbackTranslator';
import { SettingsService } from './services/SettingsService';
import { SubtitleAutomationService } from './services/SubtitleAutomationService';
import { SubtitleInventoryApiService } from './services/SubtitleInventoryApiService';
import { SubtitleNamingService } from './services/SubtitleNamingService';
import { SubtitleProviderFactory } from './services/SubtitleProviderFactory';
import { SubtitleScoringService } from './services/SubtitleScoringService';
import { ProviderBackedSubtitleFetchProvider } from './services/ProviderBackedSubtitleFetchProvider';
import { DiscoveryService } from './services/DiscoveryService';
import { VariantMissingSubtitleService } from './services/VariantMissingSubtitleService';
import { VariantSubtitleFetchService } from './services/VariantSubtitleFetchService';
import { VariantWantedService } from './services/VariantWantedService';
import { VariantBackfillService } from './services/VariantBackfillService';
import { VariantInventoryIndexer } from './services/VariantInventoryIndexer';
import { ProbeMetadataParser } from './services/ProbeMetadataParser';
import { FfprobeMetadataProbe } from './services/FfprobeMetadataProbe';
import { createVariantLifecycle, type VariantLifecycle } from './services/VariantLifecycle';
import { WantedService } from './services/WantedService';
import { WantedSearchService } from './services/WantedSearchService';
import { RssMediaMonitor } from './services/RssMediaMonitor';
import { BackupService } from './services/BackupService';
import { EpisodeFileLinker } from './services/EpisodeFileLinker';
import { LibraryScanService } from './services/LibraryScanService';
import { EpisodeThumbnailService } from './services/EpisodeThumbnailService';
import { LibraryFolderImportService } from './services/LibraryFolderImportService';
import { downloadPending, pollAllSubscriptions, runRetention } from './services/YoutubeAutomation';
import { appendNightlyReceipt, buildNightlyReceipt, readIngestReceipts } from './services/MusicAutomation';
import { applyTidy, planTidy } from './services/StagingTidyService';
import { AdultThumbnailService, generateMissingAdultThumbnails } from './services/AdultThumbnailService';
import { snapshotCoverage } from './services/SubtitleCoverageAutomation';
import { queuePriorityWanted } from './services/SubtitleCoverageWanted';
import { globalLogBuffer } from './services/LogReaderService';
import { NotificationDispatchService } from './services/NotificationDispatchService';
import { NotificationTransportRegistry } from './services/notifications/NotificationTransportRegistry';
import { SeedingProtector } from './services/SeedingProtector';
import { SystemHealthService } from './services/SystemHealthService';
import { UpdateService } from './services/updates/UpdateService';
import { CatalogCache } from './services/indexers/CatalogCache';
import { DefinitionLoader } from './indexers/DefinitionLoader';
import { IndexerFactory } from './indexers/IndexerFactory';
import { HttpClient } from './indexers/HttpClient';
import { IndexerTester } from './indexers/IndexerTester';
import { IndexerServiceDiscovery } from './services/discovery/IndexerServiceDiscovery';
import { onReleaseParserDegraded } from './services/ReleaseParser';
import { PlaybackActivityGate } from './services/PlaybackActivityGate';
import { HeavyJobGate, runExclusiveHeavyJob } from './services/HeavyJobGate';
import { PlaybackSessionRegistry } from './services/PlaybackSessionRegistry';
import { formatQuarantineSummary, reportQuarantine } from './services/QuarantineReport';
import { buildEngineNightlyReceipt, formatEngineNightlyReceipt } from './services/NightlyReceipt';
/** One gate shared by every heavy job: it compares consecutive positions. */
let sharedPlaybackGate: PlaybackActivityGate | null = null;

/**
 * Heavy media jobs (downloads, transcodes, thumbnails, probes) all read or write the USB
 * volume that the TV streams from. When someone is actually watching (position moving, not
 * just a paused client beaconing) they stand down for this pass: contention is what made
 * the owner's playback drop frames on 2026-11-21 while yt-dlp and ffmpeg were working the
 * same drive (load average 6.5).
 */
async function deferHeavyJobDuringPlayback(
  prisma: any,
  job: string,
  registry?: PlaybackSessionRegistry | null,
): Promise<boolean> {
  try {
    // Explicit signal first: the client tells us the moment it is playing, with no
    // 10-second beacon lag and no guessing from position deltas. When the registry holds
    // any session at all, its answer is authoritative — the DB fallback only exists for
    // clients that never send the signal, and mixing the two delayed release on pause.
    if (registry && registry.active().length > 0) {
      if (!registry.isPlaying()) return false;
      console.log(`${job}: deferred while a playback session is active.`);
      return true;
    }
    sharedPlaybackGate ??= new PlaybackActivityGate(prisma);
    if (!(await sharedPlaybackGate.isActive())) return false;
  } catch {
    return false;
  }
  console.log(`${job}: deferred while a playback session is active.`);
  return true;
}

/**
 * Registers a scheduler job that must not overlap other heavy jobs. Skips (and logs) when the gate
 * is held, which keeps library-wide sweeps from piling on top of a download or a transcode.
 */
function scheduleHeavy(
  scheduler: Scheduler,
  gate: HeavyJobGate,
  name: string,
  cronExpression: string,
  body: () => Promise<void>,
  options: { retryOnIdle?: boolean } = {},
): void {
  scheduler.schedule(name, cronExpression, async () => {
    await runExclusiveHeavyJob(gate, name, body, (message) => console.log(message), options);
  });
}


export interface ServiceContainerOptions {
  /**
   * When true, the -arr domains (torrent engine, indexers, RSS sync, import
   * lists, subtitle automation, notifications, quality-profile seeds) are not
   * instantiated and their cron entries and API routes stay dark.
   */
  slim: boolean;
  prisma: DatabaseClient | Record<string, any>;
  /** Resolved database URL, used to derive the backup directory. */
  databaseUrl: string;
  /** Resolved application settings snapshot (loaded by the entrypoint). */
  settings: AppSettingsPayload;
  /** Environment overrides; defaults to process.env. */
  env?: NodeJS.ProcessEnv;
  /** Test seam: override the scheduler state repository (null disables persistence). */
  schedulerStateRepository?: SchedulerStateRepository | null;
  /** Test seam: substitute the torrent-engine factory (defaults to the real engine). */
  createTorrentManager?: (
    repository: TorrentRepository,
    paths?: TorrentRuntimePaths,
  ) => Promise<unknown>;
}

/**
 * The -arr domain services. Only instantiated in full mode; `null` in slim
 * mode, which is how the container advertises that the domains are dark.
 */
export interface ArrServices {
  torrentManager: unknown;
  indexerFactory: IndexerFactory;
  indexerTester: IndexerTester;
  indexerServiceDiscovery: Pick<IndexerServiceDiscovery, 'detect'> | { detect: () => Promise<unknown[]> };
  rssSyncService: RssSyncService;
  importListProviderRegistry: ImportListProviderRegistry;
  importListSyncService: ImportListSyncService;
  subtitleInventoryApiService: SubtitleInventoryApiService;
  subtitleProviderFactory: SubtitleProviderFactory;
  subtitleAutomationService: SubtitleAutomationService;
  variantLifecycle: VariantLifecycle;
  mediaSearchService: MediaSearchService;
  wantedService: WantedService;
  wantedSearchService: WantedSearchService;
  catalogCache: CatalogCache;
  notificationDispatchService: NotificationDispatchService;
  notificationTransportRegistry: NotificationTransportRegistry;
  seedingProtector: SeedingProtector | null;
  torrentManagerForLifecycle: unknown;
}

export interface ServiceContainer {
  readonly slim: boolean;
  readonly prisma: any;
  readonly settings: AppSettingsPayload;
  readonly eventHub: ApiEventHub;
  readonly scheduler: Scheduler;
  readonly settingsService: SettingsService;
  readonly updateService: UpdateService;
  readonly httpClient: HttpClient;
  readonly activityEventEmitter: ActivityEventEmitter;
  readonly organizer: Organizer;
  readonly importManager: ImportManager;
  readonly libraryScanService: LibraryScanService;
  readonly metadataProvider: MetadataProvider | BrowserAcceptanceMetadataProvider;
  readonly metadataRefreshService: MetadataRefreshService;
  readonly playbackService: PlaybackService;
  readonly playbackRepository: PlaybackRepository;
  readonly discoveryService: DiscoveryService;
  readonly backupService: BackupService;
  readonly systemHealthService: SystemHealthService;
  readonly mediaService: MediaService;
  readonly collectionService: CollectionService;
  readonly apiDependencies: ApiDependencies;
  /** The -arr services, or null when slim mode keeps them dark. */
  readonly arr: ArrServices | null;
  registerScheduledJobs(): void;
  initialize(): Promise<void>;
  /** Start missed-run recovery; call after the HTTP listener is up. */
  startSchedulerRecovery(): Promise<void>;
  stopBackgroundServices(): Promise<void>;
  close(): Promise<void>;
}

async function migrateOldQualityProfiles(prisma: DatabaseClient): Promise<void> {
  // Migrate legacy "UltraHD" profile (created before standardized presets) to "Ultra-HD"
  const oldProfile = await (prisma as any).qualityProfile.findUnique({ where: { name: 'UltraHD' } });
  if (!oldProfile) return;

  const newProfile = await (prisma as any).qualityProfile.findUnique({ where: { name: 'Ultra-HD' } });
  if (!newProfile) return;

  // Reassign any media using the old profile to the new one
  await Promise.all([
    (prisma as any).movie.updateMany({ where: { qualityProfileId: oldProfile.id }, data: { qualityProfileId: newProfile.id } }),
    (prisma as any).series.updateMany({ where: { qualityProfileId: oldProfile.id }, data: { qualityProfileId: newProfile.id } }),
    (prisma as any).media.updateMany({ where: { qualityProfileId: oldProfile.id }, data: { qualityProfileId: newProfile.id } }),
  ]);

  await (prisma as any).qualityProfile.delete({ where: { id: oldProfile.id } });
}

/**
 * Seeds the quality/category baseline data the full stack depends on. Slim
 * mode MUST NOT run these seeds: quality profiles and categories are -arr
 * domain data.
 */
export async function seedBaselineData(prisma: DatabaseClient): Promise<void> {
  await seedCategories(prisma);
  await seedQualityDefinitions(prisma);
  await seedQualityProfiles(prisma);
  await migrateOldQualityProfiles(prisma);
  await seedSmartDefaults(prisma);
}

/**
 * Bridges the gap between ImportManager (constructed synchronously, kept in
 * both modes) and the torrent engine (created asynchronously in
 * initialize(), full mode only). `on` subscriptions queue until the real
 * engine attaches; every other access forwards to the attached engine. In
 * slim mode no engine ever attaches and the bridge stays inert: kept routes
 * guard on `deps.torrentManager?.method`, which is undefined.
 */
function createTorrentManagerBridge(): { facade: any; attach: (target: any) => void } {
  let target: any = null;
  const pending: Array<{ event: string; listener: (payload: unknown) => void }> = [];
  const attach = (next: any): void => {
    target = next;
    for (const { event, listener } of pending) {
      next.on(event, listener);
    }
    pending.length = 0;
  };
  const facade: any = new Proxy({}, {
    get(_source, prop) {
      if (prop === 'attach') {
        return attach;
      }
      if (prop === 'then') {
        // The facade is not a thenable; guard against await confusion.
        return undefined;
      }
      if (target) {
        const value = target[prop];
        return typeof value === 'function' ? value.bind(target) : value;
      }
      if (prop === 'on') {
        return (event: string, listener: (payload: unknown) => void) => {
          pending.push({ event, listener });
        };
      }
      return undefined;
    },
  });
  return { facade, attach };
}

export async function createServiceContainer(
  options: ServiceContainerOptions,
): Promise<ServiceContainer> {
  const slim = options.slim;
  const prisma: any = options.prisma;
  const settings = options.settings;
  const env = options.env ?? process.env;

  // Repositories are inert prisma wrappers; they exist in both modes.
  const activityEventRepository = new ActivityEventRepository(prisma);
  const taskExecutionsRepository = new TaskExecutionsRepository(prisma);
  const appSettingsRepository = new AppSettingsRepository(prisma);
  const collectionRepository = new CollectionRepository(prisma);
  const customFormatRepository = new CustomFormatRepository(prisma);
  const downloadClientRepository = new DownloadClientRepository(prisma);
  const importListRepository = new ImportListRepository(prisma);
  const indexerRepository = new IndexerRepository(prisma);
  const indexerHealthRepository = new IndexerHealthRepository(prisma);
  const mediaRepository = new MediaRepository(prisma);
  const notificationRepository = new NotificationRepository(prisma);
  const qualityProfileRepository = new QualityProfileRepository(prisma);
  const subtitleVariantRepository = new SubtitleVariantRepository(prisma);
  const playbackRepository = new PlaybackRepository(prisma);
  const torrentRepository = new TorrentRepository(prisma);

  // Create the event hub early so NotificationDispatchService can publish to it
  const eventHub = new ApiEventHub();

  if (!slim) {
    // Surface AI release-parser degradation instead of letting it hide. Every one of
    // these events used to be swallowed: the parser returned regex output or empty
    // slots, so a retired, rate-limited, or too-slow model was indistinguishable from a
    // healthy one. That is how the shipped default went 4-6x over its own abort deadline
    // without anyone noticing.
    onReleaseParserDegraded((event) => {
      eventHub.publish('parser:degraded', event);
    });
  }

  const activityEventEmitter = new ActivityEventEmitter(activityEventRepository);
  const scheduler = new Scheduler();
  if (options.schedulerStateRepository === undefined) {
    scheduler.setSchedulerStateRepository(appSettingsRepository);
  } else if (options.schedulerStateRepository !== null) {
    scheduler.setSchedulerStateRepository(options.schedulerStateRepository);
  }

  const httpClient = new HttpClient();
  const settingsService = new SettingsService(appSettingsRepository);
  const updateService = new UpdateService({
    currentVersion: env.npm_package_version ?? '1.0.0',
    githubRepo: env.UPDATE_GITHUB_REPO,
    stagingDir: env.UPDATE_STAGING_DIR,
  });
  const metadataProvider = env.BROWSER_ACCEPTANCE_METADATA_FIXTURE === 'true'
    ? new BrowserAcceptanceMetadataProvider(httpClient, settingsService)
    : new MetadataProvider(httpClient, settingsService);
  const collectionService = new CollectionService(prisma, httpClient, settingsService);
  const similarTitlesService = new SimilarTitlesService(prisma, httpClient, settingsService);
  const subtitleRequestQueue = new SubtitleRequestQueue(
    path.join(env.CONFIG_DIR ?? path.dirname(options.databaseUrl.replace(/^file:/, '')), 'subtitle-requests.jsonl'),
  );
  /**
   * Client playback signals (owner request 2026-11-21): the TV tells the server it is
   * playing, and the heavy media jobs stand down while that is true.
   */
  const playbackSessionRegistry = new PlaybackSessionRegistry();
  /**
   * One heavy maintenance job at a time (measured 2026-11-26: five library-wide sweeps overlapped
   * at 06:23–06:33, the loop stalled up to 31 s and the TV could not open a stream). Each sweep is
   * periodic, so a skipped cycle is free; overlapping cycles starve playback.
   */
  const heavyJobGate = new HeavyJobGate();

  const playbackService = new PlaybackService(
    prisma,
    playbackRepository,
    settingsService,
  );
  const organizer = new Organizer();
  const libraryScanService = new LibraryScanService(prisma);

  // Registration half of the import pipeline: an unattended import moves files
  // into /data, and without this pass nothing links them to their episode rows,
  // so the client shows downloaded content as "Missing" (measured 2026-11-17).
  const episodeFileLinker = new EpisodeFileLinker(prisma);
  const discoveryService = new DiscoveryService();

  // Derive db path from database URL (strip "file:" prefix)
  const dbFilePath = options.databaseUrl.replace(/^file:/, '');
  const backupDir = env.BACKUP_DIR ?? path.resolve(path.dirname(dbFilePath), 'backups');
  const backupService = new BackupService(dbFilePath, backupDir);
  const systemHealthService = new SystemHealthService(prisma);
  const mediaService = new MediaService(prisma, metadataProvider, activityEventEmitter);

  // Artwork/overview backfill is a kept service: it repairs metadata that a
  // filesystem scan cannot know, and it runs in slim mode too.
  const metadataRefreshService = new MetadataRefreshService(prisma, metadataProvider as MetadataProvider);

  // ImportManager is a kept service (deterministic library backstop). It only
  // subscribes to torrent events, so slim mode passes null: there is no
  // torrent engine and nothing to listen to.
  const torrentManagerBridge = createTorrentManagerBridge();

  let arr: ArrServices | null = null;
  let variantImportHooks: { onMovieImported?: (movieId: number) => Promise<void> | void; onEpisodeImported?: (episodeId: number) => Promise<void> | void } = {};
  let importNotificationDispatch: NotificationDispatchService | undefined;

  if (!slim) {
    const notificationTransportRegistry = new NotificationTransportRegistry();
    const notificationDispatchService = new NotificationDispatchService(
      eventHub,
      notificationRepository,
      notificationTransportRegistry,
    );

    // Import list providers
    const importListProviderRegistry = new ImportListProviderRegistry();
    importListProviderRegistry.registerProvider(new TMDBPopularProvider(httpClient, settingsService));
    importListProviderRegistry.registerProvider(new TMDBListProvider(httpClient, settingsService));

    const importListSyncService = new ImportListSyncService(
      prisma,
      importListRepository,
      mediaRepository,
      importListProviderRegistry,
    );

    const variantBackfillService = new VariantBackfillService(
      prisma,
      subtitleVariantRepository,
    );
    const variantInventoryIndexer = new VariantInventoryIndexer(
      subtitleVariantRepository,
      new ProbeMetadataParser(),
      new FfprobeMetadataProbe(),
    );
    const catalogCache = new CatalogCache();

    const definitionLoader = new DefinitionLoader();
    const definitionsPath = env.DEFINITIONS_PATH ?? path.resolve(process.cwd(), 'server/definitions');
    let definitions: Awaited<ReturnType<DefinitionLoader['loadFromDirectory']>> = [];
    try {
      definitions = await definitionLoader.loadFromDirectory(definitionsPath);
      console.log(`Loaded ${definitions.length} indexer definitions from ${definitionsPath}`);
    } catch (error) {
      console.warn(`Failed to load indexer definitions from ${definitionsPath}:`, error);
    }
    const indexerFactory = new IndexerFactory(definitions, httpClient);
    const rssSyncService = new RssSyncService(
      prisma,
      httpClient,
      indexerHealthRepository,
      indexerFactory,
    );

    const indexerTester = new IndexerTester(
      httpClient,
      indexerHealthRepository,
      activityEventEmitter,
    );

    const browserAcceptanceAcquisitionFixture = env.BROWSER_ACCEPTANCE_ACQUISITION_FIXTURE === 'true';
    const fixtureIndexer = browserAcceptanceAcquisitionFixture ? new BrowserAcceptanceIndexer(httpClient) : null;

    const mediaSearchService = new MediaSearchService(
      (fixtureIndexer ? { findAllEnabled: async () => [{ id: fixtureIndexer.id, name: fixtureIndexer.name, implementation: fixtureIndexer.implementation, protocol: fixtureIndexer.protocol, enabled: true, priority: fixtureIndexer.priority, supportsRss: false, supportsSearch: true, settings: {} }] } : indexerRepository) as any,
      (fixtureIndexer ? { fromDatabaseRecord: () => fixtureIndexer } : indexerFactory) as any,
      torrentManagerBridge.facade,
      activityEventEmitter,
      customFormatRepository,
      notificationDispatchService,
      eventHub,
    );

    const openSubtitlesProvider = new OpenSubtitlesProvider(httpClient, settingsService);
    const assrtProvider = new AssrtProvider(httpClient, settingsService);
    const subdlProvider = new SubdlProvider(httpClient, settingsService);
    const browserAcceptanceSubtitleFixture = env.BROWSER_ACCEPTANCE_SUBTITLE_FIXTURE === 'true';

    const manualSubtitleProvider = env.MANUAL_SUBTITLE_PROVIDER?.toLowerCase() ?? 'opensubtitles';

    const subtitleProviderFactory = new SubtitleProviderFactory(
      {
        opensubtitles: openSubtitlesProvider,
        assrt: assrtProvider,
        subdl: subdlProvider,
        ...(browserAcceptanceSubtitleFixture
          ? { 'browser-acceptance': new BrowserAcceptanceSubtitleProvider() }
          : {}),
      },
      () => ({ manualProvider: manualSubtitleProvider }),
      {
        embedded: 'Embedded subtitle extraction is not available',
      },
    );

    const subtitleInventoryApiService = new SubtitleInventoryApiService(
      subtitleVariantRepository,
      new SubtitleNamingService(),
      subtitleProviderFactory,
      new SubtitleScoringService(),
      activityEventEmitter,
    );

    const subtitleMissingService = new VariantMissingSubtitleService(subtitleVariantRepository);
    const subtitleWantedService = new VariantWantedService(subtitleVariantRepository);
    const subtitleFetchService = new VariantSubtitleFetchService(
      subtitleVariantRepository,
      new SubtitleNamingService(),
      activityEventEmitter,
    );
    const subtitleFetchProvider = new ProviderBackedSubtitleFetchProvider(
      subtitleProviderFactory,
      new SubtitleScoringService(),
    );
    const subtitleAutomationService = new SubtitleAutomationService(
      subtitleVariantRepository,
      settingsService,
      subtitleMissingService,
      subtitleWantedService,
      subtitleFetchService,
      subtitleFetchProvider,
      () => subtitleProviderFactory.resolveAllManualProviders().length,
    );
    const variantLifecycle = createVariantLifecycle(
      variantBackfillService,
      subtitleVariantRepository,
      variantInventoryIndexer,
      subtitleAutomationService,
      catalogCache,
    );

    variantImportHooks = variantLifecycle.importHooks;
    importNotificationDispatch = notificationDispatchService;

    const wantedService = new WantedService(prisma);
    const wantedSearchService = new WantedSearchService(
      mediaSearchService,
      prisma,
      activityEventEmitter,
      async () => (await indexerRepository.findAll()).filter((indexer: any) => indexer.enabled !== false).length,
    );

    const indexerServiceDiscovery = browserAcceptanceAcquisitionFixture
      ? { detect: async () => [] }
      : new IndexerServiceDiscovery({ probeTimeoutMs: 2_000 });

    arr = {
      torrentManager: torrentManagerBridge.facade,
      indexerFactory,
      indexerTester,
      indexerServiceDiscovery,
      rssSyncService,
      importListProviderRegistry,
      importListSyncService,
      subtitleInventoryApiService,
      subtitleProviderFactory,
      subtitleAutomationService,
      variantLifecycle,
      mediaSearchService,
      wantedService,
      wantedSearchService,
      catalogCache,
      notificationDispatchService,
      notificationTransportRegistry,
      seedingProtector: null,
      torrentManagerForLifecycle: null,
    };
  }

  const importManager = new ImportManager(
    slim ? null : torrentManagerBridge.facade,
    organizer,
    prisma,
    activityEventEmitter,
    variantImportHooks,
    importNotificationDispatch,
  );

  const apiDependencies: ApiDependencies = slim
    ? {
        prisma,
        eventHub,
        mediaService,
        settingsService,
        activityEventRepository,
        taskExecutionsRepository,
        notificationRepository,
        qualityProfileRepository,
        downloadClientRepository,
        customFormatRepository,
        metadataProvider,
        importListRepository,
        collectionRepository,
        collectionService,
        similarTitlesService,
        subtitleRequestQueue,
        scheduler,
        logReaderService: globalLogBuffer,
        backupService,
        libraryScanService,
        metadataRefreshService,
        systemHealthService,
        updateService,
        importManager,
        playbackService,
        playbackSessionRegistry,
        mediaRepository,
      }
    : {
        prisma,
        eventHub,
        mediaService,
        mediaSearchService: arr!.mediaSearchService,
        searchAggregationService: arr!.mediaSearchService,
        wantedService: arr!.wantedService,
        wantedSearchService: arr!.wantedSearchService,
        torrentManager: torrentManagerBridge.facade as any,
        importManager,
        indexerRepository,
        mediaRepository,
        indexerTester: arr!.indexerTester,
        indexerFactory: arr!.indexerFactory,
        indexerServiceDiscovery: arr!.indexerServiceDiscovery as any,
        subtitleInventoryApiService: arr!.subtitleInventoryApiService,
        subtitleProviderFactory: arr!.subtitleProviderFactory,
        subtitleAutomationService: arr!.subtitleAutomationService,
        ...arr!.variantLifecycle.apiDependencies,
        playbackService,
        playbackSessionRegistry,
        settingsService,
        activityEventRepository,
        taskExecutionsRepository,
        indexerHealthRepository,
        notificationRepository,
        notificationTransportRegistry: arr!.notificationTransportRegistry,
        qualityProfileRepository,
        downloadClientRepository,
        customFormatRepository,
        metadataProvider,
        importListRepository,
        importListProviderRegistry: arr!.importListProviderRegistry,
        importListSyncService: arr!.importListSyncService,
        collectionRepository,
        collectionService,
        similarTitlesService,
        subtitleRequestQueue,
        scheduler,
        logReaderService: globalLogBuffer,
        backupService,
        libraryScanService,
        metadataRefreshService,
        systemHealthService,
        updateService,
        catalogCache: arr!.catalogCache,
      };

  const registerScheduledJobs = (): void => {
    if (arr) {
      const rssInterval = settings.schedulerIntervals.rssSyncMinutes;
      const rssCron = `*/${rssInterval} * * * *`;

      try {
        scheduler.schedule('rss-sync', rssCron, async () => {
          console.log('Starting scheduled RSS sync...');
          await arr!.rssSyncService.sync();
          console.log('RSS sync completed');
        });
        console.log(`Scheduler started. RSS Sync scheduled for every ${rssInterval} minutes (${rssCron}).`);
      } catch (error) {
        console.error('Failed to schedule RSS sync:', error);
      }

      // Schedule import list sync every 6 hours
      try {
        scheduler.schedule('import-list-sync', '0 */6 * * *', async () => {
          console.log('Starting scheduled import list sync...');
          const results = await arr!.importListSyncService.syncAllEnabled();
          let totalAdded = 0;
          for (const [, result] of results) {
            totalAdded += result.added;
          }
          console.log(`Import list sync completed. Added ${totalAdded} items across ${results.size} lists.`);
        });
        console.log('Import list sync scheduled for every 6 hours.');
      } catch (error) {
        console.error('Failed to schedule import list sync:', error);
      }

      const wantedSearchInterval = settings.schedulerIntervals.wantedSearchMinutes;
      const wantedSearchCron = `*/${wantedSearchInterval} * * * *`;
      scheduler.scheduleWantedSearch(arr.wantedSearchService, 'wanted-search', wantedSearchCron);
      console.log(`Wanted search scheduled every ${wantedSearchInterval} minutes (${wantedSearchCron}).`);
      const subtitleScanInterval = Math.max(5, settings.schedulerIntervals.availabilityCheckMinutes);
      const subtitleScanCron = `*/${subtitleScanInterval} * * * *`;
      scheduler.scheduleSubtitleWantedSearch(
        { runAutomationCycle: () => arr!.subtitleAutomationService.runTargetedAutomationCycle({ recentDays: 7 }) },
        'subtitle-wanted-search',
        subtitleScanCron,
      );

      // Alignment is deterministic and idempotent; bounded per 15-minute cycle. The host has CPU
      // headroom (load ~1.4 on 4 threads while YouTube downloads), and the ledger/hash fixes removed the
      // wasted re-alignments, so this cadence roughly doubles the background pass rate.
      const subtitleSyncService = new SubtitleSyncService({
        statePath: path.join(env.CONFIG_DIR ?? path.dirname(options.databaseUrl.replace(/^file:/, '')), 'subtitle-sync-state.json'),
        candidates: async () => {
          const [variants, movies, episodes, recentPlayback] = await Promise.all([
            // The authoritative file list is the variant table: legacy Movie.path/Episode.path is a
            // folder or a single file and misses multi-variant items (measured 2026-11-11: 1,678 of
            // 4,331 episodes have a null path, 942 variant paths differ from Movie.path — the timing
            // pass never saw sidecars placed on non-legacy variants, including freshly acquired ones).
            (prisma as any).mediaFileVariant.findMany({
              select: { mediaType: true, movieId: true, episodeId: true, path: true },
            }) as Promise<Array<{ mediaType: string; movieId: number | null; episodeId: number | null; path: string }>>,
            prisma.movie.findMany({ where: { path: { not: null } }, select: { id: true, path: true } }),
            prisma.episode.findMany({ where: { path: { not: null } }, select: { id: true, path: true } }),
            prisma.playbackProgress?.findMany
              ? prisma.playbackProgress.findMany({
                  select: { mediaType: true, mediaId: true },
                  orderBy: { updatedAt: 'desc' },
                  take: 300,
                })
              : [],
          ]);
          const pathByKey = new Map<string, string>();
          const videoPaths: string[] = [];
          for (const variant of variants) {
            pathByKey.set(`${variant.mediaType}:${variant.movieId ?? variant.episodeId}`, variant.path);
            videoPaths.push(variant.path);
          }
          for (const row of movies) if (row.path && MEDIA_FILE_EXTENSIONS.test(row.path)) {
            pathByKey.set(`MOVIE:${row.id}`, row.path);
            videoPaths.push(row.path);
          }
          for (const row of episodes) if (row.path && MEDIA_FILE_EXTENSIONS.test(row.path)) {
            pathByKey.set(`EPISODE:${row.id}`, row.path);
            videoPaths.push(row.path);
          }
          const found = findSidecarCandidates(videoPaths);
          const recentVideoPaths = (recentPlayback as Array<{ mediaType: string; mediaId: number }>)
            .map((row) => pathByKey.get(`${row.mediaType}:${row.mediaId}`))
            .filter((videoPath): videoPath is string => typeof videoPath === 'string');
          // Workstream 1 rule: the background passes walk viewing priority, not insertion order.
          return orderCandidatesByRecentPlayback(found, recentVideoPaths);
        },
        aligner: new FfsubsyncAligner(),
      });
      // FR-17: every exposed Chinese sidecar must be bilingual EN+ZH.
      const translators = [];
      if (env.XIAOMI_API_KEY) translators.push(new XiaomiTranslator({ apiKey: env.XIAOMI_API_KEY }));
      const minimaxKey = env.MINIMAX_API_KEY ?? env.MINIMAX_CN_API_KEY;
      if (minimaxKey) translators.push(new MiniMaxTranslator({ apiKey: minimaxKey }));
      const rawTranslator = translators.length > 0 ? new FallbackTranslator(translators) : null;
      // Hard deadline around the translator chain.
      //
      // The provider requests carry no timeout of their own, and a hung socket
      // left `bilingual-subs` RUNNING for 17+ minutes (observed 2026-11-08,
      // an ESTABLISHED connection to the provider with no progress), blocking
      // that scheduled slot until the next restart. Failing the translation
      // lets the cycle record the file and move on.
      const TRANSLATE_TIMEOUT_MS = 120_000;
      const translator = rawTranslator
        ? {
            translate: (cues: string[]) => Promise.race([
              rawTranslator.translate(cues),
              new Promise<never>((_resolve, reject) => {
                const timer = setTimeout(
                  () => reject(new Error(`translation timed out after ${TRANSLATE_TIMEOUT_MS} ms`)),
                  TRANSLATE_TIMEOUT_MS,
                );
                timer.unref?.();
              }),
            ]),
          }
        : null;
      const bilingualService = new BilingualSubtitleService({
        statePath: path.join(env.CONFIG_DIR ?? path.dirname(options.databaseUrl.replace(/^file:/, '')), 'bilingual-state.json'),
        translator,
        candidates: async () => {
          // Scan only the configured media roots. Walking all of /data pinned
          // the event loop for minutes on 2026-11-07: the tree there is ~17k
          // directories / 90k files (Downloads, Backups, archive folders) and
          // every request was starved while it ran.
          const configured = [
            settings.mediaManagement.movieRootFolder,
            settings.mediaManagement.tvRootFolder,
          ].filter((value): value is string => typeof value === 'string' && value.length > 0);
          const roots = configured.length > 0
            ? [...new Set(configured)]
            : [env.MEDIA_DIR ?? '/data'];

          const found: string[] = [];
          const MAX_ENTRIES = 50_000;
          const MAX_FILES = 4_000;
          const SKIP_DIRECTORIES = new Set([
            'downloads', 'backup', 'backups', '#recycle', '@eadir', '.git',
            'node_modules', '.trash', '$recycle.bin', 'system volume information',
          ]);
          let scanned = 0;
          let budgetHit = false;

          const walk = async (dir: string): Promise<void> => {
            if (budgetHit || found.length >= MAX_FILES) {
              budgetHit = true;
              return;
            }
            let entries;
            try {
              entries = await readdir(dir, { withFileTypes: true });
            } catch {
              return;
            }
            for (const entry of entries) {
              if (found.length >= MAX_FILES) { budgetHit = true; return; }
              scanned += 1;
              if (scanned >= MAX_ENTRIES) { budgetHit = true; return; }
              const full = path.join(dir, entry.name);
              if (entry.isDirectory()) {
                if (SKIP_DIRECTORIES.has(entry.name.toLowerCase())) continue;
                await walk(full);
              } else if (/\.(zho|zh)\.srt$/i.test(entry.name)
                && !/\.(orig|bak|tmp|sync|verify)$/i.test(entry.name)
                && !/\.(sync|verify|bilingual)\./i.test(entry.name)) {
                found.push(full);
              }
            }
          };
          for (const root of roots) {
            await walk(root);
            if (budgetHit) break;
          }
          if (budgetHit) {
            console.warn(
              `Bilingual scan stopped at its budget (${scanned} entries, ${found.length} sidecars); `
              + 'the remainder is picked up next cycle',
            );
          }
          // Highest viewing priority first, not filesystem order (track
          // feature_subtitle_coverage_priority_20261108). Any failure here degrades to the unordered
          // list — the cycle must never stop because the ordering query failed.
          try {
            const [tracks, variants, progressRows] = await Promise.all([
              prisma.variantSubtitleTrack.findMany(),
              prisma.mediaFileVariant.findMany(),
              prisma.playbackProgress.findMany(),
            ]);
            const mediaByPath = new Map<string, { kind: 'movie' | 'episode'; id: number; addedAt: Date | null }>();
            const mediaByVariant = new Map<number, { kind: 'movie' | 'episode'; id: number }>();
            for (const variant of variants as Array<{ id: number; movieId: number | null; episodeId: number | null }>) {
              if (variant.movieId != null) mediaByVariant.set(variant.id, { kind: 'movie', id: variant.movieId });
              else if (variant.episodeId != null) mediaByVariant.set(variant.id, { kind: 'episode', id: variant.episodeId });
            }
            for (const track of tracks as Array<{ variantId: number; filePath: string | null }>) {
              if (!track.filePath) continue;
              const media = mediaByVariant.get(track.variantId);
              if (media) mediaByPath.set(track.filePath, { ...media, addedAt: null });
            }
            const movies = new Map<number, { mediaId: number; progress: number; isWatched: boolean; lastWatched: Date | null }>();
            const episodes = new Map<number, { mediaId: number; progress: number; isWatched: boolean; lastWatched: Date | null }>();
            for (const row of progressRows as Array<{ mediaType: string; mediaId: number; progress: number; isWatched: unknown; lastWatched: unknown }>) {
              const snapshot = {
                mediaId: row.mediaId,
                progress: Number(row.progress ?? 0),
                isWatched: row.isWatched === true || row.isWatched === 1,
                lastWatched: row.lastWatched == null
                  ? null
                  : row.lastWatched instanceof Date
                    ? row.lastWatched
                    : new Date(Number(row.lastWatched) * 1000),
              };
              const target = row.mediaType === 'MOVIE' ? movies : episodes;
              const current = target.get(row.mediaId);
              if (!current || (snapshot.lastWatched?.getTime() ?? 0) > (current.lastWatched?.getTime() ?? 0)) {
                target.set(row.mediaId, snapshot);
              }
            }
            const orderedPaths = orderSubtitlePathsByPriority(found, (candidate) => mediaByPath.get(candidate) ?? null, {
              movies,
              episodes,
            });
            console.info(
              `[bilingual-subs] ${orderedPaths.length} sidecar(s) ordered by viewing priority `
              + `(${mediaByPath.size} mapped to media)`,
            );
            return orderedPaths;
          } catch (error) {
            console.warn('[bilingual-subs] priority ordering unavailable, using scan order:', error);
            return found;
          }
        },
      });
      // Guard the cycle: two overlapping runs were observed on 2026-11-07 and
      // each re-walked the library, doubling CPU and stalling requests.
      let bilingualCycleRunning = false;
      // 2026-12-20 triage: bilingual-subs (bilingual merge/translation) was a plain schedule, so it
      // ran beside subtitle-sidecar-register at 08:15 and the pair produced 3.3-7.6 s event-loop
      // stalls for minutes. Route it through the shared heavy gate like the other heavy passes.
      scheduleHeavy(scheduler, heavyJobGate, 'bilingual-subs', '15 */2 * * *', async () => {
        // Owner 2026-12-19: heavy passes must stand down while the owner is watching — this job
        // was missing the playback deferral the other heavy jobs already have.
        if (await deferHeavyJobDuringPlayback(prisma, 'bilingual-subs', playbackSessionRegistry)) return;
        if (bilingualCycleRunning) {
          console.warn('Bilingual cycle skipped: the previous cycle is still running');
          return;
        }
        bilingualCycleRunning = true;
        try {
          const result = await bilingualService.runCycle({ limit: 3 });
          console.log(
            `Bilingual cycle: scanned ${result.scanned}, bilingual ${result.bilingual}, merged ${result.merged}, `
            + `translated ${result.translated}, flagged ${result.flagged}, failed ${result.failed}`,
          );
        } finally {
          bilingualCycleRunning = false;
        }
      });

      let subtitleSyncCycleRunning = false;
      // Heavy passes were all starting on the same minute (*/10 and */15 overlap at
      // :00, :30), and the TV logged "server unreachable" during a 170-second
      // [event-loop] stall at 02:33 on 2026-11-20. The background passes now start
      // on different minutes so a 4-core box never begins four ffmpeg/ffprobe
      // heavy jobs at once.
      scheduleHeavy(scheduler, heavyJobGate, 'subtitle-sync', '12,27,42,57 * * * *', async () => {
        // Owner 2026-12-19: the ffsubsync pass ran right through the owner's playback (8 candidates,
        // 11-14 min of every 15; event-loop stalls 2.4-3.5 s at load 6.8) and the TV could not open
        // its stream ("player error: Failed to open .../api/stream/..."). It now stands down while a
        // playback session is active and stops launching alignments when playback starts mid-pass.
        if (await deferHeavyJobDuringPlayback(prisma, 'subtitle-sync', playbackSessionRegistry)) return;
        // A cycle of 10 long-movie sidecars can approach the 15-minute slot; overlapping cycles would
        // race on the JSON ledger, so a still-running cycle makes the next tick a no-op.
        if (subtitleSyncCycleRunning) {
          console.warn('Subtitle sync cycle still running; skipping this tick');
          return;
        }
        subtitleSyncCycleRunning = true;
        try {
          // 10 candidates ~ 2.5-12 min of ffsubsync (two passes each) fits the 15-minute slot and
          // doubles the consumed backlog versus 5. Candidates are priority-ordered, so the extra work is
          // the owner's recently watched items first.
          // Ten candidates took 11-14 minutes in a 15-minute slot (measured 2026-11-20
          // after embedded extraction doubled the sidecar set), so the cycle now runs
          // eight and gets its own offset instead of colliding with subtitle-extract.
          const result = await subtitleSyncService.runCycle({
            limit: 8,
            shouldPause: () => playbackSessionRegistry.isPlaying(),
          });
          console.log(
            `Subtitle sync cycle: scanned ${result.scanned}, aligned ${result.aligned}, skipped ${result.skipped}, failed ${result.failed}`,
          );
        } finally {
          subtitleSyncCycleRunning = false;
        }
      });

      // Collections were empty for the existing library (the API only linked them when a movie was
      // added through the UI). Backfill daily in bounded batches; standalone films are remembered so
      // TMDB is not re-queried for them.
      scheduler.schedule('collection-backfill', '0 5 * * *', async () => {
        try {
          const result = await backfillMovieCollections(
            { movieStore: (prisma as any).movie, collectionService },
            {
              statePath: path.join(env.CONFIG_DIR ?? path.dirname(options.databaseUrl.replace(/^file:/, '')), 'collection-backfill-state.json'),
              limit: 100,
              onWarning: (message: string) => console.warn(message),
            },
          );
          if (result.linked > 0) {
            console.log(`Collection backfill: linked ${result.linked}, standalone ${result.noCollection}, remaining ${result.remaining}`);
          }
        } catch (error) {
          console.error('Collection backfill failed:', error);
        }
      });

      // Owner decision 2026-11-09: traditional Chinese becomes simplified, not re-downloaded. New
      // extracted/downloaded sidecars therefore get a periodic pass; converted files keep dated backups.
      scheduler.schedule('subtitle-normalize', '0 */6 * * *', async () => {
        try {
          const rows = await prisma.drizzle
            .select({ filePath: dbSchema.variantSubtitleTracks.filePath })
            .from(dbSchema.variantSubtitleTracks)
            .where(and(
              sql`${dbSchema.variantSubtitleTracks.filePath} IS NOT NULL`,
              sql`${dbSchema.variantSubtitleTracks.filePath} != ''`,
              inArray(dbSchema.variantSubtitleTracks.languageCode, ['chi', 'zho', 'zh', 'cmn']),
            ));
          const filePaths = (rows as Array<{ filePath: string | null }>)
            .map((row) => row.filePath)
            .filter((value): value is string => typeof value === 'string' && value.length > 0);
          const result = await normalizeSubtitleFiles(filePaths, { live: true, limit: 500 });
          if (result.converted > 0) {
            console.log(
              `Subtitle script normalisation: converted ${result.converted} traditional file(s) of ${result.scanned} scanned`,
            );
          }
        } catch (error) {
          console.error('Subtitle script normalisation cycle failed:', error);
        }
      });

      // Expose text-based embedded Chinese subtitles as .zho.srt sidecars: the playback manifest only
      // serves external tracks, so without this an item can look covered but show no Chinese on the TV.
      let subtitleExtractRunning = false;
      // An operator (or a provider cycle) can drop `<video>.zho.srt` next to a
      // file at any time; the nightly scan was the only thing that registered it,
      // so the client showed 无字幕 for hours afterwards (measured 2026-11-19 on
      // The Running Man). This bounded pass registers those sidecars within 10
      // minutes without running the heavy full scan.
      let sidecarRegisterRunning = false;
      // The pass is correctness-critical, not a skippable sweep: during the 02:00–05:00 ASR window
      // `subtitle-sync` holds the single-flight gate 11–14 min of every 15 and `folder-import` takes
      // the :23/:53 slots, so every 10-minute tick was deferred (measured 2026-12-13: last real
      // sweep 01:53, ticks 02:03–03:03 all 1–14 ms) and a placed sidecar stayed invisible until the
      // 18:00 scan. retryOnIdle re-runs it the moment the gate frees; it still never overlaps a
      // heavy job, which is what the gate exists to prevent.
      scheduleHeavy(scheduler, heavyJobGate, 'subtitle-sidecar-register', '3,13,23,33,43,53 * * * *', async () => {
        // 2026-12-20 triage: this sweep (up to 5000 variants) had no playback deferral at all and
        // ran through 08:16-08:22 while the TV logged 30 s queue timeouts. Stand down like the rest.
        if (await deferHeavyJobDuringPlayback(prisma, 'subtitle-sidecar-register', playbackSessionRegistry)) return;
        if (sidecarRegisterRunning) return;
        sidecarRegisterRunning = true;
        try {
          // 40 per pass cycled the whole library in ~15 hours, so a sidecar
          // placed next to an older variant (e.g. a newly chosen movie) waited
          // hours to appear. Reading each variant's directory is cached, so a
          // full sweep costs a few seconds: check everything each pass instead.
          const sidecarStarted = Date.now();
          const result = await libraryScanService.registerPendingSidecars(5000);
          const sidecarMs = Date.now() - sidecarStarted;
          if (sidecarMs > 2000) {
            console.log(`Sidecar subtitles: sweep took ${sidecarMs} ms for ${result.checked} variant(s).`);
          }
          if (result.registered > 0 || result.pruned > 0) {
            console.log(
              `Sidecar subtitles: ${result.registered} track(s) registered, `
              + `${result.pruned} dangling track(s) pruned (${result.checked} variant(s) checked).`,
            );
          }
        } catch (error) {
          console.warn('Sidecar subtitle registration failed:', error);
        } finally {
          sidecarRegisterRunning = false;
        }
      }, { retryOnIdle: true });
      console.log('Sidecar subtitle registration scheduled every 10 minutes (retries when the gate frees).');

      // Episodes linked by the file linker never got EMBEDDED track rows (movies
      // imported through BulkImportService did), so a file with an English
      // subtitle stream showed 中文 only and the player could not offer English.
      // Newest variants first, so freshly filed content is fixed in the first pass.
      let embeddedSweepRunning = false;
      const metadataProbe = new FfprobeMetadataProbe();
      const embeddedSweepStatePath = path.join(process.env.CONFIG_DIR ?? '/config', 'embedded-track-sweep.json');
      type EmbeddedSweepState = Record<string, { size: number; mtimeMs: number; tracks: number }>;
      const readEmbeddedSweepState = async (): Promise<EmbeddedSweepState> => {
        try {
          return JSON.parse(await readFile(embeddedSweepStatePath, 'utf-8')) as EmbeddedSweepState;
        } catch {
          return {};
        }
      };
      const writeEmbeddedSweepState = async (state: EmbeddedSweepState): Promise<void> => {
        await mkdir(path.dirname(embeddedSweepStatePath), { recursive: true }).catch(() => undefined);
        await writeFile(embeddedSweepStatePath, JSON.stringify(state)).catch(() => undefined);
      };
      const playbackActivityGate = new PlaybackActivityGate(prisma);
      /**
       * Owner report 2026-11-21: playback framerate collapsed after ~10 minutes, and it was
       * a NEW behaviour that day. The cause was contention, not the player: the podcast
       * pipeline started downloading and transcoding continuously (yt-dlp + ffmpeg, load
       * average 6.5) against the same USB drive the TV streams from, so the stream starved
       * and the decoder dropped frames. Every heavy media job now yields to an actual
       * playback session (position moving, see PlaybackActivityGate) and runs on its next
       * scheduled pass instead.
       */


      scheduleHeavy(scheduler, heavyJobGate, 'embedded-track-sweep', '6,16,26,36,46,56 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'embedded-track-sweep', playbackSessionRegistry)) return;
        if (embeddedSweepRunning) return;
        embeddedSweepRunning = true;
        try {
          const embeddedStarted = Date.now();
          const sweepState = await readEmbeddedSweepState();
          const result = await sweepEmbeddedTracks({
            listVariantsWithoutEmbeddedTracks: async (limit) => {
              // Files that were probed and found trackless stay in the "no
              // EMBEDDED rows" set for ever, and they are the newest ids — a flat
              // LIMIT would return the same 150 for ever. Walk down in id chunks
              // and skip anything the probe-state file already covers, so the
              // sweep keeps advancing through the library.
              const probedIds = new Set(Object.keys(sweepState));
              const collected: Array<{ id: number; path: string }> = [];
              let cursor: number | null = null;
              while (collected.length < limit) {
                const query = sql`
                  SELECT v.id AS id, v.path AS path
                  FROM MediaFileVariant v
                  WHERE v.path IS NOT NULL
                    AND NOT EXISTS (
                      SELECT 1 FROM VariantSubtitleTrack t
                      WHERE t.variantId = v.id AND t.source = 'EMBEDDED'
                    )
                    ${cursor === null ? sql`` : sql`AND v.id < ${cursor}`}
                  ORDER BY v.id DESC
                  LIMIT 500
                `;
                const rows = typeof (prisma.drizzle as any).all === 'function'
                  ? await (prisma.drizzle as any).all(query)
                  : await (prisma.drizzle as any).execute(query);
                const list = (Array.isArray(rows) ? rows : ((rows as any).rows ?? [])) as Array<{ id: number; path: string }>;
                if (list.length === 0) break;
                cursor = Number(list[list.length - 1]!.id);
                for (const row of list) {
                  if (!probedIds.has(String(row.id))) collected.push(row);
                }
                if (list.length < 500) break;
              }
              return collected.slice(0, limit);
            },
            probe: (filePath) => metadataProbe.probe(filePath),
            createTrack: async (track) => {
              await prisma.drizzle.insert(dbSchema.variantSubtitleTracks).values(track as any);
            },
          // 40 per pass left 2,798 unpicked files after the first three sweeps
          // (~12 h to converge). ffprobe is a child process and the pass has a
          // 10-minute slot, so 150 files (~20 s) makes the back catalogue
          // converge in ~4 h without competing with playback.
            alreadyProbed: async (variantId, filePath) => {
              const entry = sweepState[String(variantId)];
              if (!entry) return false;
              try {
                const info = await stat(filePath);
                return entry.size === Number(info.size) && entry.mtimeMs === Number(info.mtimeMs);
              } catch {
                return false;
              }
            },
            rememberProbe: async (variantId, filePath, tracks) => {
              try {
                const info = await stat(filePath);
                sweepState[String(variantId)] = {
                  size: Number(info.size),
                  mtimeMs: Number(info.mtimeMs),
                  tracks,
                };
              } catch {
                // A file that vanished will be swept again next time; nothing to store.
              }
            },
          }, { limit: 150 });
          await writeEmbeddedSweepState(sweepState);
          const embeddedMs = Date.now() - embeddedStarted;
          if (embeddedMs > 2000) {
            console.log(`Embedded subtitle tracks: sweep took ${embeddedMs} ms for ${result.checked} candidate(s).`);
          }
          if (result.registered > 0 || result.failed.length > 0) {
            console.log(
              `Embedded subtitle tracks: ${result.registered} registered (${result.checked} candidate(s), `
              + `${result.skipped} already probed, ${result.failed.length} failed).`,
            );
          }
        } catch (error) {
          console.warn('Embedded subtitle track sweep failed:', error);
        } finally {
          embeddedSweepRunning = false;
        }
      });

      scheduleHeavy(scheduler, heavyJobGate, 'subtitle-extract', '*/10 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'subtitle-extract', playbackSessionRegistry)) return;
        // The state file is rewritten after every outcome; overlapping runs would lose each other's
        // entries, so a still-running pass makes the next tick a no-op.
        if (subtitleExtractRunning) {
          console.warn('Embedded subtitle extraction still running; skipping this tick');
          return;
        }
        subtitleExtractRunning = true;
        try {
          const rows = await prisma.drizzle
            .select({
              trackId: dbSchema.variantSubtitleTracks.id,
              videoPath: dbSchema.mediaFileVariants.path,
              streamIndex: dbSchema.variantSubtitleTracks.streamIndex,
              languageCode: dbSchema.variantSubtitleTracks.languageCode,
              codec: dbSchema.variantSubtitleTracks.codec,
            })
            .from(dbSchema.variantSubtitleTracks)
            .innerJoin(
              dbSchema.mediaFileVariants,
              eq(dbSchema.variantSubtitleTracks.variantId, dbSchema.mediaFileVariants.id),
            )
            .where(and(
              or(
                isNull(dbSchema.variantSubtitleTracks.filePath),
                eq(dbSchema.variantSubtitleTracks.filePath, ''),
              ),
              // Filter in SQL: the service still re-checks, but this keeps each pass from stat-ing
              // 4,000 non-Chinese/bitmap rows before finding its ten candidates.
              inArray(dbSchema.variantSubtitleTracks.languageCode, ['chi', 'zho', 'zh', 'cmn']),
              inArray(dbSchema.variantSubtitleTracks.codec, ['subrip', 'ass', 'mov_text', 'webvtt', 'text', 'srt']),
            ));
          const { spawn } = await import('node:child_process');
          const ffmpegExec = (args: string[]): Promise<void> => new Promise((resolve, reject) => {
            const child = spawn(process.env.FFMPEG_BIN ?? 'ffmpeg', args, { stdio: ['ignore', 'ignore', 'pipe'] });
            let stderr = '';
            child.stderr?.on('data', (chunk: Buffer) => { stderr += chunk.toString(); });
            child.on('error', reject);
            child.on('close', (code: number | null) => {
              if (code === 0) resolve();
              else reject(new Error(`ffmpeg exited ${code}: ${stderr.slice(-300)}`));
            });
          });
          const fsPromises = await import('node:fs/promises');
          const extractStatePath = path.join(
            env.CONFIG_DIR ?? path.dirname(options.databaseUrl.replace(/^file:/, '')),
            'subtitle-extract-state.json',
          );
          let extractState: Record<string, { attempts?: number; status?: string; lastError?: string | null; at?: string }> = {};
          try {
            extractState = JSON.parse(await fsPromises.readFile(extractStatePath, 'utf-8'));
          } catch {
            extractState = {};
          }
          const attempts = new Map<number, number>(
            Object.entries(extractState).map(([trackId, entry]) => [Number(trackId), Number(entry.attempts ?? 0)]),
          );
          const persistExtractState = async (): Promise<void> => {
            const tmp = `${extractStatePath}.tmp`;
            await fsPromises.writeFile(tmp, `${JSON.stringify(extractState, null, 2)}\n`, 'utf-8');
            await fsPromises.rename(tmp, extractStatePath);
          };
          const result = await extractEmbeddedChineseSubtitles(rows, {
            // ~10-20 s per extraction; 10 stays well inside the 10-minute slot and halves the remaining
            // recovery time versus 5 (the skip-checks dominate now, not ffmpeg).
            limit: 10,
            attempts,
            maxAttempts: 3,
            exec: ffmpegExec,
            videoExists: async (videoPath: string) => {
              try {
                const stat = await fsPromises.stat(videoPath);
                return stat.isFile();
              } catch {
                return false;
              }
            },
            fileSize: async (filePath: string) => (await fsPromises.stat(filePath)).size,
            updateTrack: async (trackId: number, filePath: string, fileSize: number) => {
              await prisma.drizzle
                .update(dbSchema.variantSubtitleTracks)
                .set({ filePath, fileSize })
                .where(eq(dbSchema.variantSubtitleTracks.id, trackId));
            },
            onOutcome: async (trackId, outcome, error) => {
              const entry = extractState[String(trackId)] ?? { attempts: 0 };
              entry.status = outcome;
              entry.lastError = error ?? null;
              entry.at = new Date().toISOString();
              if (outcome === 'failed') {
                entry.attempts = (entry.attempts ?? 0) + 1;
                attempts.set(trackId, entry.attempts);
              }
              extractState[String(trackId)] = entry;
              await persistExtractState();
            },
            warn: (message: string) => console.warn(message),
          });
          if (result.attempted > 0) {
            console.log(
              `Embedded subtitle extraction: extracted ${result.extracted}, skipped ${result.skipped}, failed ${result.failed.length}`,
            );
          }
        } catch (error) {
          console.error('Embedded subtitle extraction cycle failed:', error);
        } finally {
          subtitleExtractRunning = false;
        }
      });
    }

    try {
      scheduler.scheduleLibraryScan(
        libraryScanService,
        settingsService,
        'library-scan',
        undefined,
        async () => {
          const summary = await metadataRefreshService.refreshAll();
          console.log(
            `Metadata refresh completed: ${summary.moviesRefreshed} movie(s), ${summary.seriesRefreshed} series refreshed, ${summary.failures} failure(s).`,
          );
        },
        // Single-flight with every other library-wide sweep; a deferral retries when the
        // gate frees instead of skipping the day (2026-12-13: 10–13 s loop stalls while
        // `subtitle-sync` ran beside the scan).
        { gate: heavyJobGate, retryOnIdle: true },
      );
      console.log('Library scan scheduled daily at 2 AM.');

      // Imported files must become visible without a human rescanning each show.
      // Bounded to 25 series per pass and a no-op when nothing is unlinked.
      // One-off-ish backfill for rows that predate migration 0019: the adult scan derives
      // series shelves and tags on upsert, but existing rows keep the defaults until the
      // next daily import. Runs every 20 minutes and goes quiet once nothing is missing.
      // One nightly artefact that answers "what happened yesterday" (B7): correlates task
      // executions by task name over a fixed window, plus the library/queue/quarantine state.
      // Additive only - one JSON line per night, nothing pruned or repaired.
      scheduler.schedule('nightly-receipt', '0 5 * * *', async () => {
        const windowHours = 24;
        const since = new Date(Date.now() - windowHours * 60 * 60 * 1000);
        const executions = await prisma.drizzle
          .select({
            taskName: dbSchema.taskExecutions.taskName,
            status: dbSchema.taskExecutions.status,
            errorMessage: dbSchema.taskExecutions.errorMessage,
          })
          .from(dbSchema.taskExecutions)
          .where(sql`${dbSchema.taskExecutions.startedAt} >= ${Math.floor(since.getTime() / 1000)}`);
        const youtubeRows = await prisma.drizzle
          .select({ status: dbSchema.youtubeVideos.status, count: sql<number>`count(*)` })
          .from(dbSchema.youtubeVideos)
          .groupBy(dbSchema.youtubeVideos.status);
        const youtubeCounts = new Map(
          (youtubeRows as Array<{ status: string; count: number }>).map((row) => [row.status, Number(row.count)]),
        );
        const libraryRows = await (prisma.drizzle as any).all(sql`
          SELECT
            (SELECT COUNT(*) FROM Movie) AS movies,
            (SELECT COUNT(*) FROM Series) AS series,
            (SELECT COUNT(*) FROM Episode) AS episodes
        `);
        const counts = (libraryRows[0] ?? { movies: 0, series: 0, episodes: 0 }) as {
          movies: number; series: number; episodes: number;
        };
        const mediaRoot = process.env.YOUTUBE_DIR ?? '/data/Youtube';
        const quarantine = await reportQuarantine({
          listFiles: async (root) => {
            const entries = await readdir(root, { withFileTypes: true }).catch(() => []);
            const files: Array<{ path: string; sizeBytes: number; mtimeMs: number }> = [];
            for (const entry of entries) {
              if (!entry.isFile() || entry.name.endsWith('.jsonl')) continue;
              const full = path.join(root, entry.name);
              try {
                const info = await stat(full);
                files.push({ path: full, sizeBytes: Number(info.size), mtimeMs: Number(info.mtimeMs) });
              } catch {
                // vanished mid-scan: not counted
              }
            }
            return files;
          },
        }, [process.env.QUARANTINE_DIR ?? `${mediaRoot}/_quarantine`]);
        const receipt = buildEngineNightlyReceipt({
          windowHours,
          taskExecutions: executions as Array<{ taskName: string; status: string; errorMessage?: string | null }>,
          youtube: {
            available: youtubeCounts.get('AVAILABLE') ?? 0,
            pending: youtubeCounts.get('PENDING') ?? 0,
            failed: youtubeCounts.get('FAILED') ?? 0,
          },
          library: { movies: Number(counts.movies), series: Number(counts.series), episodes: Number(counts.episodes) },
          quarantine: { heldBytes: quarantine.totalBytes, reclaimableBytes: quarantine.reclaimableBytes },
        });
        await appendFile(
          path.join(process.env.CONFIG_DIR ?? '/config', 'nightly-receipts.jsonl'),
          `${JSON.stringify(receipt)}\n`,
        );
        console.log(formatEngineNightlyReceipt(receipt));
      });

      // Owner-gated by contract (deleting media is owner-only), but the quarantine volume
      // was invisible: /data/_quarantine held 40 GB after the autumn imports and nothing
      // reported it. This daily pass only reports, so the owner can decide.
      scheduler.schedule('quarantine-report', '17 6 * * *', async () => {
        const mediaRoot = process.env.YOUTUBE_DIR ?? '/data/Youtube';
        const tvRoot = (await settingsService.get()).mediaManagement.tvRootFolder;
        const roots = [...new Set([
          process.env.QUARANTINE_DIR ?? `${mediaRoot}/_quarantine`,
          tvRoot ? `${tvRoot}/../_quarantine` : '',
        ].filter((value) => value.length > 0))];
        const summary = await reportQuarantine({
          listFiles: async (root) => {
            const entries = await readdir(root, { withFileTypes: true }).catch(() => []);
            const files: Array<{ path: string; sizeBytes: number; mtimeMs: number }> = [];
            for (const entry of entries) {
              if (!entry.isFile()) continue;
              if (entry.name.endsWith('.jsonl')) continue; // manifests stay
              const full = path.join(root, entry.name);
              try {
                const info = await stat(full);
                files.push({ path: full, sizeBytes: Number(info.size), mtimeMs: Number(info.mtimeMs) });
              } catch {
                // A file that vanished mid-scan is simply not counted.
              }
            }
            return files;
          },
        }, roots);
        if (summary.totalFiles > 0) {
          console.log(formatQuarantineSummary(summary));
        }
      });

      scheduler.schedule('adult-series-tags-backfill', '16,46 * * * *', async () => {
        const result = await backfillAdultDerivedTags(prisma.drizzle, { limit: 300 });
        if (result.filled > 0) {
          console.log(
            `Adult series/tags backfill: ${result.filled} row(s) derived, ${result.remaining} still pending.`,
          );
        }
      });

      scheduler.schedule('episode-file-link', '5,20,35,50 * * * *', async () => {
        // Self-heal first: a series whose recorded folder no longer exists scans
        // nothing, so its files look missing and its episodes are unplayable
        // (measured 2026-11-21: For All Mankind pointed at a deleted "... Season 1"
        // folder while 50 clean files sat in "... (2019)/Season 0N").
        const tvRoot = (await settingsService.get()).mediaManagement.tvRootFolder;
        if (tvRoot) {
          const repairedPaths = await episodeFileLinker.repairSeriesPaths(tvRoot);
          if (repairedPaths.repaired > 0) {
            console.log(
              `Series paths repaired: ${repairedPaths.repaired} row(s) repointed to their real folder `
              + `(${repairedPaths.unresolved} unresolved).`,
            );
          }
        }
        const linked = await episodeFileLinker.run(25);
        if (linked.filesLinked > 0 || linked.failures > 0) {
          console.log(
            `File link: ${linked.filesLinked} file(s) linked — ${linked.seriesScanned} series `
            + `(${linked.seriesWithMissingFiles} had gaps) and ${linked.moviesScanned} movie(s) `
            + `(${linked.moviesWithMissingFiles} had gaps); dangling paths repaired `
            + `${linked.danglingRepaired}, stale duplicates removed ${linked.duplicateVariantsRemoved}, `
            + `rows dropped for missing media ${linked.variantRowsRemovedForMissingMedia}, `
            + `unresolved ${linked.danglingUnresolved}; `
            + `${linked.failures} failure(s), ${linked.durationMs} ms.`,
          );
        }
      });
      console.log('Episode file link scheduled every 15 minutes.');

      // Series folders on disk that the scan never registers are invisible
      // forever (scanEpisodes only validates known rows). This closes the loop
      // by importing them through the same pipeline as "Import Existing".
      const folderImportService = new LibraryFolderImportService(
        prisma,
        metadataProvider as any,
      );
      // Distinguishes "someone is watching" from "a client is paused with its
      // 10-second beacon still running" so the post-import scan is not deferred
      // indefinitely (see PlaybackActivityGate).

      const episodeThumbnailService = new EpisodeThumbnailService(prisma);
      scheduleHeavy(scheduler, heavyJobGate, 'episode-thumbnails', '4,14,24,34,44,54 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'episode-thumbnails', playbackSessionRegistry)) return;
        const result = await episodeThumbnailService.generateMissing(40);
        if (result.generated > 0 || result.failed > 0) {
          console.log(
            `Episode thumbnails: generated ${result.generated}, skipped ${result.skipped}, failed ${result.failed}`,
          );
        }
      });

      const youtubeRoot = process.env.YOUTUBE_DIR ?? '/data/Youtube';
      const configDir = process.env.CONFIG_DIR ?? '/config';

      // A process that died mid-download leaves rows DOWNLOADING forever, and nothing retries them
      // until the 30-minute stale guard inside downloadPending. After a restart no process owns any
      // claim, so clear them all once at boot (2026-11-09: four claims survived two restarts).
      void (async () => {
        try {
          const reset = await prisma.drizzle
            .update(dbSchema.youtubeVideos)
            .set({ status: 'PENDING' })
            .where(eq(dbSchema.youtubeVideos.status, 'DOWNLOADING'));
          const changes = (reset as { changes?: number }).changes ?? 0;
          if (changes > 0) console.log(`YouTube: reset ${changes} stale DOWNLOADING claim(s) at boot`);
        } catch (error) {
          console.warn('YouTube: could not reset stale DOWNLOADING claims:', error);
        }
      })();

      scheduler.schedule('subtitle-wanted-priority', '30 6 * * *', async () => {
        const result = await queuePriorityWanted(prisma.drizzle, {
          configDir: process.env.CONFIG_DIR ?? '/config',
          days: 14,
          limit: 200,
        });
        console.log(
          `Priority subtitle wanted: ${result.variants} variants, queued en ${result.queuedEn}, zho ${result.queuedZho}`,
        );
      });

      scheduler.schedule('subtitle-coverage', '15 6 * * *', async () => {
        const snapshot = await snapshotCoverage(prisma.drizzle, {
          configDir: process.env.CONFIG_DIR ?? '/config',
          days: 14,
          limit: 100,
        });
        console.log(
          `Subtitle coverage: ${snapshot.items.length} priority items, `
          + `dual ${snapshot.counts.dual}, zho-only ${snapshot.counts['zho-only']}, `
          + `en-only ${snapshot.counts['en-only']}, none ${snapshot.counts.none}`,
        );
      });

      scheduleHeavy(scheduler, heavyJobGate, 'adult-thumbnails', '8,18,28,38,48,58 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'adult-thumbnails', playbackSessionRegistry)) return;
        const rows = await prisma.drizzle
          .select({ id: dbSchema.adultItems.id, path: dbSchema.adultItems.path })
          .from(dbSchema.adultItems)
          .orderBy(asc(dbSchema.adultItems.id));
        const result = await generateMissingAdultThumbnails({
          rows,
          thumbnails: new AdultThumbnailService(),
          limit: 8,
        });
        if (result.generated > 0 || result.failures.length > 0) {
          console.log(
            `Adult thumbnails: generated ${result.generated}, `
            + `failed ${result.failures.length}, scanned ${result.scanned}`,
          );
        }
      });

      scheduler.schedule('staging-tidy', '30 4 * * *', async () => {
        const candidates = await planTidy();
        if (candidates.length === 0) return;
        const result = await applyTidy(candidates);
        console.log(
          `Staging tidy: deleted ${result.deleted} abandoned file(s), ${result.bytes} bytes`
          + (result.failed.length > 0 ? `, failed ${result.failed.length}` : ''),
        );
      });

      // The scanner used to be reachable only from the SPA's "Scan music" button, so files filed by
      // the operator stayed invisible to the library. Register them here, ten minutes before the
      // nightly receipt counts the tables (track chore_migrate_hermes_automation_20261107, Phase 9).
      // Same gap as music: adult files were only registered when the SPA pressed "import", so an
      // operator-filed release stayed invisible. Register them here daily (05:05, after the music
      // scan, before the 05:10 music receipt).
      scheduleHeavy(scheduler, heavyJobGate, 'adult-library-scan', '5 5 * * *', async () => {
        try {
          const summary = await runAdultLibraryImport(prisma.drizzle);
          console.log(
            `Adult library scan: scanned ${summary.scanned}, created ${summary.created}, `
            + `updated ${summary.updated}, needsReview ${summary.needsReview}, `
            + `notSeen ${summary.notSeen}, retired ${summary.retired}`,
          );
        } catch (error) {
          console.error('Adult library scan failed:', error);
        }
      });

      // Once a day meant new music stayed invisible for up to 24 h: a track filed
      // at 09:00 could not be played until 05:00 the next morning. The scan walks
      // ~220 files, so it runs every 30 minutes and only logs when counts change.
      let lastMusicScanTotals: { tracks: number; albums: number; artists: number } | null = null;
      scheduleHeavy(scheduler, heavyJobGate, 'music-scan', '20,50 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'music-scan', playbackSessionRegistry)) return;
        const summary = await runMusicLibraryScan(prisma.drizzle, { dryRun: false });
        const changed = lastMusicScanTotals === null
          || summary.tracks !== lastMusicScanTotals.tracks
          || summary.albums !== lastMusicScanTotals.albums
          || summary.artists !== lastMusicScanTotals.artists;
        lastMusicScanTotals = { tracks: summary.tracks, albums: summary.albums, artists: summary.artists };
        if (changed) {
          console.log(
            `Music scan: scanned ${summary.scanned}, tracks ${summary.tracks}, `
            + `albums ${summary.albums}, artists ${summary.artists}, unreadable ${summary.unreadable.length}`,
          );
        }
      });

      scheduler.schedule('music-nightly-receipt', '10 5 * * *', async () => {
        const drizzle = prisma.drizzle;
        // Every music table is a plain SQLite table; one count helper avoids three typed variants.
        const countRows = async (table: any): Promise<number> => {
          const rows = await drizzle.select({ n: sql<number>`count(*)` }).from(table);
          return Number(rows[0]?.n ?? 0);
        };
        const [tracks, artists, albums] = await Promise.all([
          countRows(dbSchema.musicTracks),
          countRows(dbSchema.musicArtists),
          countRows(dbSchema.musicAlbums),
        ]);
        const weekAgo = Date.now() - 7 * 24 * 60 * 60 * 1000;
        const ingests = (await readIngestReceipts(configDir, 500))
          .filter((receipt) => Date.parse(receipt.at) >= weekAgo);
        const receipt = buildNightlyReceipt({ tracks, artists, albums, ingests });
        await appendNightlyReceipt(configDir, receipt);
        console.log(
          `Music nightly receipt: tracks ${tracks}, artists ${artists}, albums ${albums}, `
          + `ingests ${receipt.ingests.attempted} (failed ${receipt.ingests.failed})`,
        );
      });

      // Triage 2026-12-21 21:27: the poll's work stalled the event loop 2.3 s during playback
      // and the TV's playback-progress POST timed out. Run it on the heavy gate and stand down
      // while a playback session is progressing (retry when the gate frees).
      scheduleHeavy(scheduler, heavyJobGate, 'youtube-poll', '20 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'youtube-poll', playbackSessionRegistry)) return;
        const receipt = await pollAllSubscriptions(prisma.drizzle, { configDir });
        console.log(
          `YouTube poll: ${receipt.subscriptions} subscriptions, queued ${receipt.queued}, `
          + `failures ${receipt.failures}`,
        );
      }, { retryOnIdle: true });

      scheduleHeavy(scheduler, heavyJobGate, 'youtube-download', '*/20 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'youtube-download', playbackSessionRegistry)) return;
        const receipt = await downloadPending(prisma.drizzle, {
          configDir,
          mediaRoot: youtubeRoot,
          // Measured 2026-11-09: a 4-item batch of 1080p60 sources (each needing a libx264 encode on
          // this CPU) ran 35+ min, so the job outlived its 20-minute slot and history only showed
          // restart-failed rows. 2 keeps a batch inside one slot and produces a receipt each cycle;
          // throughput is unchanged because the scheduler serialises the job anyway.
          limit: 2,
          onFailure: (failure) => importNotificationDispatch?.notifyYoutubeFailure(failure),
        });
        if (receipt.attempted > 0 || receipt.failed.length > 0) {
          console.log(
            `YouTube download: attempted ${receipt.attempted}, downloaded ${receipt.downloaded}, `
            + `failed ${receipt.failed.length}`,
          );
        }
      });

      // Rows whose file was re-organised (or lost) kept their old path, so the
      // library advertised titles that could not play — measured 2026-11-19 with
      // YouTube video 315, whose file had moved into a channel folder. Repoint by
      // the [youtube-id] token, and retire rows whose file is really gone.
      scheduler.schedule('youtube-reconcile', '9,39 * * * *', async () => {
        const result = await reconcileYoutubePaths({
          listRows: async () => {
            const rows = await prisma.drizzle
              .select({ id: dbSchema.youtubeVideos.id, path: dbSchema.youtubeVideos.path })
              .from(dbSchema.youtubeVideos)
              .where(eq(dbSchema.youtubeVideos.status, 'AVAILABLE'));
            return rows as Array<{ id: number; path: string | null }>;
          },
          fileExists: async (file) => {
            try {
              await stat(file);
              return true;
            } catch {
              return false;
            }
          },
          listFiles: listMediaFilesRecursive,
          updatePath: async (id, file) => {
            await prisma.drizzle
              .update(dbSchema.youtubeVideos)
              .set({ path: file })
              .where(eq(dbSchema.youtubeVideos.id, id));
          },
          markUnavailable: async (id, error) => {
            await prisma.drizzle
              .update(dbSchema.youtubeVideos)
              .set({ status: 'FAILED', error })
              .where(eq(dbSchema.youtubeVideos.id, id));
          },
        }, { mediaRoot: youtubeRoot });
        if (result.repointed.length > 0 || result.unavailable.length > 0) {
          console.log(
            `YouTube paths: ${result.repointed.length} repointed, `
            + `${result.unavailable.length} retired (${result.checked} rows checked).`,
          );
        }
      });

      // The archive importer and the downloader can both record the same video
      // (ids 7/288/315 were one video), so the library listed it more than once.
      // Keep one row per [youtube-id], merge its watch state, retire the rest —
      // rows only, never files.
      scheduler.schedule('youtube-dedupe', '7,37 * * * *', async () => {
        const result = await dedupeYoutubeRows({
          listRows: async () => {
            const rows = await prisma.drizzle
              .select({
                id: dbSchema.youtubeVideos.id,
                path: dbSchema.youtubeVideos.path,
                isWatched: dbSchema.youtubeVideos.isWatched,
                position: dbSchema.youtubeVideos.position,
                watchedAt: dbSchema.youtubeVideos.watchedAt,
              })
              .from(dbSchema.youtubeVideos)
              .where(eq(dbSchema.youtubeVideos.status, 'AVAILABLE'));
            return rows as Array<{ id: number; path: string | null; isWatched: boolean; position: number; watchedAt: number | null }>;
          },
          fileExists: async (file) => {
            try {
              await stat(file);
              return true;
            } catch {
              return false;
            }
          },
          updateRow: async (id, patch) => {
            await prisma.drizzle.update(dbSchema.youtubeVideos).set(patch as any).where(eq(dbSchema.youtubeVideos.id, id));
          },
          retireRow: async (id, reason) => {
            await prisma.drizzle
              .update(dbSchema.youtubeVideos)
              .set({ status: 'DELETED', error: reason })
              .where(eq(dbSchema.youtubeVideos.id, id));
          },
        });
        if (result.retired.length > 0) {
          console.log(
            `YouTube dedupe: ${result.retired.length} duplicate row(s) retired across ${result.groups} video(s).`,
          );
        }
      });

      // Every AVAILABLE row had publishedAt = NULL (measured 2026-11-20): yt-dlp's
      // flat channel/playlist listings carry no date, so the podcast axis had no
      // dates to work with. Each download's info sidecar does, so this bounded pass
      // backfills the library and covers anything that slips through.
      scheduler.schedule('youtube-dates-backfill', '12,42 * * * *', async () => {
        const result = await backfillYoutubeDates({
          listRows: async (limit) => {
            const rows = await prisma.drizzle
              .select({
                id: dbSchema.youtubeVideos.id,
                path: dbSchema.youtubeVideos.path,
                publishedAt: dbSchema.youtubeVideos.publishedAt,
              })
              .from(dbSchema.youtubeVideos)
              .where(and(
                isNull(dbSchema.youtubeVideos.publishedAt),
                eq(dbSchema.youtubeVideos.status, 'AVAILABLE'),
                sql`${dbSchema.youtubeVideos.path} IS NOT NULL`,
              ))
              .limit(limit);
            return rows as Array<{ id: number; path: string; publishedAt: Date | null }>;
          },
          readFile: async (file, encoding) => readFile(file, encoding),
          updateRow: async (id, publishedAt) => {
            await prisma.drizzle
              .update(dbSchema.youtubeVideos)
              .set({ publishedAt })
              .where(eq(dbSchema.youtubeVideos.id, id));
          },
        }, { limit: 200 });
        if (result.filled > 0) {
          console.log(
            `YouTube dates: filled ${result.filled} of ${result.checked} row(s) `
            + `(missing info ${result.missingInfo}, unreadable ${result.unreadable}).`,
          );
        }
      });

      // Podcast retention (owner request 2026-11-20): keep the newest N per source and
      // quarantine anything older — watched or not — because the old watched+7d rule let
      // unwatched episodes pile up for ever. Runs hourly, plans first, moves through the
      // quarantine engine (recoverable), and writes one receipt line per pruned episode.
      scheduler.schedule('youtube-podcast-retention', '25 * * * *', async () => {
        try {
        const mediaRoot = process.env.YOUTUBE_DIR ?? '/data/Youtube';
        const quarantineRoot = process.env.QUARANTINE_DIR ?? `${mediaRoot}/_quarantine`;
        const videos = await prisma.drizzle
          .select({
            id: dbSchema.youtubeVideos.id,
            subscriptionId: dbSchema.youtubeVideos.subscriptionId,
            status: dbSchema.youtubeVideos.status,
            publishedAt: dbSchema.youtubeVideos.publishedAt,
            isWatched: dbSchema.youtubeVideos.isWatched,
            position: dbSchema.youtubeVideos.position,
            lastPlayedAt: dbSchema.youtubeVideos.lastPlayedAt,
            path: dbSchema.youtubeVideos.path,
          })
          .from(dbSchema.youtubeVideos)
          .where(eq(dbSchema.youtubeVideos.status, 'AVAILABLE'));
        const subscriptions = await prisma.drizzle
          .select({ id: dbSchema.youtubeSubscriptions.id, options: dbSchema.youtubeSubscriptions.options })
          .from(dbSchema.youtubeSubscriptions);
        // Retention is OPT-IN per source: a source is podcast-shaped only when it asks
        // for a keep window. The legacy archive subscription (one coding channel, 362
        // videos) must never be pruned to three just because the pass runs.
        const keepBySubscription = new Map<number, number>();
        for (const row of subscriptions as Array<{ id: number; options: unknown }>) {
          const options = (row.options ?? {}) as { keepLatest?: unknown; podcast?: unknown };
          const keep = Number(options.keepLatest);
          if (options.podcast === true || (Number.isFinite(keep) && keep >= 1)) {
            keepBySubscription.set(Number(row.id), Number.isFinite(keep) ? Math.max(1, Math.min(20, keep)) : 3);
          }
        }
        if (keepBySubscription.size === 0) return;
        const receiptsPath = path.join(process.env.CONFIG_DIR ?? '/config', 'youtube-prune-receipts.jsonl');
        // Cancel queued episodes beyond the window before downloading them: a fresh
        // playlist poll queued 25 while the window keeps 3 (measured 2026-11-21).
        let trimmed = 0;
        for (const [subscriptionId, keepLatest] of keepBySubscription) {
          const queued = await prisma.drizzle
            .select({ id: dbSchema.youtubeVideos.id, publishedAt: dbSchema.youtubeVideos.publishedAt })
            .from(dbSchema.youtubeVideos)
            .where(and(
              eq(dbSchema.youtubeVideos.subscriptionId, subscriptionId),
              eq(dbSchema.youtubeVideos.status, 'PENDING'),
            ));
          const cancelIds = planPodcastQueueTrim(queued as Array<{ id: number; publishedAt: Date | null }>, keepLatest + 2);
          for (const id of cancelIds) {
            await prisma.drizzle.update(dbSchema.youtubeVideos).set({
              status: 'DELETED',
              error: 'podcast-window: newer episodes fill the keep window',
            }).where(eq(dbSchema.youtubeVideos.id, id));
          }
          trimmed += cancelIds.length;
        }
        if (trimmed > 0) {
          console.log(`YouTube podcast retention: cancelled ${trimmed} queued episode(s) outside the keep window.`);
        }
        const result = await runPodcastRetention({
          listVideos: async () => (videos as Array<{ id: number; subscriptionId: number | null; status: string; publishedAt: Date | null; isWatched: boolean; position: number; lastPlayedAt: Date | null; path: string | null }>)
            .filter((video) => video.subscriptionId !== null && keepBySubscription.has(Number(video.subscriptionId))),
          keepLatestFor: async (subscriptionId) => keepBySubscription.get(subscriptionId) ?? 3,
          quarantine: async (paths) => {
            const plan = planQuarantine(paths, { mediaRoot, quarantineRoot });
            const outcome = await executeQuarantine(plan, {
              io: {
                mkdir: (dir, mkdirOptions) => mkdir(dir, mkdirOptions),
                rename: (from, to) => rename(from, to),
                copyFile: (from, to) => copyFile(from, to),
                unlink: (file) => unlink(file),
                stat: async (file) => ({ size: (await stat(file)).size }),
              },
              dryRun: false,
            });
            const quarantineByOriginal = new Map(plan.entries.map((entry) => [entry.originalPath, entry.quarantinePath]));
            return {
              moved: outcome.moved.map((originalPath) => ({
                originalPath,
                quarantinePath: quarantineByOriginal.get(originalPath) ?? originalPath,
              })),
              failed: outcome.failed,
            };
          },
          markQuarantined: async (moved, reason) => {
            for (const entry of moved) {
              await prisma.drizzle.update(dbSchema.youtubeVideos).set({
                status: 'QUARANTINED',
                path: entry.quarantinePath,
                error: reason,
              }).where(eq(dbSchema.youtubeVideos.id, entry.id));
            }
          },
          appendReceipt: async (lines) => { await appendFile(receiptsPath, `${lines.join('\n')}\n`); },
        }, { dryRun: false });
        if (result.moved.length > 0 || result.failed.length > 0) {
          console.log(
            `YouTube podcast retention: quarantined ${result.moved.length} of ${result.planned} planned `
            + `episode(s), ${result.failed.length} failed.`,
          );
        }
        } catch (error) {
          console.warn('YouTube podcast retention failed:', error);
        }
      });

      scheduler.schedule('youtube-retention', '45 5 * * *', async () => {
        const mediaRoot = process.env.YOUTUBE_DIR ?? '/data/Youtube';
        const receipt = await runRetention(prisma.drizzle, {
          configDir,
          mediaRoot,
          quarantineRoot: process.env.QUARANTINE_DIR ?? `${mediaRoot}/_quarantine`,
          dryRun: false,
        });
        console.log(
          `YouTube retention: ${receipt.candidates} candidates, moved ${receipt.moved.length}, `
          + `failed ${receipt.failed.length}`,
        );
      });

      // Every 30 minutes, not once a day: a movie downloaded at 09:00 used to sit
      // in /data with no Movie row until 02:40 the next day, so the client could
      // not see it at all (measured 2026-11-17 with The Commitments and The Blues
      // Brothers). The run is a cheap folder-vs-DB diff when nothing is new.
      scheduleHeavy(scheduler, heavyJobGate, 'folder-import', '23,53 * * * *', async () => {
        if (await deferHeavyJobDuringPlayback(prisma, 'folder-import', playbackSessionRegistry)) return;
        const settings = await settingsService.get();
        const result = await folderImportService.run({
          movieRootFolder: settings.mediaManagement.movieRootFolder,
          tvRootFolder: settings.mediaManagement.tvRootFolder,
        });
        console.log(
          `Folder import: scanned ${result.foldersScanned} folder(s), skipped ${result.foldersSkipped}, `
          + `imported ${result.imported} item(s), failed ${result.failed}`
          + (result.unmatched.length > 0 ? `, unmatched ${result.unmatched.join(', ')}` : '')
          + (result.unknownEpisodeFiles.length > 0
            ? `, ${result.unknownEpisodeFiles.length} file(s) with no episode row: `
              + result.unknownEpisodeFiles.map(file => path.basename(file)).join(', ')
            : ''),
        );

        // A fresh import is the moment its subtitle sidecars exist on disk. The
        // library scan (which registers them) used to run only at 2 AM, so a
        // movie imported during the day showed "no subtitles" for hours even
        // though .srt files were sitting next to the video. Scan only when
        // something was actually imported: nothing new means nothing to do.
        //
        // The scan is heavy (113 s measured) and shares this process with the
        // API, so it must not start while someone is watching: a client's
        // playback-progress beacon timed out on 2026-11-18 because the scan was
        // running. Defer the scan to the next pass when a session is live.
        //
        // "Live" means the position is moving, not merely that a beacon arrived.
        // The client beacons every 10 s even while paused; a bare "row updated in
        // the last 5 minutes" test therefore deferred every pass for the 7 hours
        // the owner left the player paused (measured 2026-11-19: six consecutive
        // passes deferred, so freshly imported media waited for the 02:00 scan).
        // The gate is consulted on every pass so its snapshot stays fresh.
        sharedPlaybackGate ??= new PlaybackActivityGate(prisma);
        const playbackActive = await sharedPlaybackGate.isActive();

        if (result.imported > 0 && playbackActive) {
          console.log('Post-import scan deferred: a playback session is actively progressing.');
        } else if (result.imported > 0) {
          // Triage 2026-12-20 19:03: the 10-minute post-import scan kept stalling the event loop
          // while the owner pressed Play (stream + subtitle open failed). Stop mid-pass when a
          // playback session is progressing; the next folder-import pass picks the rest up.
          const scan = await libraryScanService.scanAll({
            movieRootFolder: settings.mediaManagement.movieRootFolder,
            tvRootFolder: settings.mediaManagement.tvRootFolder,
          }, {
            shouldPause: async () => sharedPlaybackGate !== null && await sharedPlaybackGate.isActive(),
          });
          console.log(
            `Post-import scan: ${scan.moviesAdded} movie(s), ${scan.tvEpisodesAdded} episode(s), `
            + `${scan.subtitleFilesDetected} subtitle file(s) detected (${scan.durationMs} ms).`,
          );
        }
      });
    } catch (error) {
      console.error('Failed to schedule library scan:', error);
    }

    try {
      scheduler.schedule('auto-update-check', '0 4 * * *', async () => {
        const latestSettings = await settingsService.get();
        if (!latestSettings.update.autoUpdateEnabled) {
          return;
        }

        const check = await updateService.checkForUpdate({
          branch: latestSettings.update.branch,
        });

        if (!check.updateAvailable || !check.release) {
          return;
        }

        await updateService.downloadUpdate({
          version: check.release.version,
        });
        console.log(`Auto-update download completed for ${check.release.version}`);
      });
      console.log('Auto-update check scheduled daily at 4 AM (download-only when enabled).');
    } catch (error) {
      console.error('Failed to schedule auto-update check:', error);
    }
  };

  let backgroundServicesStopped = false;
  let initialized = false;

  const stopBackgroundServices = async (): Promise<void> => {
    if (backgroundServicesStopped) {
      return;
    }
    backgroundServicesStopped = true;
    if (arr?.seedingProtector) {
      arr.seedingProtector.stop();
    }
    arr?.variantLifecycle.close();
    const torrentManager = arr?.torrentManagerForLifecycle;
    if (torrentManager && (torrentManager as any).destroy) {
      await (torrentManager as any).destroy();
    }
  };

  const container: ServiceContainer = {
    slim,
    prisma,
    settings,
    eventHub,
    scheduler,
    settingsService,
    updateService,
    httpClient,
    activityEventEmitter,
    organizer,
    importManager,
    libraryScanService,
    metadataProvider,
    metadataRefreshService,
    playbackService,
    playbackRepository,
    discoveryService,
    backupService,
    systemHealthService,
    mediaService,
    collectionService,
    apiDependencies,
    arr,
    registerScheduledJobs,
    initialize: async (): Promise<void> => {
      if (initialized) {
        return;
      }
      initialized = true;

      await new DataDirectoryInitializer(resolveRequiredDataDirectories({
        mediaDir: env.MEDIA_DIR ?? '/data',
        incompleteDirectory: settings.torrentLimits.incompleteDirectory,
        completeDirectory: settings.torrentLimits.completeDirectory,
        movieRootFolder: settings.mediaManagement.movieRootFolder,
        tvRootFolder: settings.mediaManagement.tvRootFolder,
      })).initialize();

      // Library containers (kind + root) for the shared foundation: Movies/TV from settings, Adult
      // from adultRootFolder. Idempotent and additive; movies/TV queries are unaffected.
      try {
        // The generic client accessors do not expose the new tables yet; use drizzle directly for
        // this boot-time seeding (three tiny statements, no relations needed).
        const libraryDb = {
          library: {
            findMany: () => prisma.drizzle.select().from(dbSchema.libraries),
            create: async ({ data }: { data: Record<string, unknown> }) =>
              (await prisma.drizzle.insert(dbSchema.libraries).values(data).returning())[0],
            update: async ({ where, data }: { where: { id: number }; data: Record<string, unknown> }) => {
              await prisma.drizzle.update(dbSchema.libraries).set(data).where(eq(dbSchema.libraries.id, where.id));
            },
          },
        };
        const libraries = await ensureLibraryRegistry(libraryDb, {
          movieRootFolder: settings.mediaManagement.movieRootFolder,
          tvRootFolder: settings.mediaManagement.tvRootFolder,
          adultRootFolder: settings.mediaManagement.adultRootFolder,
        });
        console.info(`[boot] libraries: ${libraries.map((row) => `${row.kind}${row.enabled ? '' : ' (off)'}`).join(', ')}`);
      } catch (error) {
        console.warn('[boot] library registry seeding failed:', error);
      }

      if (arr) {
        const browserAcceptanceAcquisitionFixture = env.BROWSER_ACCEPTANCE_ACQUISITION_FIXTURE === 'true';
        const createTorrentManager = options.createTorrentManager ?? createRuntimeTorrentManager;
        const torrentManager: any = browserAcceptanceAcquisitionFixture
          ? new BrowserAcceptanceTorrentManager(torrentRepository, {
              incompleteDirectory: settings.torrentLimits.incompleteDirectory,
              completeDirectory: settings.torrentLimits.completeDirectory,
              sourceFile: env.BROWSER_ACCEPTANCE_ACQUISITION_SOURCE_FILE,
              completionDelayMs: Number.parseInt(
                env.BROWSER_ACCEPTANCE_COMPLETION_DELAY_MS ?? '',
                10,
              ) || undefined,
            })
          : await createTorrentManager(torrentRepository, {
              incomplete: settings.torrentLimits.incompleteDirectory,
              complete: settings.torrentLimits.completeDirectory,
              seedRatioLimit: settings.torrentLimits.seedRatioLimit,
              seedTimeLimitMinutes: settings.torrentLimits.seedTimeLimitMinutes,
              seedLimitAction: settings.torrentLimits.seedLimitAction,
              maxActiveDownloads: settings.torrentLimits.maxActiveDownloads,
            });
        if (browserAcceptanceAcquisitionFixture) {
          await torrentManager.initialize();
        }
        torrentManagerBridge.attach(torrentManager);

        const seedingProtector = new SeedingProtector(torrentManager as any, torrentRepository, prisma as any);
        torrentManager.setPrisma?.(prisma as any);
        seedingProtector.start();

        // Initialize background automation services
        new RssMediaMonitor(arr.rssSyncService, torrentManager, prisma, metadataProvider, customFormatRepository);

        await arr.variantLifecycle.start();

        await arr.catalogCache.load();
        arr.catalogCache.watch();

        arr.seedingProtector = seedingProtector;
        arr.torrentManagerForLifecycle = torrentManager;
      }

      registerScheduledJobs();
      // Recovery of missed runs is deliberately deferred until after app.listen():
      // a missed library scan must not delay the HTTP listener (2026-11-07).
    },
    startSchedulerRecovery: async (): Promise<void> => {
      try {
        await scheduler.start();
      } catch (error) {
        console.error('Scheduler recovery failed:', error);
      }
    },
    stopBackgroundServices,
    close: async (): Promise<void> => {
      await stopBackgroundServices();
      if (prisma && typeof prisma.$disconnect === 'function') {
        await prisma.$disconnect();
      }
    },
  };

  return container;
}
