import type { DatabaseClient } from '../db/drizzleClient';
import type { IndexerRepository } from '../repositories/IndexerRepository';
import type { MediaRepository } from '../repositories/MediaRepository';
import type { ActivityEventRepository } from '../repositories/ActivityEventRepository';
import type { TaskExecutionsRepository } from '../repositories/TaskExecutionsRepository';
import type { IndexerHealthRepository } from '../repositories/IndexerHealthRepository';
import type { NotificationRepository } from '../repositories/NotificationRepository';
import type { NotificationTransportRegistry } from '../services/notifications/NotificationTransportRegistry';
import type { QualityProfileRepository } from '../repositories/QualityProfileRepository';
import type { DownloadClientRepository } from '../repositories/DownloadClientRepository';
import type { CustomFormatRepository } from '../repositories/CustomFormatRepository';
import type { ImportListRepository } from '../repositories/ImportListRepository';
import type { CollectionRepository } from '../repositories/CollectionRepository';
import type { MediaService } from '../services/MediaService';
import type { MediaSearchService } from '../services/MediaSearchService';
import type { WantedService } from '../services/WantedService';
import type { WantedSearchService } from '../services/WantedSearchService';
import type { TorrentManager } from '../services/TorrentManager';
import type { SettingsService } from '../services/SettingsService';
import type { SubtitleInventoryApiService } from '../services/SubtitleInventoryApiService';
import type { SubtitleProviderFactory } from '../services/SubtitleProviderFactory';
import type { SubtitleAutomationService } from '../services/SubtitleAutomationService';
import type { SubtitleRequestQueue } from '../services/SubtitleRequestQueue';
import type { PlaybackService } from '../services/PlaybackService';
import type { MetadataProvider } from '../services/MetadataProvider';
import type { CollectionService } from '../services/CollectionService';
import type { SimilarTitlesService } from '../services/SimilarTitlesService';
import type { ImportManager } from '../services/ImportManager';
import type { IndexerFactory } from '../indexers/IndexerFactory';
import type { IndexerTester } from '../indexers/IndexerTester';
import type { ApiEventHub } from './eventHub';
import type { ImportListProviderFactory } from '../services/importLists/ImportListProvider';
import type { ImportListSyncService } from '../services/importLists/ImportListSyncService';
import type { Scheduler } from '../services/Scheduler';
import type { LogReaderService } from '../services/LogReaderService';
import type { BackupService } from '../services/BackupService';
import type { LibraryScanService } from '../services/LibraryScanService';
import type { MetadataRefreshService } from '../services/MetadataRefreshService';
import type { SystemHealthService } from '../services/SystemHealthService';
import type { UpdateService } from '../services/updates/UpdateService';
import type { CatalogCache } from '../services/indexers/CatalogCache';
import type { VariantInventoryIndexer } from '../services/VariantInventoryIndexer';
import type { IndexerServiceDiscovery } from '../services/discovery/IndexerServiceDiscovery';


import type { PlaybackSessionRegistry } from '../services/PlaybackSessionRegistry';

export interface ApiDependencies {
  prisma: DatabaseClient | Record<string, any>;
  mediaService?: Pick<
    MediaService,
    'setMonitored' | 'deleteMedia' | 'getMovieCandidatesForSearch' | 'setEpisodeMonitored'
  > | undefined;
  mediaSearchService?: Pick<
    MediaSearchService,
    'getSearchCandidates' | 'grabRelease' | 'searchMovie' | 'searchAllIndexers' | 'grabReleaseByGuid'
  > | undefined;
  searchAggregationService?: Pick<MediaSearchService, 'searchAllIndexers'> | undefined;
  wantedService?: Pick<WantedService, 'getMissingEpisodes'> | undefined;
  wantedSearchService?: Pick<WantedSearchService, 'autoSearchMovie' | 'autoSearchEpisode' | 'autoSearchAll' | 'autoSearchSeries'> | undefined;
  torrentManager?: Pick<
    TorrentManager,
    | 'addTorrent'
    | 'pauseTorrent'
    | 'resumeTorrent'
    | 'removeTorrent'
    | 'setPriority'
    | 'setSpeedLimits'
    | 'setDownloadPaths'
    | 'getTorrentsStatus'
    | 'getTorrentStatus'
    | 'getActiveTorrents'
  > | undefined;
  importManager?: Pick<
    ImportManager,
    'retryImportByInfoHash' | 'retryImportByActivityEventId'
  > | undefined;
  indexerRepository?: Pick<IndexerRepository, 'findAll' | 'findById' | 'create' | 'update' | 'delete'> | undefined;
  mediaRepository?: Pick<MediaRepository, 'findMovieByTmdbId' | 'upsertMovie' | 'upsertSeries' | 'findSeriesByTvdbId' | 'upsertSeasonsAndEpisodes'> | undefined;
  indexerTester?: Pick<IndexerTester, 'test'> | undefined;
  indexerFactory?: Pick<IndexerFactory, 'fromDatabaseRecord' | 'getDefinition' | 'getCompatibilityReport'> | undefined;
  indexerServiceDiscovery?: Pick<IndexerServiceDiscovery, 'detect'> | undefined;
  subtitleInventoryApiService?: Pick<
    SubtitleInventoryApiService,
    | 'listMovieVariantInventory'
    | 'listEpisodeVariantInventory'
    | 'manualSearch'
    | 'manualDownload'
    | 'uploadSubtitle'
    | 'scanMovieDisk'
    | 'scanEpisodeDisk'
    | 'matchMovieSidecars'
    | 'matchSeriesSidecars'
    | 'deleteSubtitleTrack'
  > | undefined;
  subtitleProviderFactory?: Pick<
    SubtitleProviderFactory,
    | 'getProviderNames'
    | 'resolveManualProvider'
    | 'isProviderAvailable'
    | 'getProviderUnavailableReason'
  > | undefined;
  /** Durable client subtitle requests consumed by the operator's zimuku run (providers removed). */
  subtitleRequestQueue?: Pick<SubtitleRequestQueue, 'request' | 'pendingLines' | 'file'> | undefined;
  subtitleAutomationService?: Pick<
    SubtitleAutomationService,
    'runAutomationCycle' | 'runTargetedAutomationCycle' | 'onMovieImported' | 'onEpisodeImported'
  > | undefined;
  variantInventoryIndexer?: Pick<
    VariantInventoryIndexer,
    'indexMovieVariant' | 'indexEpisodeVariant'
  > | undefined;
  episodeThumbnailService?: {
    thumbnailPath: (episodeId: number) => string;
    hasThumbnail: (episodeId: number) => Promise<boolean>;
  };
  playbackService?: Pick<
    PlaybackService,
    'resolveStreamSource' | 'buildManifest' | 'getProgress' | 'recordHeartbeat' | 'markWatched' | 'markUnwatched' | 'resolveSubtitleTrack' | 'getContinueWatching' | 'getNextUp'
  > | undefined;
  /** In-memory client playback signals; heavy engine jobs defer while one is playing. */
  playbackSessionRegistry?: PlaybackSessionRegistry | undefined;
  settingsService?: Pick<SettingsService, 'get' | 'update'> | undefined;
  activityEventRepository?: Pick<ActivityEventRepository, 'create' | 'query' | 'clear' | 'markAsFailed' | 'export'> | undefined;
  taskExecutionsRepository?: Pick<TaskExecutionsRepository, 'create' | 'update' | 'prune' | 'query' | 'findById'> | undefined;
  indexerHealthRepository?: Pick<IndexerHealthRepository, 'getByIndexerId'> | undefined;
  notificationRepository?: Pick<
    NotificationRepository,
    'findAll' | 'findById' | 'create' | 'update' | 'delete' | 'exists' | 'nameExists'
  > | undefined;
  notificationTransportRegistry?: Pick<NotificationTransportRegistry, 'getTransport'> | undefined;
  qualityProfileRepository?: Pick<
    QualityProfileRepository,
    'findAll' | 'findById' | 'findByName' | 'create' | 'update' | 'delete' | 'isInUse'
  > | undefined;
  downloadClientRepository?: Pick<
    DownloadClientRepository,
    'findAll' | 'findById' | 'create' | 'update' | 'delete' | 'exists' | 'nameExists'
  > | undefined;
  customFormatRepository?: Pick<
    CustomFormatRepository,
    'findAll' | 'findById' | 'findByName' | 'create' | 'update' | 'delete' | 'exists' | 'nameExists' | 'findByQualityProfileId'
  > | undefined;
  metadataProvider?: Pick<MetadataProvider, 'searchMedia' | 'getMediaDetails' | 'getSeriesDetails' | 'findMovieByImdbId'> | undefined;
  eventHub?: ApiEventHub | undefined;
  importListRepository?: Pick<
    ImportListRepository,
    | 'findAll'
    | 'findById'
    | 'create'
    | 'update'
    | 'delete'
    | 'updateLastSync'
    | 'findAllExclusions'
    | 'findExclusionById'
    | 'createExclusion'
    | 'deleteExclusion'
    | 'isExcluded'
  > | undefined;
  importListProviderRegistry?: ImportListProviderFactory | undefined;
  importListSyncService?: Pick<ImportListSyncService, 'syncList' | 'syncAllEnabled'> | undefined;
  collectionRepository?: Pick<
    CollectionRepository,
    'findAll' | 'findById' | 'findByTmdbCollectionId' | 'create' | 'update' | 'delete' | 'getMovieCount' | 'getInLibraryCount' | 'exists' | 'existsByTmdbId'
  > | undefined;
  collectionService?: Pick<
    CollectionService,
    'fetchFromTMDB' | 'createCollection' | 'syncCollectionMovies' | 'searchMissingMovies' | 'requestMissingMovies' | 'linkMovieToCollection' | 'detectMovieCollection'
  > | undefined;
  /** Similar titles for the movie/series detail pages (owner request 2026-11-28). */
  similarTitlesService?: Pick<SimilarTitlesService, 'similarMovies' | 'similarSeries'> | undefined;
  scheduler?: Pick<Scheduler, 'listJobsMeta' | 'runNow' | 'listJobs' | 'isScheduled' | 'reschedule' | 'setTaskExecutionsRepository' | 'triggerTask' | 'toggleEnabled' | 'getHealth'> | undefined;
  logReaderService?: Pick<
    LogReaderService,
    'listFiles' | 'getFileContents' | 'deleteFile' | 'clearFile' | 'getRawFile'
  > | undefined;
  backupService?: Pick<
    BackupService,
    'create' | 'list' | 'get' | 'delete' | 'restore' | 'getSchedule' | 'updateSchedule'
  > | undefined;
  libraryScanService?: Pick<LibraryScanService, 'scanAll'> | undefined;
  metadataRefreshService?: Pick<MetadataRefreshService, 'refreshAll' | 'refreshMovie' | 'refreshSeries'> | undefined;
  systemHealthService?: Pick<
    SystemHealthService,
    'getDiskSpace' | 'getProcessInfo' | 'checkDatabase' | 'checkRootFolders' | 'detectFFmpeg'
  > | undefined;
  updateService?: Pick<
    UpdateService,
    | 'getCurrentVersionInfo'
    | 'getLatestRelease'
    | 'listHistory'
    | 'checkForUpdate'
    | 'downloadUpdate'
    | 'installUpdate'
    | 'getProgress'
    | 'listProgress'
    | 'resetForTests'
  > | undefined;
  catalogCache?: Pick<CatalogCache, 'get' | 'load' | 'invalidate'> | undefined;

}

export interface ApiServerOptions {
  logger?: boolean | undefined;
  heartbeatIntervalMs?: number | undefined;
  torrentStatsIntervalMs?: number | undefined;
  activityPollIntervalMs?: number | undefined;
  healthPollIntervalMs?: number | undefined;
  /**
   * Slim mode: -arr domain routes (torrents, indexers, subtitles, import
   * lists, notifications, quality, download clients, custom formats, releases,
   * blocklist, categories) are not registered, so they return 404 instead of
   * running partially initialised handlers. Defaults to full-stack behaviour.
   */
  slimMode?: boolean | undefined;
}
