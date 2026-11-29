import { z } from 'zod';
import { ApiHttpClient } from './httpClient';
import { routeMap } from './routeMap';
import type { SubtitleUploadInput as SharedSubtitleUploadInput } from '@server/contracts/subtitle';

const subtitleTrackSchema = z.object({
  id: z.number(),
  languageCode: z.string(),
  isForced: z.boolean(),
  isHi: z.boolean(),
  path: z.string(),
  provider: z.string(),
});

const subtitleVariantSchema = z.object({
  variantId: z.number(),
  path: z.string(),
  fileSize: z.number().optional(),
  subtitleTracks: z.array(subtitleTrackSchema).optional(),
  missingSubtitles: z.array(z.union([
    z.string(),
    z.object({
      languageCode: z.string(),
      isForced: z.boolean(),
      isHi: z.boolean(),
    }),
  ])).optional(),
}).passthrough();

const manualSearchCandidateSchema = z.object({
  languageCode: z.string(),
  isForced: z.boolean(),
  isHi: z.boolean(),
  provider: z.string(),
  score: z.number(),
  extension: z.string().optional(),
});

const manualDownloadSchema = z.object({
  storedPath: z.string(),
});

const episodeSubtitleSchema = z.object({
  episodeId: z.number(),
  seasonNumber: z.number(),
  episodeNumber: z.number(),
  subtitleTracks: z.array(subtitleTrackSchema),
  missingSubtitles: z.array(z.string()),
});

const seriesSubtitleVariantSchema = z.object({
  seriesId: z.number(),
  seasonNumber: z.number(),
  episodes: z.array(episodeSubtitleSchema),
});

const seriesSyncResultSchema = z.object({
  success: z.boolean(),
  message: z.string(),
  episodesUpdated: z.number(),
});

const diskScanResultSchema = z.object({
  success: z.boolean(),
  message: z.string(),
  subtitlesFound: z.number(),
  newSubtitles: z.number(),
});

const subtitleSearchResultSchema = z.object({
  success: z.boolean(),
  message: z.string(),
  episodesSearched: z.number(),
  subtitlesDownloaded: z.number(),
});

const collectionSubtitleSearchSchema = z.object({
  success: z.boolean(),
  message: z.string(),
  moviesSearched: z.number(),
  subtitlesDownloaded: z.number(),
});

const bulkUpdateMoviesSchema = z.object({
  success: z.boolean(),
  message: z.string(),
  updatedCount: z.number(),
  failedCount: z.number(),
});

const subtitleUploadRecordSchema = z.object({
  id: z.number(),
  mediaId: z.number(),
  mediaType: z.enum(['movie', 'episode']),
  filePath: z.string(),
  language: z.string(),
  forced: z.boolean(),
  hearingImpaired: z.boolean(),
});

export type SubtitleVariantInventory = z.infer<typeof subtitleVariantSchema>;
export type ManualSearchCandidate = z.infer<typeof manualSearchCandidateSchema>;
export type BulkUpdateMoviesResult = z.infer<typeof bulkUpdateMoviesSchema>;
export type SubtitleTrack = z.infer<typeof subtitleTrackSchema>;
export type EpisodeSubtitle = z.infer<typeof episodeSubtitleSchema>;
export type SeriesSubtitleVariant = z.infer<typeof seriesSubtitleVariantSchema>;
export type SeriesSyncResult = z.infer<typeof seriesSyncResultSchema>;
export type DiskScanResult = z.infer<typeof diskScanResultSchema>;
export type SubtitleSearchResult = z.infer<typeof subtitleSearchResultSchema>;
export type SubtitleUploadRecord = z.infer<typeof subtitleUploadRecordSchema>;

export interface ManualSearchInput {
  movieId?: number;
  episodeId?: number;
  variantId?: number;
}

export interface ManualDownloadInput extends ManualSearchInput {
  candidate: ManualSearchCandidate;
}

export interface BulkUpdateMoviesInput {
  movieIds: number[];
  languageProfileId: number;
}

/**
 * App-specific subtitle upload input extending the shared contract.
 * Adds browser-specific file and progress callback fields.
 */
export interface SubtitleUploadInput extends SharedSubtitleUploadInput {
  file: File;
  onUploadProgress?: (progress: number) => void;
}

export function createSubtitleApi(client: ApiHttpClient) {
  return {
    listMovieVariants(movieId: number): Promise<SubtitleVariantInventory[]> {
      return client.request(
        {
          path: routeMap.subtitleMovieVariants(movieId),
        },
        z.array(subtitleVariantSchema),
      );
    },

    listEpisodeVariants(episodeId: number): Promise<SubtitleVariantInventory[]> {
      return client.request(
        {
          path: routeMap.subtitleEpisodeVariants(episodeId),
        },
        z.array(subtitleVariantSchema),
      );
    },

    manualSearch(input: ManualSearchInput): Promise<ManualSearchCandidate[]> {
      return client.request(
        {
          path: routeMap.subtitleSearch,
          method: 'POST',
          body: input,
        },
        z.array(manualSearchCandidateSchema),
      );
    },

    manualDownload(input: ManualDownloadInput): Promise<z.infer<typeof manualDownloadSchema>> {
      return client.request(
        {
          path: routeMap.subtitleDownload,
          method: 'POST',
          body: input,
        },
        manualDownloadSchema,
      );
    },

    // Series support methods
    listSeriesVariants(seriesId: number): Promise<SeriesSubtitleVariant[]> {
      return client.request(
        {
          path: routeMap.subtitleSeriesVariants(seriesId),
        },
        z.array(seriesSubtitleVariantSchema),
      );
    },

    getEpisodeSubtitles(episodeId: number): Promise<EpisodeSubtitle> {
      return client.request(
        {
          path: routeMap.subtitleEpisodeSubtitles(episodeId),
        },
        episodeSubtitleSchema,
      );
    },

    syncSeries(seriesId: number): Promise<SeriesSyncResult> {
      return client.request(
        {
          path: routeMap.subtitleSeriesSync(seriesId),
          method: 'POST',
        },
        seriesSyncResultSchema,
      );
    },

    scanSeriesDisk(seriesId: number): Promise<DiskScanResult> {
      return client.request(
        {
          path: routeMap.subtitleSeriesScan(seriesId),
          method: 'POST',
        },
        diskScanResultSchema,
      );
    },

    searchSeriesSubtitles(seriesId: number): Promise<SubtitleSearchResult> {
      return client.request(
        {
          path: routeMap.subtitleSeriesSearch(seriesId),
          method: 'POST',
        },
        subtitleSearchResultSchema,
      );
    },

    searchSeasonSubtitles(seriesId: number, seasonNumber: number): Promise<SubtitleSearchResult> {
      return client.request(
        {
          path: routeMap.subtitleSeasonSearch(seriesId, seasonNumber),
          method: 'POST',
        },
        subtitleSearchResultSchema,
      );
    },

    // Movie support methods
    syncMovie(movieId: number): Promise<SeriesSyncResult> {
      return client.request(
        {
          path: routeMap.subtitleMovieSync(movieId),
          method: 'POST',
        },
        seriesSyncResultSchema,
      );
    },

    scanMovieDisk(movieId: number): Promise<DiskScanResult> {
      return client.request(
        {
          path: routeMap.subtitleMovieScan(movieId),
          method: 'POST',
        },
        diskScanResultSchema,
      );
    },

    /** Owner request 2026-11-29: single-episode "Search subtitles" context menu. */
    searchEpisodeSubtitles(episodeId: number): Promise<SubtitleSearchResult> {
      return client.request(
        { path: routeMap.subtitleEpisodeSearch(episodeId), method: 'POST' },
        subtitleSearchResultSchema,
      );
    },

    /** Owner request 2026-11-29: collection-wide subtitle search from the collection context menu. */
    searchCollectionSubtitles(collectionId: number): Promise<{ success: boolean; message: string; moviesSearched: number; subtitlesDownloaded: number }> {
      return client.request(
        { path: routeMap.subtitleCollectionSearch(collectionId), method: 'POST' },
        collectionSubtitleSearchSchema,
      );
    },

    searchMovieSubtitles(movieId: number): Promise<SubtitleSearchResult> {
      return client.request(
        {
          path: routeMap.subtitleMovieSearch(movieId),
          method: 'POST',
        },
        subtitleSearchResultSchema,
      );
    },

    bulkUpdateMovies(input: BulkUpdateMoviesInput): Promise<BulkUpdateMoviesResult> {
      return client.request(
        {
          path: routeMap.subtitleMoviesBulk,
          method: 'PUT',
          body: input,
        },
        bulkUpdateMoviesSchema,
      );
    },

    uploadSubtitle(input: SubtitleUploadInput): Promise<SubtitleUploadRecord> {
      const formData = new FormData();
      formData.append('file', input.file);
      formData.append('language', input.language);
      formData.append('forced', String(input.forced));
      formData.append('hearingImpaired', String(input.hearingImpaired));
      formData.append('mediaId', String(input.mediaId));
      formData.append('mediaType', input.mediaType);

      return client.request(
        {
          path: routeMap.subtitleUpload,
          method: 'POST',
          body: formData,
          onUploadProgress: input.onUploadProgress,
        },
        subtitleUploadRecordSchema,
      );
    },

    deleteSubtitleTrack(id: number): Promise<{ success: boolean; deletedId: number }> {
      return client.request(
        {
          path: routeMap.subtitleTrack(id),
          method: 'DELETE',
        },
        z.object({
          success: z.boolean(),
          deletedId: z.number(),
        }),
      );
    },
  };
}
