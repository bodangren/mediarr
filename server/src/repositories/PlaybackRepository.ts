import { and, desc, eq, gt, inArray, isNotNull } from 'drizzle-orm';
import type { DatabaseClient } from '../db/drizzleClient';
import * as schema from '../db/schema';
import type { PlaybackProgress } from '../types/modelTypes';
import { planNextUpList, type NextUpItem } from '../services/NextUpPlanner';
import type { PlaybackMediaType } from '../db/schema';
import type { PlaybackProgressKey } from '../contracts/playback';

const DEFAULT_WATCHED_THRESHOLD = 0.9;

export interface UpsertPlaybackProgressInput extends PlaybackProgressKey {
  position: number;
  duration: number;
  watchedThreshold?: number;
  playedAt?: Date;
}

export interface MarkWatchedInput extends PlaybackProgressKey {
  playedAt?: Date;
}

export interface MarkUnwatchedInput extends PlaybackProgressKey {
  playedAt?: Date;
}

export interface ContinueWatchingItem {
  mediaType: PlaybackMediaType;
  mediaId: number;
  seriesId: number | null;
  title: string;
  episodeTitle: string | null;
  seasonNumber: number | null;
  episodeNumber: number | null;
  posterUrl: string | null;
  backdropUrl: string | null;
  position: number;
  duration: number;
  progress: number;
  isWatched: boolean;
  lastWatched: Date;
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(Math.max(value, min), max);
}

function toSafeInteger(value: number): number {
  if (!Number.isFinite(value)) return 0;
  return Math.max(0, Math.trunc(value));
}

/**
 * Persists and resolves playback position snapshots per media/user pair.
 */
export class PlaybackRepository {
  constructor(private readonly prisma: DatabaseClient) {}

  async getProgress(key: PlaybackProgressKey): Promise<PlaybackProgress | null> {
    const rows = await this.prisma.drizzle
      .select()
      .from(schema.playbackProgress)
      .where(
        and(
          eq(schema.playbackProgress.mediaType, key.mediaType),
          eq(schema.playbackProgress.mediaId, key.mediaId),
          eq(schema.playbackProgress.userId, key.userId),
        ),
      )
      .limit(1);
    return (rows[0] as PlaybackProgress | undefined) ?? null;
  }

  async getLatestProgressForMedia(
    mediaType: PlaybackMediaType,
    mediaId: number,
  ): Promise<PlaybackProgress | null> {
    const rows = await this.prisma.drizzle
      .select()
      .from(schema.playbackProgress)
      .where(
        and(
          eq(schema.playbackProgress.mediaType, mediaType),
          eq(schema.playbackProgress.mediaId, mediaId),
        ),
      )
      .orderBy(
        desc(schema.playbackProgress.lastWatched),
        desc(schema.playbackProgress.updatedAt),
        desc(schema.playbackProgress.id),
      )
      .limit(1);
    return (rows[0] as PlaybackProgress | undefined) ?? null;
  }

  async upsertProgress(input: UpsertPlaybackProgressInput): Promise<PlaybackProgress> {
    const position = toSafeInteger(input.position);
    const duration = toSafeInteger(input.duration);
    const progress = duration > 0 ? clamp(position / duration, 0, 1) : 0;
    const watchedThreshold = clamp(
      input.watchedThreshold ?? DEFAULT_WATCHED_THRESHOLD,
      0,
      1,
    );
    const watchedNow = duration > 0 && progress >= watchedThreshold;
    const playedAt = input.playedAt ?? new Date();

    const existing = await this.getProgress({
      mediaType: input.mediaType,
      mediaId: input.mediaId,
      userId: input.userId,
    });

    const [row] = await this.prisma.drizzle
      .insert(schema.playbackProgress)
      .values({
        mediaType: input.mediaType,
        mediaId: input.mediaId,
        userId: input.userId,
        position,
        duration,
        progress,
        isWatched: watchedNow,
        lastWatched: playedAt,
      })
      .onConflictDoUpdate({
        target: [
          schema.playbackProgress.mediaType,
          schema.playbackProgress.mediaId,
          schema.playbackProgress.userId,
        ],
        set: {
          position,
          duration,
          progress,
          isWatched: (existing?.isWatched ?? false) || watchedNow,
          lastWatched: playedAt,
        },
      })
      .returning();
    if (!row) {
      throw new Error('PlaybackRepository.upsertProgress: returned no row');
    }
    return row as PlaybackProgress;
  }


  /**
   * Marks an item watched without fabricating a playback duration. Existing
   * resume details remain intact; a never-started item receives an explicit
   * zero-position watched state.
   */
  async markWatched(input: MarkWatchedInput): Promise<PlaybackProgress> {
    const existing = await this.getProgress(input);
    const playedAt = input.playedAt ?? new Date();

    const [row] = await this.prisma.drizzle
      .insert(schema.playbackProgress)
      .values({
        mediaType: input.mediaType,
        mediaId: input.mediaId,
        userId: input.userId,
        position: existing?.position ?? 0,
        duration: existing?.duration ?? 0,
        progress: existing?.progress ?? 0,
        isWatched: true,
        lastWatched: playedAt,
      })
      .onConflictDoUpdate({
        target: [
          schema.playbackProgress.mediaType,
          schema.playbackProgress.mediaId,
          schema.playbackProgress.userId,
        ],
        // Do not overwrite position/duration here. Another heartbeat may have
        // arrived between getProgress and this upsert, and its real values are
        // more truthful than a synthetic mark-watched request.
        set: {
          isWatched: true,
          lastWatched: playedAt,
        },
      })
      .returning();
    if (!row) {
      throw new Error('PlaybackRepository.markWatched: returned no row');
    }
    return row as PlaybackProgress;
  }


  /**
   * Clears watched state in the shared row while retaining a known duration.
   * An existing resume position is deliberately reset so the item no longer
   * appears as a partially watched resume entry.
   */
  async markUnwatched(input: MarkUnwatchedInput): Promise<PlaybackProgress> {
    const existing = await this.getProgress(input);
    const playedAt = input.playedAt ?? new Date();

    const [row] = await this.prisma.drizzle
      .insert(schema.playbackProgress)
      .values({
        mediaType: input.mediaType,
        mediaId: input.mediaId,
        userId: input.userId,
        position: 0,
        duration: existing?.duration ?? 0,
        progress: 0,
        isWatched: false,
        lastWatched: playedAt,
      })
      .onConflictDoUpdate({
        target: [
          schema.playbackProgress.mediaType,
          schema.playbackProgress.mediaId,
          schema.playbackProgress.userId,
        ],
        // Keep duration intact if a heartbeat arrived after the read above.
        set: {
          position: 0,
          progress: 0,
          isWatched: false,
          lastWatched: playedAt,
        },
      })
      .returning();
    if (!row) {
      throw new Error('PlaybackRepository.markUnwatched: returned no row');
    }
    return row as PlaybackProgress;
  }

  /**
   * Series-level "next up" for the Home row (owner request 2026-11-22).
   *
   * Joins three cheap reads — episode progress, episodes that have a file, and series metadata — and
   * hands them to the pure `planNextUpList`, so the ordering rules ("most recently watched first",
   * "first unwatched episode") are unit-tested without a database.
   */
  async findNextUp(limit = 20): Promise<NextUpItem[]> {
    const safeLimit = Math.min(50, Math.max(1, Math.trunc(limit || 20)));
    const progressRows = await this.prisma.drizzle
      .select({
        mediaId: schema.playbackProgress.mediaId,
        isWatched: schema.playbackProgress.isWatched,
        position: schema.playbackProgress.position,
        updatedAt: schema.playbackProgress.updatedAt,
      })
      .from(schema.playbackProgress)
      .where(eq(schema.playbackProgress.mediaType, 'EPISODE'));
    if (progressRows.length === 0) return [];

    const progress = new Map<number, { episodeId: number; isWatched: boolean; position: number; updatedAt: number }>();
    for (const row of progressRows) {
      const updatedAt = row.updatedAt instanceof Date ? row.updatedAt.getTime() : Number(row.updatedAt) || 0;
      const previous = progress.get(row.mediaId);
      if (!previous || updatedAt > previous.updatedAt) {
        progress.set(row.mediaId, {
          episodeId: row.mediaId,
          isWatched: row.isWatched === true,
          position: Number(row.position) || 0,
          updatedAt,
        });
      }
    }

    const progressEpisodeIds = [...progress.keys()];
    const progressed = await this.prisma.drizzle
      .select({ id: schema.episodes.id, seriesId: schema.episodes.seriesId })
      .from(schema.episodes)
      .where(inArray(schema.episodes.id, progressEpisodeIds));
    const seriesIds = [...new Set(progressed.map((row) => row.seriesId))];
    if (seriesIds.length === 0) return [];

    const [seriesRows, episodeRows, fileRows] = await Promise.all([
      this.prisma.drizzle
        .select({
          id: schema.series.id,
          title: schema.series.title,
          posterUrl: schema.series.posterUrl,
          backdropUrl: schema.series.backdropUrl,
          year: schema.series.year,
        })
        .from(schema.series)
        .where(inArray(schema.series.id, seriesIds)),
      this.prisma.drizzle
        .select({
          id: schema.episodes.id,
          seriesId: schema.episodes.seriesId,
          seasonNumber: schema.episodes.seasonNumber,
          episodeNumber: schema.episodes.episodeNumber,
          title: schema.episodes.title,
        })
        .from(schema.episodes)
        .where(inArray(schema.episodes.seriesId, seriesIds)),
      this.prisma.drizzle
        .selectDistinct({ episodeId: schema.mediaFileVariants.episodeId })
        .from(schema.mediaFileVariants)
        .where(isNotNull(schema.mediaFileVariants.episodeId)),
    ]);

    const fileEpisodeIds = new Set(fileRows.map((row) => row.episodeId).filter((id): id is number => typeof id === 'number'));
    const episodesBySeries = new Map<number, Array<{ episodeId: number; seasonNumber: number; episodeNumber: number; title: string }>>();
    for (const row of episodeRows) {
      if (!fileEpisodeIds.has(row.id)) continue;
      const list = episodesBySeries.get(row.seriesId) ?? [];
      list.push({
        episodeId: row.id,
        seasonNumber: Number(row.seasonNumber),
        episodeNumber: Number(row.episodeNumber),
        title: String(row.title ?? ''),
      });
      episodesBySeries.set(row.seriesId, list);
    }

    const inputs = seriesRows.map((row) => ({
      seriesId: row.id,
      title: String(row.title ?? ''),
      posterUrl: row.posterUrl ?? null,
      backdropUrl: row.backdropUrl ?? null,
      year: row.year ?? null,
      episodes: (episodesBySeries.get(row.id) ?? []).sort(
        (a, b) => a.seasonNumber - b.seasonNumber || a.episodeNumber - b.episodeNumber,
      ),
      progress,
    }));

    return planNextUpList(inputs).slice(0, safeLimit);
  }

  async findContinueWatching(limit = 20): Promise<ContinueWatchingItem[]> {
    const safeLimit = Math.min(50, Math.max(1, Math.trunc(limit || 20)));

    const rows = await this.prisma.drizzle
      .select()
      .from(schema.playbackProgress)
      .where(
        and(
          eq(schema.playbackProgress.isWatched, false),
          gt(schema.playbackProgress.position, 0),
        ),
      )
      .orderBy(
        desc(schema.playbackProgress.updatedAt),
        desc(schema.playbackProgress.lastWatched),
        desc(schema.playbackProgress.id),
      )
      .limit(safeLimit * 3);

    if (rows.length === 0) return [];

    const movieIds = rows
      .filter((r) => r.mediaType === 'MOVIE')
      .map((r) => r.mediaId);
    const episodeIds = rows
      .filter((r) => r.mediaType === 'EPISODE')
      .map((r) => r.mediaId);

    const [movies, episodes] = await Promise.all([
      movieIds.length > 0
        ? this.prisma.drizzle
            .select({
              id: schema.movies.id,
              title: schema.movies.title,
              posterUrl: schema.movies.posterUrl,
              backdropUrl: schema.movies.backdropUrl,
            })
            .from(schema.movies)
            .where(inArray(schema.movies.id, movieIds))
        : Promise.resolve([]),
      episodeIds.length > 0
        ? this.prisma.drizzle
            .select({
              id: schema.episodes.id,
              seriesId: schema.episodes.seriesId,
              title: schema.episodes.title,
              seasonNumber: schema.episodes.seasonNumber,
              episodeNumber: schema.episodes.episodeNumber,
              seriesTitle: schema.series.title,
              seriesPosterUrl: schema.series.posterUrl,
              seriesBackdropUrl: schema.series.backdropUrl,
            })
            .from(schema.episodes)
            .leftJoin(schema.series, eq(schema.episodes.seriesId, schema.series.id))
            .where(inArray(schema.episodes.id, episodeIds))
        : Promise.resolve([]),
    ]);

    type MovieRow = { id: number; title: string; posterUrl: string | null; backdropUrl?: string | null };
    type EpisodeRow = {
      id: number;
      seriesId: number | null;
      title: string | null;
      seasonNumber: number | null;
      episodeNumber: number | null;
      seriesTitle: string | null;
      seriesPosterUrl: string | null;
      seriesBackdropUrl?: string | null;
    };

    const movieById = new Map<number, MovieRow>(
      (movies as MovieRow[]).map((m) => [m.id, m]),
    );
    const episodeById = new Map<number, EpisodeRow>(
      (episodes as EpisodeRow[]).map((e) => [e.id, e]),
    );

    const result: ContinueWatchingItem[] = [];
    for (const row of rows) {
      if (row.mediaType === 'MOVIE') {
        const movie = movieById.get(row.mediaId);
        if (!movie) continue;
        result.push({
          mediaType: row.mediaType as PlaybackMediaType,
          mediaId: row.mediaId,
          seriesId: null,
          title: movie.title,
          episodeTitle: null,
          seasonNumber: null,
          episodeNumber: null,
          posterUrl: movie.posterUrl ?? null,
          backdropUrl: movie.backdropUrl ?? null,
          position: row.position,
          duration: row.duration,
          progress: row.progress,
          isWatched: row.isWatched,
          lastWatched: row.lastWatched,
        });
      } else {
        const episode = episodeById.get(row.mediaId);
        if (!episode?.seriesTitle) continue;
        result.push({
          mediaType: row.mediaType as PlaybackMediaType,
          mediaId: row.mediaId,
          seriesId: episode.seriesId ?? null,
          title: episode.seriesTitle,
          episodeTitle: episode.title ?? null,
          seasonNumber: episode.seasonNumber ?? null,
          episodeNumber: episode.episodeNumber ?? null,
          posterUrl: episode.seriesPosterUrl ?? null,
          backdropUrl: episode.seriesBackdropUrl ?? null,
          position: row.position,
          duration: row.duration,
          progress: row.progress,
          isWatched: row.isWatched,
          lastWatched: row.lastWatched,
        });
      }

      if (result.length >= safeLimit) break;
    }

    return result;
  }
}