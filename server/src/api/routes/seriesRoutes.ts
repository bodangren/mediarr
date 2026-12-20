import type { FastifyInstance } from 'fastify';
import { sendPaginatedSuccess, sendSuccess, parsePaginationParams, paginateArray } from '../contracts';
import { assertFound, parseIdParam, sortByField, assertNoAssociatedTorrents } from '../routeUtils';
import { NotFoundError, ValidationError } from '../../errors/domainErrors';
import type { ApiDependencies } from '../types';
import type { DatabaseClient } from '../../db/drizzleClient';
import { MediaRepository, type BulkSeriesChanges } from '../../repositories/MediaRepository';
import { EpisodeThumbnailService } from '../../services/EpisodeThumbnailService';
import { SeriesMonitoringService, type MonitoringType } from '../../services/SeriesMonitoringService';
import { SeriesOrganizeService, DEFAULT_SERIES_MANAGEMENT_SETTINGS } from '../../services/SeriesOrganizeService';
import { FilenameParsingService } from '../../services/FilenameParsingService';
import { FilterService, type FilterConditionsGroup } from '../../services/FilterService';
import { releaseParser } from '../../services/ReleaseParser';
import type { SearchParams } from '../../services/MediaSearchService';
import { ExistingLibraryScanner } from '../../services/ExistingLibraryScanner';
import { SubtitleVariantRepository } from '../../repositories/SubtitleVariantRepository';
import fs from 'node:fs/promises';
import path from 'node:path';
import {
  metadataForRow,
  planEpisodeReorder,
  type ReorderRow,
} from '../../services/EpisodeOrderRepair';
import { latestPlaybackMap, serializePlaybackState } from '../utils/playbackHelpers';
import { parseLibraryFilters, applyLibraryFilters } from '../utils/queryHelpers';
import { subtitleAvailabilityForVariants } from '../utils/subtitleAvailabilityHelpers';
import { determineEpisodeStatus, type EpisodeStatus } from '../utils/episodeStatusHelpers';
import { safePath } from '../utils/safePath';
import { isPathWithinRoots } from '../utils/pathValidation';
import { getSetupStatus } from './setupRoutes';
import { deriveHasFile } from '../utils/hasFileHelpers';

// Response type for calendar endpoint
interface CalendarEpisode {
  id: number;
  seriesId: number;
  seriesTitle: string;
  seasonNumber: number;
  episodeNumber: number;
  episodeTitle: string;
  airDate: string;
  airTime?: string;
  status: EpisodeStatus;
  hasFile: boolean;
  monitored: boolean;
}

async function moveFileAcrossDevices(sourcePath: string, destinationPath: string): Promise<void> {
  try {
    await fs.rename(sourcePath, destinationPath);
  } catch (error) {
    if (!(error instanceof Error && 'code' in error && error.code === 'EXDEV')) {
      throw error;
    }
    await fs.copyFile(sourcePath, destinationPath);
    await fs.unlink(sourcePath);
  }
}

// Format date to ISO date string (YYYY-MM-DD)
function formatAirDate(date: Date | null): string {
  if (!date) return '';
  return date.toISOString().split('T')[0] ?? '';
}

// Format time to HH:mm string
function formatAirTime(date: Date | null): string | undefined {
  if (!date) return undefined;
  const hours = date.getUTCHours().toString().padStart(2, '0');
  const minutes = date.getUTCMinutes().toString().padStart(2, '0');
  return `${hours}:${minutes}`;
}

function filterSeries(
  items: any[],
  query: Record<string, unknown>,
  filterService: FilterService,
): any[] {
  const filters = parseLibraryFilters(query);
  const jump =
    typeof query.jump === 'string' && query.jump.trim().length > 0
      ? query.jump.trim().toUpperCase()
      : 'ALL';

  let filtered = applyLibraryFilters(items, filters);

  if (jump !== 'ALL') {
    filtered = filtered.filter(item => {
      const firstChar = String(item.title ?? '').trim().charAt(0).toUpperCase();
      if (jump === '#') {
        return firstChar.length > 0 && !/[A-Z]/.test(firstChar);
      }

      return firstChar === jump;
    });
  }

  const customFilterPayload =
    typeof query.customFilter === 'string' && query.customFilter.trim().length > 0
      ? query.customFilter
      : undefined;

  if (customFilterPayload) {
    try {
      const parsed = JSON.parse(customFilterPayload) as FilterConditionsGroup;
      filtered = filterService.applyToSeries(filtered, parsed);
    } catch (err) {
      console.error('[seriesRoutes] malformed customFilter payload, ignoring:', err instanceof Error ? err.message : String(err));
    }
  }

  return filtered;
}


/**
 * Upserts the seasons/episodes of a series from metadata and relinks the folder's video files by
 * SxxEyy. Shared by POST /api/series/:id/rescan and POST /api/series/:id/rematch (owner console
 * #4, 2026-12-19). Returns the number of episodes upserted, files linked and the series' episode
 * count.
 */
async function syncSeriesEpisodesFromMetadata(
  deps: ApiDependencies,
  seriesId: number,
  seriesData: { episodes: any[] },
  seriesPath: string,
): Promise<{ episodesUpdated: number; filesLinked: number; episodeCount: number }> {
  const seasonMap = new Map<number, number>();
  let episodesUpdated = 0;

  // Ensure all seasons/episodes exist with updated metadata
  for (const ep of seriesData.episodes) {
    if (!seasonMap.has(ep.seasonNumber)) {
      const season = await (deps.prisma as any).season.upsert({
        where: { seriesId_seasonNumber: { seriesId, seasonNumber: ep.seasonNumber } },
        create: { seriesId, seasonNumber: ep.seasonNumber, monitored: true },
        update: {},
      });
      seasonMap.set(ep.seasonNumber, season.id);
    }

    const rawAirDate = ep.airDateUtc ?? ep.airDate;
    await (deps.prisma as any).episode.upsert({
      where: { tvdbId: ep.tvdbId ?? ep.id },
      create: {
        seriesId,
        seasonId: seasonMap.get(ep.seasonNumber),
        tvdbId: ep.tvdbId ?? ep.id,
        seasonNumber: ep.seasonNumber,
        episodeNumber: ep.episodeNumber,
        title: ep.title ?? `Episode ${ep.episodeNumber}`,
        airDateUtc: rawAirDate ? new Date(rawAirDate) : null,
        overview: ep.overview,
        monitored: true,
      },
      update: {
        seriesId,
        title: ep.title ?? `Episode ${ep.episodeNumber}`,
        airDateUtc: rawAirDate ? new Date(rawAirDate) : null,
        overview: ep.overview,
        seasonId: seasonMap.get(ep.seasonNumber),
      },
    });
    episodesUpdated++;
  }

  // Scan the folder on disk to link files to episodes
  let filesLinked = 0;
  if (seriesPath) {
    try {
      const scanner = new ExistingLibraryScanner();
      const scanResult = await scanner.scan(seriesPath);
      const variantRepo = new SubtitleVariantRepository(deps.prisma as any);

      // Index episodes from DB by season/episode for O(1) lookup
      const dbEpisodes = await (deps.prisma as any).episode.findMany({
        where: { seriesId },
        select: { id: true, seasonNumber: true, episodeNumber: true },
      });
      const epIndex = new Map<string, number>();
      for (const e of dbEpisodes) {
        epIndex.set(`${e.seasonNumber}x${e.episodeNumber}`, e.id);
      }

      for (const folder of scanResult.folders) {
        for (const file of folder.files) {
          const parsed = file.parsedInfo;
          if (!parsed?.seasonNumber || !parsed.episodeNumbers?.length) continue;

          for (const epNum of parsed.episodeNumbers) {
            const epId = epIndex.get(`${parsed.seasonNumber}x${epNum}`);
            if (!epId) continue;

            await (deps.prisma as any).episode.update({
              where: { id: epId },
              data: { path: file.path },
            });

            await variantRepo.upsertVariant({
              mediaType: 'EPISODE',
              episodeId: epId,
              path: file.path,
              fileSize: Number(file.size),
            });

            filesLinked++;
          }
        }
      }
    } catch (err) {
      // Non-fatal: log but don't fail the rescan if the folder is unreadable
      console.warn(`[Rescan] Could not scan folder "${seriesPath}":`, err);
    }
  }

  const episodeCount = await (deps.prisma as any).episode.count({ where: { seriesId } });
  return { episodesUpdated, filesLinked, episodeCount };
}

export function registerSeriesRoutes(
  app: FastifyInstance,
  deps: ApiDependencies,
): void {
  app.get('/api/series', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          page: { type: ['number', 'string'] },
          pageSize: { type: ['number', 'string'] },
          sortBy: { type: 'string' },
          sortDir: { type: 'string' },
          status: { type: 'string' },
          monitored: { type: ['boolean', 'string'] },
          search: { type: 'string' },
          filterId: { type: ['number', 'string'] },
          customFilter: { type: 'string' },
          jump: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const prismaSeries = (deps.prisma as any).series;
    if (!prismaSeries?.findMany) {
      const setupStatus = await getSetupStatus(deps);
      if (!setupStatus.isConfigured) {
        return sendPaginatedSuccess(reply, [], {
          page: pagination.page,
          pageSize: pagination.pageSize,
          totalCount: 0,
        });
      }

      throw new ValidationError('Series data source is not configured');
    }

    const allItems = await prismaSeries.findMany({
      include: {
        qualityProfile: true,
        seasons: {
          include: {
            episodes: {
              include: {
                fileVariants: {
                  select: {
                    fileSize: true,
                  },
                },
              },
            },
          },
        },
      },
    });

    const itemsWithSize = allItems.map((series: any) => ({
      ...series,
      sizeOnDisk: (series.seasons ?? [])
        .flatMap((s: any) => s.episodes ?? [])
        .flatMap((ep: any) => ep.fileVariants ?? [])
        .reduce((sum: number, v: any) => sum + Number(v.fileSize ?? 0), 0),
    }));
    const episodeIds = itemsWithSize
      .flatMap((series: any) => series.seasons ?? [])
      .flatMap((season: any) => season.episodes ?? [])
      .map((episode: any) => episode.id);
    const playbackRows = episodeIds.length > 0 && (deps.prisma as any).playbackProgress?.findMany
      ? await (deps.prisma as any).playbackProgress.findMany({
          where: {
            mediaType: 'EPISODE',
            mediaId: { in: episodeIds },
          },
          orderBy: [
            { lastWatched: 'desc' },
            { updatedAt: 'desc' },
            { id: 'desc' },
          ],
        })
      : [];
    const playbackMap = latestPlaybackMap(playbackRows);
    const itemsWithPlayback = itemsWithSize.map((series: any) => {
      const seriesEpisodes = (series.seasons ?? []).flatMap((season: any) => season.episodes ?? []);
      const watchedEpisodes = seriesEpisodes.filter((episode: any) => playbackMap.get(episode.id)?.isWatched === true).length;
      const inProgressEpisodes = seriesEpisodes.filter((episode: any) => {
        const playback = playbackMap.get(episode.id);
        return playback && !playback.isWatched && playback.position > 0;
      }).length;

      // The TV client derives a poster's "has a file" state from these two
      // fields. They were never sent, so every series card in the grid looked
      // file-less: it carried an orange "monitored but missing" dot and, after
      // the status rework, a "Missing" label on every show (owner-visible on the
      // TV 2026-11-17 even for Archer with 140 files).
      const episodesWithFile = seriesEpisodes.filter(
        (episode: any) => (episode.fileVariants ?? []).length > 0,
      ).length;

      return {
        ...series,
        episodeCount: seriesEpisodes.length,
        episodeFileCount: episodesWithFile,
        statistics: {
          ...(series.statistics ?? {}),
          totalEpisodes: seriesEpisodes.length,
          episodeCount: seriesEpisodes.length,
          episodeFileCount: episodesWithFile,
          watchedEpisodes,
          inProgressEpisodes,
        },
      };
    });

    const filterService = new FilterService(deps.prisma as any);
    let filtered = filterSeries(itemsWithPlayback, query, filterService);

    const rawFilterId = query.filterId;
    const filterId =
      typeof rawFilterId === 'number'
        ? rawFilterId
        : typeof rawFilterId === 'string' && rawFilterId.trim().length > 0
          ? Number.parseInt(rawFilterId, 10)
          : undefined;

    if (filterId !== undefined && Number.isFinite(filterId)) {
      const storedFilter = await (deps.prisma as any).customFilter.findUnique({
        where: { id: filterId },
      });

      if (storedFilter?.type === 'series') {
        filtered = filterService.applyToSeries(filtered, storedFilter.conditions as FilterConditionsGroup);
      }
    }

    const sortField = pagination.sortBy && ['title', 'year', 'status', 'added', 'sizeOnDisk'].includes(pagination.sortBy)
      ? (pagination.sortBy === 'title' ? 'sortTitle' : pagination.sortBy)
      : 'sortTitle';
    const sortDirection = pagination.sortDir ?? 'asc';

    const sorted = sortByField(filtered, sortField, sortDirection);
    const paged = paginateArray(sorted, pagination.page, pagination.pageSize);

    return sendPaginatedSuccess(reply, paged.items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount: paged.totalCount,
    });
  });

  app.get('/api/series/root-folders', async (_request, reply) => {
    const mediaRepo = new MediaRepository(deps.prisma as any);
    const rootFolders = await mediaRepo.getDistinctSeriesRootFolders();
    return sendSuccess(reply, { rootFolders });
  });

  // Owner console #6 (2026-12-20; review #2.2): the SPA's POST /api/series/:id/refresh (declared in
  // seriesApi) had no backend route; the movie equivalent below is added the same way.
  app.post('/api/series/:id/refresh', async (request, reply) => {
    if (!deps.metadataRefreshService?.refreshSeries) {
      throw new ValidationError('Metadata refresh service is not configured');
    }
    const seriesId = parseIdParam((request.params as { id?: string }).id ?? '', 'series');
    try {
      const changed = await deps.metadataRefreshService.refreshSeries(seriesId);
      return sendSuccess(reply, { success: true, seriesId, changed });
    } catch (error) {
      if (error instanceof Error && /not found/i.test(error.message)) {
        throw new NotFoundError(`Series ${seriesId} not found`);
      }
      throw error;
    }
  });

  app.get('/api/episodes/missing', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          page: { type: ['number', 'string'] },
          pageSize: { type: ['number', 'string'] },
          sortBy: { type: 'string' },
          sortDir: { type: 'string' },
          seriesId: { type: ['number', 'string'] },
          season: { type: ['number', 'string'] },
          monitored: { type: ['boolean', 'string'] },
        },
      },
    },
  }, async (request, reply) => {
    const query = request.query as Record<string, unknown>;
    const pagination = parsePaginationParams(query);
    const prismaEpisodes = (deps.prisma as any).episode;

    if (!prismaEpisodes?.findMany) {
      const setupStatus = await getSetupStatus(deps);
      if (!setupStatus.isConfigured) {
        return sendPaginatedSuccess(reply, [], {
          page: pagination.page,
          pageSize: pagination.pageSize,
          totalCount: 0,
        });
      }

      throw new ValidationError('Episode data source is not configured');
    }

    const where: Record<string, unknown> = {
      path: null,
    };

    if (query.seriesId !== undefined) {
      const seriesId = typeof query.seriesId === 'string' ? parseInt(query.seriesId, 10) : query.seriesId;
      if (!isNaN(seriesId as number)) {
        where.seriesId = seriesId;
      }
    }

    if (query.season !== undefined) {
      const season = typeof query.season === 'string' ? parseInt(query.season, 10) : query.season;
      if (!isNaN(season as number)) {
        where.seasonNumber = season;
      }
    }

    if (query.monitored !== undefined) {
      where.monitored = query.monitored === 'true' || query.monitored === true;
    }

    const [episodes, totalCount] = await Promise.all([
      prismaEpisodes.findMany({
        where,
        include: {
          series: true,
        },
        skip: (pagination.page - 1) * pagination.pageSize,
        take: pagination.pageSize,
      }),
      prismaEpisodes.count({ where }),
    ]);

    const now = new Date();
    const items = episodes.map((episode: any) => {
      const airDate = episode.airDateUtc ? new Date(episode.airDateUtc) : null;
      const isUnaired = airDate !== null && airDate > now;

      return {
        id: episode.id,
        seriesId: episode.seriesId,
        seriesTitle: episode.series?.title ?? 'Unknown Series',
        seasonNumber: episode.seasonNumber,
        episodeNumber: episode.episodeNumber,
        episodeTitle: episode.title ?? `Episode ${episode.episodeNumber}`,
        airDate: airDate?.toISOString() ?? null,
        status: isUnaired ? 'unaired' as const : 'missing' as const,
        monitored: episode.monitored,
      };
    });

    const sortField = pagination.sortBy && ['airDate', 'seriesTitle', 'episodeNumber'].includes(pagination.sortBy)
      ? pagination.sortBy
      : 'airDate';
    const sortDirection = pagination.sortDir ?? 'desc';

    const sorted = sortByField(items, sortField, sortDirection);

    return sendPaginatedSuccess(reply, sorted, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount,
    });
  });

  /** TMDB "similar" titles with library availability (owner request 2026-11-28). */
  app.get('/api/series/:id/similar', async (request, reply) => {
    const id = parseIdParam((request.params as { id: string }).id, 'series');
    const service = deps.similarTitlesService;
    if (!service?.similarSeries) {
      throw new ValidationError('Similar-titles service is not configured');
    }
    const limit = Math.max(1, Math.min(20, Number((request.query as { limit?: string })?.limit ?? 12) || 12));
    return sendSuccess(reply, { id, items: await service.similarSeries(id, limit) });
  });

  /**
   * Owner request 2026-11-28: a season context menu that requests the missing parts. Monitoring a
   * season is the same action the season router performs, followed by a search hand-off; the
   * wanted-search run does the grabbing and reports the outcome honestly.
   */
  const requestSeasons = async (
    seriesId: number,
    seasonNumbers: number[],
  ): Promise<{ requested: number[]; seasonsMonitored: number; episodesMonitored: number; searched: boolean }> => {
    const prisma = deps.prisma as any;
    const series = await prisma.series?.findUnique({
      where: { id: seriesId },
      select: { id: true, seasons: { select: { seasonNumber: true } } },
    });
    if (!series) {
      throw new NotFoundError(`Series ${seriesId} not found`);
    }
    const available = new Set<number>((series.seasons ?? []).map((season: { seasonNumber: number }) => season.seasonNumber));
    const targets = seasonNumbers.filter((seasonNumber) => available.has(seasonNumber));
    if (targets.length === 0) {
      throw new NotFoundError(`Series ${seriesId} has no season ${seasonNumbers.join(', ')}`);
    }
    const seasonsMonitored = Number(
      (await prisma.season?.updateMany({
        where: { seriesId, seasonNumber: { in: targets } },
        data: { monitored: true },
      }))?.count ?? targets.length,
    );
    const episodesMonitored = Number(
      (await prisma.episode?.updateMany({
        where: { seriesId, seasonNumber: { in: targets } },
        data: { monitored: true },
      }))?.count ?? 0,
    );
    const search = deps.wantedSearchService?.autoSearchSeries;
    if (search) void search(seriesId).catch(() => undefined);
    return { requested: targets, seasonsMonitored, episodesMonitored, searched: Boolean(search) };
  };

  app.post('/api/series/:id/seasons/:seasonNumber/request', async (request, reply) => {
    const seriesId = parseIdParam((request.params as { id: string }).id, 'series');
    const seasonNumber = Number.parseInt(String((request.params as { seasonNumber?: string }).seasonNumber ?? ''), 10);
    if (!Number.isInteger(seasonNumber) || seasonNumber < 0) {
      throw new ValidationError('seasonNumber must be a non-negative integer');
    }
    const result = await requestSeasons(seriesId, [seasonNumber]);
    return sendSuccess(reply, { seriesId, ...result });
  });

  app.post('/api/series/:id/request-missing-seasons', async (request, reply) => {
    const seriesId = parseIdParam((request.params as { id: string }).id, 'series');
    const body = (request.body ?? {}) as { seasonNumbers?: unknown };
    const requested = Array.isArray(body.seasonNumbers)
      ? body.seasonNumbers.map((value) => Number(value)).filter((value) => Number.isInteger(value) && value >= 0)
      : undefined;
    const prisma = deps.prisma as any;
    const series = await prisma.series?.findUnique({
      where: { id: seriesId },
      select: { id: true, seasons: { select: { seasonNumber: true } } },
    });
    if (!series) {
      throw new NotFoundError(`Series ${seriesId} not found`);
    }
    const all = (series.seasons ?? []).map((season: { seasonNumber: number }) => season.seasonNumber);
    const targets = requested && requested.length > 0 ? requested : all;
    if (targets.length === 0) {
      throw new ValidationError('Series has no seasons to request');
    }
    const result = await requestSeasons(seriesId, targets);
    return sendSuccess(reply, { seriesId, ...result });
  });

  app.get('/api/series/:id', {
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
    const id = parseIdParam((request.params as { id: string }).id, 'series');
    const prismaSeries = (deps.prisma as any).series;

    const record = await prismaSeries.findUnique({
      where: { id },
      include: {
        seasons: {
          include: {
            episodes: {
              include: {
                // Episode subtitle tracks are fetched in the same batched
                // include as the file sizes, so the per-episode
                // `subtitleAvailability` badge costs no extra query per episode.
                fileVariants: {
                  select: {
                    fileSize: true,
                    subtitleTracks: { select: { languageCode: true } },
                  },
                },
              },
            },
          },
        },
        qualityProfile: true,
      },
    });

    if (!record) {
      return sendSuccess(reply, assertFound(record, `Series ${id} not found`));
    }

    let totalEpisodes = 0;
    let episodesOnDisk = 0;
    let episodesMissing = 0;
    let episodesDownloading = 0;

    const downloadingEpisodes = new Set<string>();
    if (deps.torrentManager) {
      try {
        const activeTorrents = await deps.torrentManager.getActiveTorrents();
        if (activeTorrents.length > 0) {
          const seriesTitleLower = record.title.toLowerCase().replace(/\s/g, '');
          const seriesCleanTitleLower = record.cleanTitle ? record.cleanTitle.toLowerCase() : '';

          for (const torrent of activeTorrents) {
            const parsed = await releaseParser.parse(torrent.name);
            if (parsed && parsed.title) {
              const parsedTitleLower = parsed.title.toLowerCase().replace(/\s/g, '');
              if (parsedTitleLower === seriesTitleLower || (seriesCleanTitleLower && parsedTitleLower === seriesCleanTitleLower)) {
                if (parsed.seasonNumber !== undefined && parsed.episodeNumbers && parsed.episodeNumbers.length > 0) {
                  for (const epNum of parsed.episodeNumbers) {
                    downloadingEpisodes.add(`${parsed.seasonNumber}-${epNum}`);
                  }
                }
              }
            }
          }
        }
      } catch (err) {
        console.error('Failed to get downloading torrents for stats:', err);
      }
    }

    const episodeIds = (record.seasons ?? [])
      .flatMap((season: any) => season.episodes ?? [])
      .map((episode: any) => episode.id);
    const playbackRows = episodeIds.length > 0 && (deps.prisma as any).playbackProgress?.findMany
      ? await (deps.prisma as any).playbackProgress.findMany({
          where: {
            mediaType: 'EPISODE',
            mediaId: { in: episodeIds },
          },
          orderBy: [
            { lastWatched: 'desc' },
            { updatedAt: 'desc' },
            { id: 'desc' },
          ],
        })
      : [];
    const playbackMap = latestPlaybackMap(playbackRows);

    // deriveHasFile probes the filesystem, so resolve every episode flag
    // before the synchronous season aggregation below.
    const allEpisodes = (record.seasons || []).flatMap((season: any) => season.episodes || []);
    const hasFileByEpisodeId = new Map<number, boolean>();
    await Promise.all(allEpisodes.map(async (episode: any) => {
      hasFileByEpisodeId.set(
        episode.id,
        await deriveHasFile({
          fileVariants: episode.fileVariants,
          path: episode.path,
        }),
      );
    }));

    const thumbnailService = deps.episodeThumbnailService ?? new EpisodeThumbnailService(deps.prisma as any);
    const episodesWithThumbs = new Set<number>();
    await Promise.all(allEpisodes.map(async (episode: any) => {
      if (!hasFileByEpisodeId.get(episode.id)) return;
      if (await thumbnailService.hasThumbnail(episode.id)) episodesWithThumbs.add(episode.id);
    }));

    const augmentedSeasons = (record.seasons || []).map((season: any) => {
      let seasonTotal = 0;
      let seasonOnDisk = 0;
      let seasonMissing = 0;
      let seasonDownloading = 0;
      let seasonWatched = 0;
      let seasonInProgress = 0;

      const augmentedEpisodes = (season.episodes || []).map((episode: any) => {
        const { fileVariants: _fv, ...episodeData } = episode;
        const hasFile = hasFileByEpisodeId.get(episode.id) ?? false;
        const isDownloading = downloadingEpisodes.has(`${episode.seasonNumber}-${episode.episodeNumber}`);
        const playback = playbackMap.get(episode.id);

        // Only count monitored episodes or ones that are available/downloading
        if (episode.monitored || hasFile || isDownloading) {
          seasonTotal++;
          if (hasFile) {
            seasonOnDisk++;
          } else if (isDownloading) {
            seasonDownloading++;
          } else if (episode.monitored) {
            // Unreleased episodes shouldn't necessarily be counted as missing if airdate is in future,
            // but for simple UI we can keep it as 'missing' or check airdate.
            // For now, if it's monitored and not on disk and not downloading, it's missing.
            seasonMissing++;
          }
        }
        if (playback?.isWatched) {
          seasonWatched++;
        } else if (playback && playback.position > 0) {
          seasonInProgress++;
        }

        return {
          ...episodeData,
          hasFile,
          isDownloading,
          playbackState: serializePlaybackState(playback),
          // Server-side subtitle truth for the per-episode badge (FR-5). The
          // tracks were loaded with this episode's variants above, so the answer
          // is per-item without an N+1 query.
          subtitleAvailability: subtitleAvailabilityForVariants(episode.fileVariants),
          // Locally generated still (EpisodeThumbnailService). The client
          // requests it lazily and keeps its placeholder on 404, so this is
          // safe to expose before the cache is warm.
          // Only advertise a still that exists: the client then renders no empty
          // box while the cache is still warming.
          thumbUrl: episodesWithThumbs.has(episode.id)
            ? `/api/episodes/${episode.id}/thumbnail`
            : null,
        };
      });

      totalEpisodes += seasonTotal;
      episodesOnDisk += seasonOnDisk;
      episodesMissing += seasonMissing;
      episodesDownloading += seasonDownloading;
      const watchedEpisodes = seasonWatched;
      const inProgressEpisodes = seasonInProgress;

      return {
        ...season,
        episodes: augmentedEpisodes,
        statistics: {
          totalEpisodes: seasonTotal,
          episodesOnDisk: seasonOnDisk,
          episodesMissing: seasonMissing,
          episodesDownloading: seasonDownloading,
          watchedEpisodes,
          inProgressEpisodes,
        }
      };
    });

    const sizeOnDisk = (record.seasons ?? [])
      .flatMap((s: any) => s.episodes ?? [])
      .flatMap((ep: any) => ep.fileVariants ?? [])
      .reduce((sum: number, v: any) => sum + Number(v.fileSize ?? 0), 0);

    // Series-level roll-up for the detail-header badge: true when at least one
    // episode on disk carries that language. Episode tiles use their own
    // per-episode value; this answers "does this series have any zh/en subs".
    const seriesSubtitleAvailability = subtitleAvailabilityForVariants(
      allEpisodes.flatMap((episode: any) => episode.fileVariants ?? []),
    );

    const augmentedRecord = {
      ...record,
      seasons: augmentedSeasons,
      sizeOnDisk,
      subtitleAvailability: seriesSubtitleAvailability,
      statistics: {
        totalEpisodes,
        episodesOnDisk,
        episodesMissing,
        episodesDownloading,
        watchedEpisodes: augmentedSeasons.reduce((sum: number, season: any) => sum + Number(season.statistics?.watchedEpisodes ?? 0), 0),
        inProgressEpisodes: augmentedSeasons.reduce((sum: number, season: any) => sum + Number(season.statistics?.inProgressEpisodes ?? 0), 0),
      }
    };

    return sendSuccess(reply, augmentedRecord);
  });

  app.post('/api/series/:id/search', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: 'string' },
        },
      },
      body: {
        type: 'object',
        properties: {
          query: { type: 'string' },
          seasonNumber: { type: 'number', minimum: 1 },
          episodeNumber: { type: 'number', minimum: 1 },
          episodeId: { type: 'number', minimum: 1 },
          qualityProfileId: { type: 'number', minimum: 1 },
        },
      },
      querystring: {
        type: 'object',
        properties: {
          page: { type: 'number', minimum: 1 },
          pageSize: { type: 'number', minimum: 1, maximum: 100 },
          sortBy: { type: 'string' },
          sortDir: { type: 'string', enum: ['asc', 'desc'] },
        },
      },
    },
  }, async (request, reply) => {
    if (!deps.searchAggregationService?.searchAllIndexers && !deps.mediaSearchService?.searchAllIndexers) {
      throw new ValidationError('Search aggregation service is not configured');
    }

    const id = parseIdParam((request.params as { id: string }).id, 'series');
    const body = (request.body ?? {}) as {
      query?: string;
      seasonNumber?: number;
      episodeNumber?: number;
      episodeId?: number;
      qualityProfileId?: number;
    };
    const pagination = parsePaginationParams(request.query as Record<string, unknown>);

    const prisma = deps.prisma as any;
    if (!prisma.series?.findUnique || !prisma.episode?.findUnique) {
      throw new ValidationError('Series search data source is not configured');
    }
    const series = await prisma.series.findUnique({
      where: { id },
      select: {
        id: true,
        title: true,
        tvdbId: true,
        qualityProfileId: true,
      },
    });
    if (!series) {
      throw new ValidationError(`Series ${id} not found`);
    }

    let seasonNumber = body.seasonNumber;
    let episodeNumber = body.episodeNumber;

    if ((seasonNumber === undefined || episodeNumber === undefined) && typeof body.episodeId === 'number') {
      const episode = await prisma.episode.findUnique({
        where: { id: body.episodeId },
        select: {
          id: true,
          seriesId: true,
          seasonNumber: true,
          episodeNumber: true,
        },
      });

      if (!episode || episode.seriesId !== id) {
        throw new ValidationError(`Episode ${body.episodeId} not found for series ${id}`);
      }

      if (seasonNumber === undefined) {
        seasonNumber = episode.seasonNumber;
      }

      if (episodeNumber === undefined) {
        episodeNumber = episode.episodeNumber;
      }
    }

    // Strip disambiguation year suffix (e.g. "Archer (2009)" → "Archer")
    // before passing to indexers — parenthesised years confuse indexer text search.
    const searchTitle = series.title.replace(/\s*\(\d{4}\)\s*$/, '').trim();
    const searchParams: SearchParams = {
      type: 'tvsearch',
      query: body.query ?? searchTitle,
      title: searchTitle,
      qualityProfileId: body.qualityProfileId ?? series.qualityProfileId ?? undefined,
    };

    if (typeof series.tvdbId === 'number') {
      searchParams.tvdbId = series.tvdbId;
    }
    if (seasonNumber !== undefined) {
      searchParams.season = seasonNumber;
    }
    if (episodeNumber !== undefined) {
      searchParams.episode = episodeNumber;
    }

    const result = deps.searchAggregationService?.searchAllIndexers 
      ? await deps.searchAggregationService.searchAllIndexers(searchParams)
      : await deps.mediaSearchService!.searchAllIndexers(searchParams);
    const { items, totalCount } = paginateArray(
      result.releases,
      pagination.page,
      pagination.pageSize,
    );

    return sendPaginatedSuccess(reply, items, {
      page: pagination.page,
      pageSize: pagination.pageSize,
      totalCount,
    });
  });

  app.patch('/api/series/:id/monitored', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: 'string' },
        },
      },
      body: {
        type: 'object',
        required: ['monitored'],
        properties: {
          monitored: { type: 'boolean' },
        },
      },
    },
  }, async (request, reply) => {
    const id = parseIdParam((request.params as { id: string }).id, 'series');
    const body = request.body as { monitored: boolean };

    const updated = deps.mediaService?.setMonitored
      ? await deps.mediaService.setMonitored(id, body.monitored, 'TV')
      : await (deps.prisma as any).series.update({
        where: { id },
        data: {
          monitored: body.monitored,
        },
      });

    return sendSuccess(reply, updated);
  });

  app.patch('/api/episodes/:id', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: 'string' },
        },
      },
      body: {
        type: 'object',
        required: ['monitored'],
        properties: {
          monitored: { type: 'boolean' },
        },
      },
    },
  }, async (request, reply) => {
    const id = parseIdParam((request.params as { id: string }).id, 'episode');
    const body = request.body as { monitored: boolean };

    const updated = deps.mediaService?.setEpisodeMonitored
      ? await deps.mediaService.setEpisodeMonitored(id, body.monitored)
      : await (deps.prisma as any).episode.update({
        where: { id },
        data: { monitored: body.monitored },
      });

    return sendSuccess(reply, updated);
  });

  /**
   * POST /api/series/:id/episodes/reindex-by-filename
   *
   * Repairs episode metadata that was imported in broadcast order while the files
   * are in production/canonical order (Firefly, owner report 2026-11-17). The
   * library already holds every correct title + synopsis; they are on the wrong
   * episode numbers, and the release filename carries the canonical title, so the
   * permutation is derived from the files. `{ dryRun: true }` returns the plan
   * without writing.
   */
  app.post('/api/series/:id/episodes/reindex-by-filename', async (request, reply) => {
    const seriesId = parseIdParam((request.params as { id: string }).id, 'series');
    const body = (request.body as { dryRun?: boolean } | undefined) ?? {};
    const prisma = deps.prisma as any;

    const episodes = await prisma.episode.findMany({
      where: { seriesId, seasonNumber: { gt: 0 } },
      select: {
        id: true,
        episodeNumber: true,
        title: true,
        overview: true,
        airDateUtc: true,
        path: true,
      },
      orderBy: { episodeNumber: 'asc' },
    });
    if (episodes.length === 0) {
      return reply.code(404).send({ ok: false, error: 'Series has no numbered episodes' });
    }

    const variants = await prisma.mediaFileVariant.findMany({
      where: { episodeId: { in: episodes.map((episode: { id: number }) => episode.id) } },
      select: { episodeId: true, path: true },
    });
    const pathByEpisode = new Map<number, string>();
    for (const variant of variants as Array<{ episodeId: number | null; path: string | null }>) {
      if (variant.episodeId != null && variant.path && !pathByEpisode.has(variant.episodeId)) {
        pathByEpisode.set(variant.episodeId, variant.path);
      }
    }
    for (const episode of episodes as Array<{ id: number; path: string | null }>) {
      if (
        !pathByEpisode.has(episode.id) &&
        typeof episode.path === 'string' &&
        /\.(mkv|mp4|avi|m4v|mov|webm)$/i.test(episode.path)
      ) {
        pathByEpisode.set(episode.id, episode.path);
      }
    }

    const rows: ReorderRow[] = (episodes as Array<{
      id: number;
      episodeNumber: number;
      title: string;
      overview: string | null;
      airDateUtc: number | null;
    }>).map(episode => ({
      id: episode.id,
      episodeNumber: episode.episodeNumber,
      title: episode.title,
      overview: episode.overview,
      airDateUtc: episode.airDateUtc,
      filePath: pathByEpisode.get(episode.id) ?? null,
    }));

    const changes = planEpisodeReorder(rows);
    let applied = 0;
    if (!body.dryRun) {
      for (const change of changes) {
        const row = rows.find(candidate => candidate.id === change.episodeId);
        if (!row) continue;
        const target = metadataForRow(row, rows);
        if (!target) continue;
        await prisma.episode.update({
          where: { id: change.episodeId },
          data: {
            title: target.title,
            overview: target.overview,
            airDateUtc: target.airDateUtc,
          },
        });
        applied += 1;
      }
    }

    return sendSuccess(reply, {
      seriesId,
      dryRun: body.dryRun === true,
      planned: changes.length,
      applied,
      changes,
    });
  });

  app.delete('/api/series/:id', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: 'string' },
        },
      },
      querystring: {
        type: 'object',
        properties: {
          deleteFiles: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const id = parseIdParam((request.params as { id: string }).id, 'series');
    // deleteFiles can arrive as a query param (preferred for DELETE) or body fallback
    const query = request.query as Record<string, string | undefined>;
    const body = (request.body ?? {}) as Record<string, unknown>;
    const deleteFiles = query.deleteFiles === 'true' || body.deleteFiles === true;

    await assertNoAssociatedTorrents(deps.prisma, 'series', id);

    if (deps.mediaService?.deleteMedia) {
      await deps.mediaService.deleteMedia(id, 'TV', deleteFiles);
    } else {
      await (deps.prisma as any).series.delete({ where: { id } });
    }

    return sendSuccess(reply, {
      deleted: true,
      id,
    });
  });

  // =====================
  // Rescan / Refresh
  // =====================

  /**
   * POST /api/series/:id/rescan
   * Re-fetches episode metadata from the provider, upserts missing seasons/episodes,
   * and scans the series folder on disk to link existing files to episodes.
   * Accepts an optional { folderPath } body to override the stored series path.
   */
  app.post('/api/series/:id/rescan', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: { id: { type: 'string' } },
      },
    },
  }, async (request, reply) => {
    const id = parseIdParam((request.params as { id: string }).id, 'series');
    const body = (request.body as { folderPath?: string } | undefined) ?? {};

    const series = await (deps.prisma as any).series.findUnique({
      where: { id },
      select: { id: true, tvdbId: true, title: true, path: true },
    });
    assertFound(series, `Series ${id} not found`);

    if (!deps.metadataProvider?.getSeriesDetails) {
      throw new ValidationError('Metadata provider is not configured');
    }

    // If a new folder path was provided, update it in the DB
    const seriesPath: string = body.folderPath ?? series.path ?? '';
    if (body.folderPath && body.folderPath !== series.path) {
      // FR-5.2: reject path-traversal payloads before they touch the DB.
      // The configured root folders come from AppSettings; if no root
      // folders are configured we accept the path as-is (existing
      // single-folder deployments still work).
      const settingsService = deps.settingsService;
      if (settingsService) {
        const settings = await settingsService.get();
        const rootFolders = [
          settings.mediaManagement?.movieRootFolder,
          settings.mediaManagement?.tvRootFolder,
        ].filter((p): p is string => Boolean(p));
        if (rootFolders.length > 0 && !isPathWithinRoots(body.folderPath, rootFolders)) {
          throw new ValidationError('folderPath must be inside a configured root folder');
        }
      }
      await (deps.prisma as any).series.update({
        where: { id },
        data: { path: body.folderPath },
      });
    }

    const seriesData = await deps.metadataProvider.getSeriesDetails(series.tvdbId);
    const sync = await syncSeriesEpisodesFromMetadata(deps, id, seriesData, seriesPath);

    return sendSuccess(reply, {
      rescanned: true,
      id,
      episodeCount: sync.episodeCount,
      filesLinked: sync.filesLinked,
    });
  });

  // =====================
  // Bulk Update Routes
  // =====================

  // Bulk update multiple series
  app.put('/api/series/bulk', {
    schema: {
      body: {
        type: 'object',
        required: ['seriesIds', 'changes'],
        properties: {
          seriesIds: {
            type: 'array',
            items: { type: 'number' },
            minItems: 1,
          },
          changes: {
            type: 'object',
            properties: {
              qualityProfileId: { type: 'number' },
              monitored: { type: 'boolean' },
              rootFolderPath: { type: 'string' },
              seasonFolder: { type: 'boolean' },
              addTags: {
                type: 'array',
                items: { type: 'string' },
              },
              removeTags: {
                type: 'array',
                items: { type: 'string' },
              },
            },
          },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as {
      seriesIds: number[];
      changes: BulkSeriesChanges;
    };

    const mediaRepo = new MediaRepository(deps.prisma as any);
    const result = await mediaRepo.bulkUpdateSeries(body.seriesIds, body.changes);

    return sendSuccess(reply, result);
  });

  // =====================
  // Monitoring Routes (Season Pass)
  // =====================

  /**
   * PUT /api/series/:id/monitoring
   * Apply a monitoring strategy to all episodes of a series.
   *
   * Body: { monitoringType: 'all' | 'none' | 'firstSeason' | 'lastSeason' | 'latestSeason' | 'pilotOnly' | 'monitored' | 'existing' }
   *
   * Response: { updatedEpisodes: number, totalEpisodes: number, seriesId: number }
   */
  app.put('/api/series/:id/monitoring', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: {
          id: { type: 'string' },
        },
      },
      body: {
        type: 'object',
        required: ['monitoringType'],
        properties: {
          monitoringType: {
            type: 'string',
            enum: ['all', 'none', 'firstSeason', 'lastSeason', 'latestSeason', 'pilotOnly', 'monitored', 'existing'],
          },
        },
      },
    },
  }, async (request, reply) => {
    const id = parseIdParam((request.params as { id: string }).id, 'series');
    const body = request.body as { monitoringType: MonitoringType };

    const monitoringService = new SeriesMonitoringService(deps.prisma as any);
    const result = await monitoringService.applyMonitoringStrategy(id, body.monitoringType);

    return sendSuccess(reply, result);
  });

  /**
   * PUT /api/series/bulk/monitoring
   * Apply a monitoring strategy to multiple series at once.
   *
   * Body: { seriesIds: number[], monitoringType: MonitoringType }
   *
   * Response: { results: Array<{ seriesId: number, updatedEpisodes: number, totalEpisodes: number }> }
   */
  app.put('/api/series/bulk/monitoring', {
    schema: {
      body: {
        type: 'object',
        required: ['seriesIds', 'monitoringType'],
        properties: {
          seriesIds: {
            type: 'array',
            items: { type: 'number' },
            minItems: 1,
          },
          monitoringType: {
            type: 'string',
            enum: ['all', 'none', 'firstSeason', 'lastSeason', 'latestSeason', 'pilotOnly', 'monitored', 'existing'],
          },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as {
      seriesIds: number[];
      monitoringType: MonitoringType;
    };

    const monitoringService = new SeriesMonitoringService(deps.prisma as any);
    const results = await Promise.all(
      body.seriesIds.map(seriesId =>
        monitoringService.applyMonitoringStrategy(seriesId, body.monitoringType),
      ),
    );

    return sendSuccess(reply, { results });
  });

  /**
   * PATCH /api/series/:seriesId/seasons/:seasonNumber/monitoring
   * Toggle monitoring for all episodes in a specific season.
   *
   * Body: { monitored: boolean }
   *
   * Response: { updatedEpisodes: number }
   */
  app.patch('/api/series/:seriesId/seasons/:seasonNumber/monitoring', {
    schema: {
      params: {
        type: 'object',
        required: ['seriesId', 'seasonNumber'],
        properties: {
          seriesId: { type: 'string' },
          seasonNumber: { type: 'string' },
        },
      },
      body: {
        type: 'object',
        required: ['monitored'],
        properties: {
          monitored: { type: 'boolean' },
        },
      },
    },
  }, async (request, reply) => {
    const seriesId = parseIdParam((request.params as { seriesId: string; seasonNumber: string }).seriesId, 'series');
    const seasonNumber = Number.parseInt((request.params as { seriesId: string; seasonNumber: string }).seasonNumber, 10);
    const body = request.body as { monitored: boolean };

    if (Number.isNaN(seasonNumber)) {
      throw new ValidationError('Invalid season number');
    }

    const [episodeResult] = await Promise.all([
      (deps.prisma as any).episode.updateMany({
        where: { seriesId, seasonNumber },
        data: { monitored: body.monitored },
      }),
      (deps.prisma as any).season.updateMany({
        where: { seriesId, seasonNumber },
        data: { monitored: body.monitored },
      }),
    ]);

    return sendSuccess(reply, { monitored: body.monitored, updatedEpisodes: episodeResult.count });
  });

  // =====================
  // Organize/Rename Routes
  // =====================

  // Preview rename for selected series
  app.post('/api/series/organize/preview', {
    schema: {
      body: {
        type: 'object',
        required: ['seriesIds'],
        properties: {
          seriesIds: {
            type: 'array',
            items: { type: 'number' },
          },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as { seriesIds: number[] };

    const organizeService = new SeriesOrganizeService(
      deps.prisma as DatabaseClient,
      DEFAULT_SERIES_MANAGEMENT_SETTINGS
    );

    const previews = await organizeService.previewRename(body.seriesIds);

    return sendSuccess(reply, { previews });
  });

  // Apply rename for selected series
  app.put('/api/series/organize/apply', {
    schema: {
      body: {
        type: 'object',
        required: ['seriesIds'],
        properties: {
          seriesIds: {
            type: 'array',
            items: { type: 'number' },
          },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as { seriesIds: number[] };

    const organizeService = new SeriesOrganizeService(
      deps.prisma as DatabaseClient,
      DEFAULT_SERIES_MANAGEMENT_SETTINGS
    );

    const result = await organizeService.applyRename(body.seriesIds);

    return sendSuccess(reply, result);
  });

  // =====================
  // Episode Import Routes
  // =====================

  // Scan a directory for episode files
  app.post('/api/series/import/scan', {
    schema: {
      body: {
        type: 'object',
        required: ['path'],
        properties: {
          path: { type: 'string' },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as { path: string };

    // FR-5.3: path-traversal guard. Reject ../../etc/passwd and absolute
    // outside-root paths before we touch the filesystem.
    const settingsService = deps.settingsService;
    if (settingsService) {
      const settings = await settingsService.get();
      const rootFolders = [
        settings.mediaManagement?.movieRootFolder,
        settings.mediaManagement?.tvRootFolder,
      ].filter((p): p is string => Boolean(p));
      if (rootFolders.length > 0 && !isPathWithinRoots(body.path, rootFolders)) {
        throw new ValidationError('path must be inside a configured root folder');
      }
    }

    // Validate path exists
    try {
      const stat = await fs.stat(body.path);
      if (!stat.isDirectory()) {
        throw new ValidationError('Path is not a directory');
      }
    } catch (error) {
      if (error instanceof ValidationError) throw error;
      throw new ValidationError('Path does not exist or is not accessible');
    }

    const parsingService = new FilenameParsingService(deps.prisma as DatabaseClient);
    const files = await parsingService.scanAndMatchEpisodes(body.path);

    return sendSuccess(reply, { files });
  });

  // Apply import for selected files
  app.post('/api/series/import/apply', {
    schema: {
      body: {
        type: 'object',
        required: ['files'],
        properties: {
          files: {
            type: 'array',
            items: {
              type: 'object',
              required: ['path', 'seriesId', 'seasonId', 'episodeId'],
              properties: {
                path: { type: 'string' },
                seriesId: { type: 'number' },
                seasonId: { type: 'number' },
                episodeId: { type: 'number' },
                quality: { type: 'string' },
                language: { type: 'string' },
              },
            },
          },
        },
      },
    },
  }, async (request, reply) => {
    const body = request.body as {
      files: Array<{
        path: string;
        seriesId: number;
        seasonId: number;
        episodeId: number;
        quality?: string;
        language?: string;
      }>;
    };

    let imported = 0;
    let failed = 0;
    const errors: Array<{ path: string; error: string }> = [];

    for (const file of body.files) {
      try {
        // Get the episode and series to find the root path
        const series = await (deps.prisma as any).series.findUnique({
          where: { id: file.seriesId },
        });

        const episode = await (deps.prisma as any).episode.findUnique({
          where: { id: file.episodeId },
        });

        if (!series || !series.path || !episode) {
          failed++;
          errors.push({ path: file.path, error: 'Series or episode not found or series has no path' });
          continue;
        }

        // Build destination path
        const extension = path.extname(file.path);
        const seriesFolderName = series.title;
        const seasonFolderName = `Season ${String(episode.seasonNumber).padStart(2, '0')}`;
        const episodeFilename = `${series.title} - S${String(episode.seasonNumber).padStart(2, '0')}E${String(episode.episodeNumber).padStart(2, '0')}${extension}`;
        const destDir = safePath(series.path, seriesFolderName, seasonFolderName);
        const destPath = safePath(destDir, episodeFilename);

        // Ensure destination directory exists
        await fs.mkdir(destDir, { recursive: true });

        await moveFileAcrossDevices(file.path, destPath);

        // Get file size
        const stat = await fs.stat(destPath);

        await (deps.prisma as any).episode.update({
          where: { id: episode.id },
          data: { path: destPath },
        });

        const variantInput = {
          mediaType: 'EPISODE' as const,
          episodeId: episode.id,
          path: destPath,
          fileSize: Number(stat.size),
          ...(file.quality ? { quality: file.quality } : {}),
        };
        const variantRepo = new SubtitleVariantRepository(deps.prisma as DatabaseClient);
        await variantRepo.upsertVariant(variantInput);
        await deps.variantInventoryIndexer?.indexEpisodeVariant(episode.id, {
          path: destPath,
          fileSize: Number(stat.size),
          ...(file.quality ? { quality: file.quality } : {}),
        });

        imported++;
      } catch (error) {
        failed++;
        errors.push({
          path: file.path,
          error: error instanceof Error ? error.message : 'Unknown error',
        });
      }
    }

    return sendSuccess(reply, { imported, failed, errors });
  });

  // --- Owner console #4 (2026-12-19): re-link a wrong metadata match to the right TVDB id.
  // Episodes that the new show does not have are removed (their variants cascade) and the folder
  // scan re-links the files to the new episodes by SxxEyy.
  app.post('/api/series/:id/rematch', {
    schema: {
      params: {
        type: 'object',
        required: ['id'],
        properties: { id: { type: 'string' } },
      },
      body: {
        type: 'object',
        properties: {
          tvdbId: { type: 'number', minimum: 1 },
          tmdbId: { type: 'number', minimum: 1 },
        },
      },
    },
  }, async (request, reply) => {
    const id = parseIdParam((request.params as { id: string }).id, 'series');
    const body = (request.body ?? {}) as { tvdbId?: number; tmdbId?: number };
    const series = await (deps.prisma as any).series.findUnique({
      where: { id },
      select: { id: true, tvdbId: true, tmdbId: true, title: true, path: true },
    });
    assertFound(series, `Series ${id} not found`);

    const targetTvdbId = typeof body.tvdbId === 'number' ? body.tvdbId : series.tvdbId;
    if (!targetTvdbId || !Number.isInteger(targetTvdbId) || targetTvdbId < 1) {
      throw new ValidationError('tvdbId is required to rematch a series');
    }
    if (!deps.metadataProvider?.getSeriesDetails) {
      throw new ValidationError('Metadata provider is not configured');
    }

    const seriesData = await deps.metadataProvider.getSeriesDetails(targetTvdbId);
    const details = seriesData.series as any;
    const images = Array.isArray(details.images) ? details.images as Array<{ coverType?: string; url?: string }> : [];
    const poster = images.find(image => String(image.coverType ?? '').toLowerCase() === 'poster');
    const backdrop = images.find(image =>
      ['backdrop', 'fanart', 'background'].includes(String(image.coverType ?? '').toLowerCase()));

    const patch: Record<string, unknown> = { tvdbId: targetTvdbId };
    if (typeof body.tmdbId === 'number' && body.tmdbId > 0) patch.tmdbId = body.tmdbId;
    if (details.title) patch.title = details.title;
    if (details.year !== undefined && details.year !== null) patch.year = details.year;
    if (details.overview !== undefined) patch.overview = details.overview;
    if (details.network) patch.network = details.network;
    if (poster?.url) patch.posterUrl = poster.url;
    if (backdrop?.url) patch.backdropUrl = backdrop.url;

    await (deps.prisma as any).series.update({ where: { id }, data: patch });

    // Remove episodes the new show does not have (MediaFileVariant cascades from Episode), so the
    // old wrong match's episodes do not linger next to the corrected ones.
    const newEpisodeIds = new Set<number>(
      (seriesData.episodes ?? []).map((ep: any) => ep.tvdbId ?? ep.id),
    );
    const oldEpisodes: Array<{ id: number; tvdbId: number | null }> =
      (await (deps.prisma as any).episode.findMany({
        where: { seriesId: id },
        select: { id: true, tvdbId: true },
      })) ?? [];
    const staleIds = oldEpisodes
      .filter(ep => !newEpisodeIds.has(ep.tvdbId ?? -1))
      .map(ep => ep.id);
    if (staleIds.length > 0) {
      await (deps.prisma as any).episode.deleteMany({ where: { id: { in: staleIds } } });
    }

    const sync = await syncSeriesEpisodesFromMetadata(deps, id, seriesData, series.path ?? '');

    return sendSuccess(reply, {
      id,
      title: details.title ?? series.title,
      tvdbId: targetTvdbId,
      tmdbId: (patch.tmdbId as number | undefined) ?? series.tmdbId ?? null,
      episodesUpdated: sync.episodesUpdated,
      episodesRemoved: staleIds.length,
      filesLinked: sync.filesLinked,
    });
  });
}
