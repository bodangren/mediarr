import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNavigate, useParams } from 'react-router-dom';
import { RouteScaffold } from '@/components/primitives/RouteScaffold';
import { ManualSearchModal } from '@/components/subtitles/ManualSearchModal';
import { SubtitleTrackList } from '@/components/subtitles/SubtitleTrackList';
import { LanguageBadge } from '@/components/subtitles/LanguageBadge';
import { SeriesInteractiveSearchModal, type SearchLevel } from '@/components/series/SeriesInteractiveSearchModal';
import { useToast } from '@/components/providers/ToastProvider';
import { ManageActionBar } from '@/components/ManageActionBar';
import { RowActionMenu, RowActionMenuItem } from '@/components/ui/row-action-menu';
import { ContextMenu, ContextMenuItem, type ContextMenuState } from '@/components/ui/context-menu';
import { SimilarTitlesSection } from '@/components/media/SimilarTitlesSection';
import type { SimilarTitle } from '@/lib/api/similarTitles';
import {
  createMediaManageApi,
  type PriorityCoverageItem,
  type SidecarMatch,
} from '@/lib/api/mediaManageApi';
import { getApiClients } from '@/lib/api/client';
import type { QualityProfileItem } from '@/lib/api/qualityProfileApi';
import type { SubtitleTrack } from '@/lib/api/subtitleApi';
import { formatBytes } from '@/lib/format';
import { watchChip } from '@/lib/watchState';
import {
  type SubtitleCoverageStatus,
  type SubtitleCoverageSummary,
  summarizeSubtitleCoverage,
  subtitleStatusLabel,
  subtitleStatusBadgeClass,
} from '@/lib/subtitles/coverage';

type EpisodeItem = {
  id: number;
  seasonNumber: number;
  episodeNumber: number;
  title: string;
  airDateUtc?: string | null;
  monitored: boolean;
  hasFile?: boolean;
  isDownloading?: boolean;
  playbackState?: { isWatched?: boolean | null; progress?: number | null } | null;
};

type SeasonItem = {
  id: number;
  seasonNumber: number;
  monitored: boolean;
  episodes: EpisodeItem[];
  statistics?: {
    totalEpisodes: number;
    episodesOnDisk: number;
    episodesMissing: number;
    episodesDownloading: number;
  };
};

// Raw API response shapes (loosely typed)
interface RawEpisode {
  id: number;
  seasonNumber?: number;
  episodeNumber: number;
  title?: string;
  airDateUtc?: string | null;
  monitored?: boolean;
  hasFile?: boolean;
  isDownloading?: boolean;
  playbackState?: { isWatched?: boolean | null; progress?: number | null } | null;
}

interface RawSeason {
  id: number;
  seasonNumber: number;
  monitored?: boolean;
  statistics?: SeasonItem['statistics'];
  episodes?: RawEpisode[];
}

type SeriesDetail = {
  id: number;
  title: string;
  year?: number;
  status?: string;
  overview?: string;
  network?: string;
  posterUrl?: string;
  tvdbId?: number;
  monitored: boolean;
  qualityProfileId?: number;
  path?: string;
  sizeOnDisk?: number;
  seasons: SeasonItem[];
  statistics?: {
    totalEpisodes: number;
    episodesOnDisk: number;
    episodesMissing: number;
    episodesDownloading: number;
  };
};

function summarizePriorityCoverage(items: PriorityCoverageItem[]): string {
  const counts = { dual: 0, 'zho-only': 0, 'en-only': 0, none: 0 };
  for (const item of items) counts[item.status] += 1;
  const parts: string[] = [];
  if (counts.dual > 0) parts.push(`${counts.dual} English + Chinese`);
  if (counts['zho-only'] > 0) parts.push(`${counts['zho-only']} Chinese only`);
  if (counts['en-only'] > 0) parts.push(`${counts['en-only']} English only (Chinese missing)`);
  if (counts.none > 0) parts.push(`${counts.none} without subtitles`);
  return parts.join(', ');
}

export function SeriesDetailPage() {
  const api = useMemo(() => getApiClients(), []);
  const manageApi = useMemo(() => createMediaManageApi(api.httpClient), [api]);
  const params = useParams();
  const [seasonMenu, setSeasonMenu] = useState<(ContextMenuState & { seasonNumber: number }) | null>(null);
  const [episodeMenu, setEpisodeMenu] = useState<(ContextMenuState & { episodeId: number; episodeNumber: number }) | null>(null);
  const [similarTitles, setSimilarTitles] = useState<SimilarTitle[]>([]);
  const [similarLoading, setSimilarLoading] = useState(false);
  const [similarError, setSimilarError] = useState<string | null>(null);

  const navigate = useNavigate();
  const { pushToast } = useToast();
  const seriesId = Number(params.id);
  const [series, setSeries] = useState<SeriesDetail | null>(null);
  const [qualityProfiles, setQualityProfiles] = useState<QualityProfileItem[]>([]);
  const [isLoading, setIsLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [expandedSeasons, setExpandedSeasons] = useState<Set<number>>(new Set());
  const [searchModal, setSearchModal] = useState<{
    level: SearchLevel;
    season?: number;
    episode?: number;
  } | null>(null);
  const [episodeSubtitleSummaries, setEpisodeSubtitleSummaries] = useState<Record<number, SubtitleCoverageSummary>>({});
  const [episodeSubtitleTracks, setEpisodeSubtitleTracks] = useState<Record<number, SubtitleTrack[]>>({});
  const [seasonSubtitleStatuses, setSeasonSubtitleStatuses] = useState<Record<number, SubtitleCoverageStatus>>({});
  const [seriesSubtitleStatus, setSeriesSubtitleStatus] = useState<SubtitleCoverageStatus>('none');
  const [selectedSubtitleEpisodeId, setSelectedSubtitleEpisodeId] = useState<number | null>(null);
  const [editingPath, setEditingPath] = useState(false);
  const [pathInput, setPathInput] = useState('');
  const [searchingSubtitlesSeason, setSearchingSubtitlesSeason] = useState<number | null>(null);
  const [deleteFiles, setDeleteFiles] = useState(false);
  const [sidecarPreview, setSidecarPreview] = useState<{
    matched: SidecarMatch[];
    unmatched: string[];
  } | null>(null);
  const [priorityCoverageItems, setPriorityCoverageItems] = useState<PriorityCoverageItem[]>([]);

  const loadSeriesSubtitleSummaries = useCallback(async (targetSeriesId: number) => {
    try {
      const seasons = await api.subtitleApi.listSeriesVariants(targetSeriesId);
      const nextEpisodeSummaries: Record<number, SubtitleCoverageSummary> = {};
      const nextEpisodeTracks: Record<number, SubtitleTrack[]> = {};
      const nextSeasonStatuses: Record<number, SubtitleCoverageStatus> = {};
      const aggregateSeasonStatuses: SubtitleCoverageStatus[] = [];

      for (const season of seasons) {
        const episodeStatuses: SubtitleCoverageStatus[] = [];

        for (const episode of season.episodes ?? []) {
          const tracks = episode.subtitleTracks ?? [];
          const available = tracks
            .map(track => String(track.languageCode ?? '').toLowerCase())
            .filter(Boolean);
          const missing = (episode.missingSubtitles ?? [])
            .map(code => String(code ?? '').toLowerCase())
            .filter(Boolean);
          const summary = summarizeSubtitleCoverage(available, missing);
          nextEpisodeSummaries[episode.episodeId] = summary;
          nextEpisodeTracks[episode.episodeId] = tracks;
          episodeStatuses.push(summary.status);
        }

        let seasonStatus: SubtitleCoverageStatus = 'none';
        if (episodeStatuses.some(status => status === 'partial')
          || (episodeStatuses.includes('complete') && episodeStatuses.includes('missing'))) {
          seasonStatus = 'partial';
        } else if (episodeStatuses.includes('missing')) {
          seasonStatus = 'missing';
        } else if (episodeStatuses.includes('complete')) {
          seasonStatus = 'complete';
        }

        nextSeasonStatuses[season.seasonNumber] = seasonStatus;
        if (seasonStatus !== 'none') {
          aggregateSeasonStatuses.push(seasonStatus);
        }
      }

      let nextSeriesStatus: SubtitleCoverageStatus = 'none';
      if (aggregateSeasonStatuses.some(status => status === 'partial')
        || (aggregateSeasonStatuses.includes('complete') && aggregateSeasonStatuses.includes('missing'))) {
        nextSeriesStatus = 'partial';
      } else if (aggregateSeasonStatuses.includes('missing')) {
        nextSeriesStatus = 'missing';
      } else if (aggregateSeasonStatuses.includes('complete')) {
        nextSeriesStatus = 'complete';
      }

      setEpisodeSubtitleSummaries(nextEpisodeSummaries);
      setEpisodeSubtitleTracks(nextEpisodeTracks);
      setSeasonSubtitleStatuses(nextSeasonStatuses);
      setSeriesSubtitleStatus(nextSeriesStatus);
    } catch {
      setEpisodeSubtitleSummaries({});
      setEpisodeSubtitleTracks({});
      setSeasonSubtitleStatuses({});
      setSeriesSubtitleStatus('none');
    }
  }, [api]);

  const load = useCallback(async () => {
    if (!Number.isFinite(seriesId)) {
      setError('Invalid series id');
      setIsLoading(false);
      return;
    }
    setIsLoading(true);
    setError(null);
    try {
      const [item, profiles] = await Promise.all([
        api.seriesApi.getSeriesWithEpisodes(seriesId),
        api.qualityProfileApi.list(),
      ]);
        const raw = item as Record<string, unknown>;
      setSeries({
        id: item.id,
        title: item.title,
        year: raw.year as number | undefined,
        status: raw.status as string | undefined,
        overview: raw.overview as string | undefined,
        network: raw.network as string | undefined,
        posterUrl: raw.posterUrl as string | undefined,
        tvdbId: raw.tvdbId as number | undefined,
        monitored: (raw.monitored as boolean | undefined) ?? false,
        qualityProfileId: raw.qualityProfileId as number | undefined,
        path: raw.path as string | undefined,
        sizeOnDisk: raw.sizeOnDisk as number | undefined,
        statistics: raw.statistics as SeriesDetail['statistics'],
        seasons: ((item.seasons ?? []) as RawSeason[]).map((s) => ({
          id: s.id,
          seasonNumber: s.seasonNumber,
          monitored: s.monitored ?? false,
          statistics: s.statistics,
          episodes: (s.episodes ?? []).map((ep) => ({
            id: ep.id,
            seasonNumber: ep.seasonNumber ?? s.seasonNumber,
            episodeNumber: ep.episodeNumber,
            title: ep.title ?? '',
            airDateUtc: ep.airDateUtc ?? null,
            monitored: ep.monitored ?? false,
            hasFile: ep.hasFile ?? false,
            isDownloading: ep.isDownloading ?? false,
            playbackState: ep.playbackState ?? null,
          })),
        })),
      });
      setQualityProfiles(profiles);
      await loadSeriesSubtitleSummaries(item.id);
    } catch (loadError) {
      setError(loadError instanceof Error ? loadError.message : 'Failed to load series details');
    } finally {
      setIsLoading(false);
    }
  }, [api, seriesId, loadSeriesSubtitleSummaries]);

  useEffect(() => { void load(); }, [load]);

  const loadedSeries = series;
  useEffect(() => {
    if (!loadedSeries) return;
    const episodeIds = new Set(
      loadedSeries.seasons.flatMap((season) => season.episodes.map((episode) => episode.id)),
    );
    if (episodeIds.size === 0) {
      setPriorityCoverageItems([]);
      return;
    }
    let cancelled = false;
    void manageApi
      .getPriorityCoverage(14)
      .then((coverage) => {
        if (cancelled) return;
        setPriorityCoverageItems(
          coverage.items.filter(
            (item) => item.mediaType === 'EPISODE' && episodeIds.has(item.mediaId),
          ),
        );
      })
      .catch(() => {
        // Coverage is a convenience badge; a failure must not break the detail page.
      });
    return () => {
      cancelled = true;
    };
  }, [manageApi, loadedSeries]);

  const handleToggleSeriesMonitored = async () => {
    if (!series) return;
    const newMonitored = !series.monitored;
    try {
      await api.mediaApi.setSeriesMonitored(series.id, newMonitored);
      setSeries(prev => {
        if (!prev) return prev;
        return {
          ...prev,
          monitored: newMonitored,
          seasons: prev.seasons.map(s => ({ ...s, monitored: newMonitored })),
        };
      });
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Failed to update series monitoring' });
    }
  };

  const handleToggleSeasonMonitored = async (seasonNumber: number, currentMonitored: boolean) => {
    if (!series) return;
    try {
      await api.mediaApi.setSeasonMonitored(series.id, seasonNumber, !currentMonitored);
      setSeries(prev => {
        if (!prev) return prev;
        return {
          ...prev,
          seasons: prev.seasons.map(s =>
            s.seasonNumber === seasonNumber ? { ...s, monitored: !currentMonitored } : s,
          ),
        };
      });
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Failed to update season monitoring' });
    }
  };

  /**
   * Owner request 2026-11-28: request the missing parts of a season (monitor + search hand-off), and
   * the whole missing set from the season-table header.
   */
  const handleRequestSeason = async (seasonNumber: number) => {
    if (!series) return;
    try {
      const result = await api.seriesApi.requestSeason(series.id, seasonNumber);
      setSeries(prev => prev
        ? { ...prev, seasons: prev.seasons.map(s => s.seasonNumber === seasonNumber ? { ...s, monitored: true } : s) }
        : prev);
      pushToast({
        title: 'Season requested',
        variant: 'success',
        message: `Season ${seasonNumber}: ${result.episodesMonitored} episode(s) monitored, ${result.searched ? 'search queued' : 'no search worker configured'}.`,
      });
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: `Failed to request season ${seasonNumber}` });
    }
  };

  const handleRequestMissingSeasons = async () => {
    if (!series) return;
    try {
      const result = await api.seriesApi.requestMissingSeasons(series.id);
      setSeries(prev => prev ? { ...prev, seasons: prev.seasons.map(s => ({ ...s, monitored: true })) } : prev);
      pushToast({
        title: 'Seasons requested',
        variant: 'success',
        message: `Requested seasons ${result.requested.join(', ')} — ${result.episodesMonitored} episode(s) monitored, ${result.searched ? 'search queued' : 'no search worker configured'}.`,
      });
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Failed to request missing seasons' });
    }
  };

  const handleToggleEpisodeMonitored = async (episodeId: number, seasonNumber: number, currentMonitored: boolean) => {
    if (!series) return;
    try {
      await api.mediaApi.setEpisodeMonitored(episodeId, !currentMonitored);
      setSeries(prev => {
        if (!prev) return prev;
        return {
          ...prev,
          seasons: prev.seasons.map(s =>
            s.seasonNumber === seasonNumber
              ? {
                ...s,
                episodes: s.episodes.map(ep =>
                  ep.id === episodeId ? { ...ep, monitored: !currentMonitored } : ep,
                ),
              }
              : s,
          ),
        };
      });
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Failed to update episode monitoring' });
    }
  };

  const handleQualityProfileChange = async (profileId: number) => {
    if (!series) return;
    try {
      await api.seriesApi.bulkUpdate([series.id], { qualityProfileId: profileId });
      setSeries(prev => prev ? { ...prev, qualityProfileId: profileId } : prev);
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Failed to update quality profile' });
    }
  };


  const toggleSeasonExpanded = (seasonNumber: number) => {
    setExpandedSeasons(prev => {
      const next = new Set(prev);
      if (next.has(seasonNumber)) {
        next.delete(seasonNumber);
      } else {
        next.add(seasonNumber);
      }
      return next;
    });
  };

  // Auto-expand the first season when series data loads
  useEffect(() => {
    if (series && series.seasons.length > 0) {
      setExpandedSeasons(new Set([series.seasons[0].seasonNumber]));
    }
  // eslint-disable-next-line react-hooks/exhaustive-deps -- only re-expand when navigating to a different series
  }, [series?.id]);

  const handleRescan = async (folderPath?: string) => {
    if (!series) return;
    try {
      const result = await api.seriesApi.rescan(series.id, folderPath);
      const parts = [`${result.episodeCount} episodes synced`];
      if (result.filesLinked > 0) parts.push(`${result.filesLinked} files linked`);
      pushToast({ title: 'Rescan complete', variant: 'success', message: parts.join(', ') });
      setEditingPath(false);
      void load();
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      console.error('[Rescan] error:', err);
      pushToast({ title: 'Rescan failed', variant: 'error', message: msg });
    }
  };

  const handleSavePathAndRescan = () => {
    void handleRescan(pathInput.trim() || undefined);
  };

  const handleAutoSearch = async () => {
    if (!series) return;
    try {
      pushToast({ title: 'Searching', message: `Automated search started for all missing episodes in ${series.title}`, variant: 'info' });
      const data = await api.mediaApi.triggerAutoSearch(series.id, 'series');
      if (!data.success) {
        pushToast({ title: 'Search Failed', variant: 'error', message: data.error || 'Failed to start automated search' });
      } else {
        pushToast({ title: 'Success', variant: 'success', message: `Automated search started in background` });
      }
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Failed to execute automated search' });
    }
  };

  const handleSearchSeasonSubtitles = async (seasonNumber: number) => {
    if (!series) return;
    setSearchingSubtitlesSeason(seasonNumber);
    try {
      pushToast({ title: 'Searching', message: `Searching subtitles for Season ${seasonNumber}...`, variant: 'info' });
      const result = await api.subtitleApi.searchSeasonSubtitles(series.id, seasonNumber);
      pushToast({
        title: 'Subtitles',
        variant: 'success',
        message: `Season ${seasonNumber}: ${result.subtitlesDownloaded} subtitle(s) downloaded`,
      });
      await loadSeriesSubtitleSummaries(series.id);
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: `Subtitle search for Season ${seasonNumber} failed` });
    } finally {
      setSearchingSubtitlesSeason(null);
    }
  };

  /** Owner request 2026-11-29: subtitle search context menus for a single episode and a whole series. */
  const handleSearchEpisodeSubtitles = async (episodeId: number, episodeNumber: number) => {
    try {
      const result = await api.subtitleApi.searchEpisodeSubtitles(episodeId);
      pushToast({
        title: 'Subtitles searched',
        variant: 'success',
        message: `S${String(series?.seasons.find(season => season.episodes.some(ep => ep.id === episodeId))?.seasonNumber ?? 0).padStart(2, '0')}E${String(episodeNumber).padStart(2, '0')}: ${result.message}`,
      });
      await loadSeriesSubtitleSummaries(series!.id);
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Episode subtitle search failed' });
    }
  };

  const handleSearchSeriesSubtitles = async () => {
    if (!series) return;
    try {
      const result = await api.subtitleApi.searchSeriesSubtitles(series.id);
      pushToast({ title: 'Subtitles searched', variant: 'success', message: result.message });
      await loadSeriesSubtitleSummaries(series.id);
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Series subtitle search failed' });
    }
  };

  const handleDeleteEpisodeSubtitle = async (episodeId: number, trackId: number) => {
    try {
      await api.subtitleApi.deleteSubtitleTrack(trackId);
      pushToast({ title: 'Deleted', variant: 'success', message: 'Subtitle removed' });
      if (series) {
        await loadSeriesSubtitleSummaries(series.id);
      }
    } catch {
      pushToast({ title: 'Error', variant: 'error', message: 'Failed to delete subtitle' });
    }
  };

  const allSeasonsMonitored = Boolean(series && series.seasons.length > 0 && series.seasons.every(s => s.monitored));
  const someSeasonsMonitored = Boolean(series && series.seasons.some(s => s.monitored));
  const seriesMonitoredIndeterminate = !allSeasonsMonitored && someSeasonsMonitored;
  const seriesMonitoredRef = (el: HTMLInputElement | null) => {
    if (el) el.indeterminate = seriesMonitoredIndeterminate;
  };

  useEffect(() => {
    const seriesId = series?.id;
    if (!seriesId) return;
    let cancelled = false;
    const loadSimilar = api.seriesApi.getSimilar;
    if (typeof loadSimilar !== 'function') return;
    setSimilarLoading(true);
    setSimilarError(null);
    void loadSimilar
      .call(api.seriesApi, seriesId)
      .then(result => { if (!cancelled) setSimilarTitles(result.items); })
      .catch(error => {
        if (!cancelled) setSimilarError(error instanceof Error ? error.message : 'Similar titles unavailable');
      })
      .finally(() => { if (!cancelled) setSimilarLoading(false); });
    return () => { cancelled = true; };
  }, [api, series?.id]);

  return (
    <RouteScaffold title="Series Details" description="Details and interactive search for the selected series.">
      {isLoading ? <p className="text-sm text-text-secondary">Loading series...</p> : null}
      {error ? <p className="text-sm text-status-error">{error}</p> : null}
      {series ? (
        <>
          {/* Header: poster + metadata */}
          <section className="flex flex-col gap-6 rounded-md border border-border-subtle bg-surface-1 p-4 sm:flex-row">
            <div className="flex-shrink-0 w-32">
              {series.posterUrl ? (
                <img src={series.posterUrl} alt={series.title} className="w-full rounded-md object-cover" />
              ) : (
                <div className="flex h-48 w-32 items-center justify-center rounded-md bg-surface-2 text-xs text-text-secondary">No Poster</div>
              )}
            </div>
            <div className="min-w-0 flex-1 space-y-2">
              <h2 className="text-xl font-semibold">{series.title}</h2>
              <div className="flex flex-wrap items-center gap-3 text-sm text-text-secondary">
                {series.year ? <span>{series.year}</span> : null}
                {series.network ? <span>{series.network}</span> : null}
                {series.status ? <span className="rounded-sm bg-surface-2 px-2 py-0.5 text-xs">{series.status}</span> : null}
                {seriesSubtitleStatus !== 'none' ? (
                  <span className={`rounded-sm px-2 py-0.5 text-xs ${subtitleStatusBadgeClass(seriesSubtitleStatus)}`}>
                    {subtitleStatusLabel(seriesSubtitleStatus)}
                  </span>
                ) : null}
                {series.statistics && series.statistics.totalEpisodes > 0 ? (
                  <span className="flex items-center gap-1.5 ml-2 text-xs">
                    <span className="w-24 h-1.5 bg-surface-2 rounded-full overflow-hidden flex">
                      <span style={{ width: `${(series.statistics.episodesOnDisk / series.statistics.totalEpisodes) * 100}%` }} className="bg-status-completed h-full"></span>
                      <span style={{ width: `${(series.statistics.episodesDownloading / series.statistics.totalEpisodes) * 100}%` }} className="bg-accent-primary h-full"></span>
                      <span style={{ width: `${(series.statistics.episodesMissing / series.statistics.totalEpisodes) * 100}%` }} className="bg-status-error h-full"></span>
                    </span>
                    <span>{series.statistics.episodesOnDisk} / {series.statistics.totalEpisodes}</span>
                  </span>
                ) : null}
              </div>
              {series.overview ? <p className="text-sm text-text-secondary">{series.overview}</p> : null}
              {series.path ? (
                <p className="text-xs text-text-secondary font-mono truncate" title={series.path}>{series.path}</p>
              ) : null}
              {series.sizeOnDisk != null && series.sizeOnDisk > 0 ? (
                <p className="text-xs text-text-muted">{formatBytes(series.sizeOnDisk)} on disk</p>
              ) : null}
            </div>
          </section>

          {/* Controls */}
          <section className="flex flex-wrap items-center gap-4 rounded-md border border-border-subtle bg-surface-1 p-4">
            <label className="flex items-center gap-2 text-sm">
              <input
                type="checkbox"
                ref={seriesMonitoredRef}
                checked={series.monitored}
                aria-label="Series Monitored"
                onChange={() => { void handleToggleSeriesMonitored(); }}
              />
              Monitored
            </label>

            <label className="flex items-center gap-2 text-sm" htmlFor="series-quality-profile">
              Quality Profile
              <select
                id="series-quality-profile"
                aria-label="Quality Profile"
                value={series.qualityProfileId ?? ''}
                onChange={event => { void handleQualityProfileChange(Number(event.target.value)); }}
                className="rounded-sm border border-border-subtle bg-surface-0 px-2 py-1 text-sm"
              >
                {qualityProfiles.map(p => (
                  <option key={p.id} value={p.id}>{p.name}</option>
                ))}
              </select>
            </label>

            <button
              type="button"
              className="rounded-sm border border-accent px-3 py-2 text-sm text-accent"
              onClick={handleAutoSearch}
            >
              Auto-Search
            </button>

            <button
              type="button"
              className="rounded-sm border border-accent px-3 py-2 text-sm text-accent"
              aria-label="Search"
              onClick={() => setSearchModal({ level: 'series' })}
            >
              Search
            </button>

            {editingPath ? (
              <div className="flex items-center gap-2">
                <input
                  type="text"
                  className="rounded-sm border border-border-subtle bg-surface-0 px-2 py-1 text-sm font-mono w-80"
                  value={pathInput}
                  onChange={e => setPathInput(e.target.value)}
                  placeholder="Folder path on disk"
                  aria-label="Folder path"
                  onKeyDown={e => { if (e.key === 'Enter') handleSavePathAndRescan(); if (e.key === 'Escape') setEditingPath(false); }}
                  autoFocus
                />
                <button type="button" className="rounded-sm border border-accent px-3 py-1.5 text-sm text-accent" onClick={handleSavePathAndRescan}>Save & Rescan</button>
                <button type="button" className="rounded-sm border border-border-subtle px-3 py-1.5 text-sm" onClick={() => setEditingPath(false)}>Cancel</button>
              </div>
            ) : (
              <div className="flex items-center gap-1">
                <button
                  type="button"
                  className="rounded-sm border border-border-subtle px-3 py-2 text-sm"
                  aria-label="Rescan Episodes"
                  onClick={() => { void handleRescan(); }}
                >
                  Rescan Episodes
                </button>
                <button
                  type="button"
                  className="rounded-sm border border-border-subtle px-2 py-2 text-sm"
                  aria-label="Change folder path"
                  title="Change folder path"
                  onClick={() => { setPathInput(series.path ?? ''); setEditingPath(true); }}
                >
                  ✎
                </button>
              </div>
            )}
          </section>

          {/* Manage: every button maps to a real route; destructive actions confirm the exact target. */}
          <ManageActionBar
            description="Housekeeping for this series: rescan disk, replace files, re-search wanted, and maintain subtitles."
            onResult={(actionId, result) => {
              if (actionId === 'preview-sidecars' && result && 'payload' in result) {
                const payload = result.payload as { matched: SidecarMatch[]; unmatched: string[] } | undefined;
                setSidecarPreview(payload ?? null);
              }
              if (actionId === 'apply-sidecars') {
                setSidecarPreview(null);
              }
            }}
            actions={[
              {
                id: 'rescan-series',
                label: 'Rescan series',
                description: 'Re-link episode files in this series folder',
                run: async () => {
                  const result = await manageApi.rescanSeries(series.id);
                  await load();
                  return {
                    message: `Rescan complete: ${result.episodeCount} episode(s) synced, ${result.filesLinked} file(s) linked`,
                  };
                },
              },
              {
                id: 'search-releases',
                label: 'Search releases / replace file',
                description: 'Open interactive release search to grab a different version',
                variant: 'primary',
                run: async () => {
                  setSearchModal({ level: 'series' });
                },
              },
              {
                id: 'research-wanted',
                label: 'Re-search wanted',
                description: 'Run the wanted auto-search for missing episodes',
                run: async () => {
                  const result = await manageApi.triggerAutoSearch(series.id, 'series');
                  if (!result.success) {
                    throw new Error(result.error || 'Automated search returned no release');
                  }
                  return { message: result.data?.release?.title
                    ? `Wanted search grabbed ${result.data.release.title}`
                    : 'Series wanted search started in the background' };
                },
              },
              ...(series.path
                ? []
                : [{
                    id: 'add-wanted',
                    label: 'Add to wanted',
                    description: 'Create a wanted record for a series that is not on disk',
                    disabled: !series.tvdbId || !series.year,
                    run: async () => {
                      await manageApi.addToWanted({
                        mediaType: 'TV' as const,
                        tvdbId: series.tvdbId,
                        title: series.title,
                        year: series.year ?? 0,
                        ...(series.qualityProfileId ? { qualityProfileId: series.qualityProfileId } : {}),
                      });
                      return { message: `"${series.title}" added to wanted` };
                    },
                  }]),
              {
                id: 'rescan-subtitles',
                label: 'Rescan subtitles',
                description: 'Scan every episode folder for subtitle files',
                run: async () => {
                  const result = await manageApi.scanSeriesSubtitles(series.id);
                  await loadSeriesSubtitleSummaries(series.id);
                  return {
                    message: `Subtitle scan complete: ${result.subtitlesFound} found, ${result.newSubtitles} new`,
                  };
                },
              },
              {
                id: 'preview-sidecars',
                label: 'Match orphaned subtitles',
                description: 'Preview Chinese sidecars named for an older release',
                run: async () => {
                  const result = await manageApi.matchSeriesSidecars(series.id);
                  const detail = result.matched.length > 0
                    ? result.matched.map((entry) => `${entry.from} -> ${entry.to}`).join('\n')
                    : result.unmatched.length > 0
                      ? result.unmatched.join('\n')
                      : undefined;
                  return {
                    message: result.matched.length > 0
                      ? `${result.matched.length} orphaned subtitle(s) can be copied`
                      : 'No orphaned Chinese subtitles to match',
                    ...(detail ? { detail } : {}),
                    payload: result,
                  };
                },
              },
              {
                id: 'apply-sidecars',
                label: sidecarPreview?.matched.length
                  ? `Apply ${sidecarPreview.matched.length} subtitle copy`
                  : 'Apply subtitle copies',
                description: 'Copy each previewed sidecar to the exact video stem',
                variant: 'primary',
                disabled: !sidecarPreview?.matched.length,
                run: async () => {
                  const result = await manageApi.matchSeriesSidecars(series.id, { apply: true });
                  // Re-scan so the newly copied sidecars become subtitle tracks immediately.
                  const scan = await manageApi.scanSeriesSubtitles(series.id);
                  await loadSeriesSubtitleSummaries(series.id);
                  return {
                    message: `${result.matched.length} subtitle file(s) copied, rescan found ${scan.subtitlesFound} (${scan.newSubtitles} new)`,
                  };
                },
              },
              {
                id: 'delete-series',
                label: 'Delete series',
                description: 'Remove this series from the library',
                variant: 'destructive',
                confirm: {
                  title: 'Delete series',
                  description: (
                    <div className="space-y-2">
                      <p>
                        Delete <strong>{series.title}</strong> from the library?
                      </p>
                      <p className="break-words font-mono text-xs text-text-muted">
                        {series.path ?? 'No path on disk'}
                      </p>
                      <label className="flex items-center gap-2 text-sm text-text-secondary">
                        <input
                          type="checkbox"
                          aria-label="Also delete files from disk"
                          checked={deleteFiles}
                          onChange={(event) => setDeleteFiles(event.target.checked)}
                        />
                        Also delete files from disk
                      </label>
                      <p className="text-xs text-text-muted">This cannot be undone.</p>
                    </div>
                  ),
                  confirmLabel: deleteFiles ? 'Delete series and files' : 'Delete series',
                },
                run: async () => {
                  await manageApi.deleteSeries(series.id, deleteFiles);
                  pushToast({
                    title: 'Deleted',
                    variant: 'success',
                    message: deleteFiles
                      ? `"${series.title}" removed and deleted from disk`
                      : `"${series.title}" removed from the library`,
                  });
                  navigate('/library/tv');
                  return {
                    message: deleteFiles
                      ? `"${series.title}" removed and deleted from disk`
                      : `"${series.title}" removed from the library`,
                  };
                },
              },
            ]}
          >
            <div className="space-y-1 text-xs text-text-secondary">
              <p>
                Recent playback Chinese-subtitle coverage:{' '}
                <span className="font-medium text-text-primary" data-testid="series-priority-coverage">
                  {priorityCoverageItems.length === 0
                    ? 'no episodes in the last 14 days'
                    : summarizePriorityCoverage(priorityCoverageItems)}
                </span>
              </p>
              {sidecarPreview ? (
                <div className="space-y-1" data-testid="series-sidecar-preview">
                  <p className="text-text-primary">
                    {sidecarPreview.matched.length} sidecar(s) ready to copy
                    {sidecarPreview.unmatched.length > 0
                      ? `, ${sidecarPreview.unmatched.length} unmatched`
                      : ''}
                  </p>
                  {sidecarPreview.matched.slice(0, 8).map((entry) => (
                    <p key={entry.from} className="break-all font-mono text-[11px] text-text-muted">
                      {entry.from} -&gt; {entry.to}
                    </p>
                  ))}
                  {sidecarPreview.unmatched.slice(0, 8).map((file) => (
                    <p key={file} className="break-all font-mono text-[11px] text-text-muted">
                      unmatched: {file}
                    </p>
                  ))}
                </div>
              ) : null}
            </div>
          </ManageActionBar>

          {/* Season list */}
          <section className="rounded-md border border-border-subtle bg-surface-1">
            <div className="flex items-center justify-between border-b border-border-subtle px-4 py-2">
              <span className="text-sm font-semibold text-text-primary">Seasons</span>
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  className="rounded-sm border border-border-subtle px-2 py-1 text-xs text-text-secondary hover:bg-surface-2"
                  onClick={() => { void handleRequestMissingSeasons(); }}
                >
                  Request missing seasons
                </button>
                <RowActionMenu label="Series actions">
                  <RowActionMenuItem onSelect={() => { void handleSearchSeriesSubtitles(); }}>
                    Search subtitles (all episodes)
                  </RowActionMenuItem>
                  <RowActionMenuItem onSelect={() => { void handleRequestMissingSeasons(); }}>
                    Request missing seasons
                  </RowActionMenuItem>
                </RowActionMenu>
              </div>
            </div>
            {series.seasons.map(season => (
              <div key={season.seasonNumber} className="border-b border-border-subtle last:border-b-0">
                {/* Season row — right-click opens the request menu (owner request 2026-11-28). */}
                <div
                  className="flex flex-wrap items-center gap-3 px-4 py-3"
                  onContextMenu={event => {
                    event.preventDefault();
                    setSeasonMenu({ x: event.clientX, y: event.clientY, seasonNumber: season.seasonNumber });
                  }}
                >
                  <button
                    type="button"
                    aria-label={`Expand Season ${season.seasonNumber}`}
                    className="flex min-w-0 basis-full items-center gap-2 text-left text-sm font-medium sm:basis-auto sm:flex-1"
                    onClick={() => toggleSeasonExpanded(season.seasonNumber)}
                  >
                    <span>{expandedSeasons.has(season.seasonNumber) ? '▼' : '▶'}</span>
                    Season {season.seasonNumber}
                    <span className="ml-2 flex min-w-0 flex-wrap items-center gap-3 text-xs text-text-secondary">
                      ({season.episodes.length} episodes)
                      {seasonSubtitleStatuses[season.seasonNumber] && seasonSubtitleStatuses[season.seasonNumber] !== 'none' ? (
                        <span className={`rounded-sm px-1.5 py-0.5 text-[10px] ${subtitleStatusBadgeClass(seasonSubtitleStatuses[season.seasonNumber]!)}`}>
                          {subtitleStatusLabel(seasonSubtitleStatuses[season.seasonNumber]!)}
                        </span>
                      ) : null}
                      {season.statistics && season.statistics.totalEpisodes > 0 ? (
                        <span className="w-16 h-1.5 bg-surface-2 rounded-full overflow-hidden flex">
                          <span style={{ width: `${(season.statistics.episodesOnDisk / season.statistics.totalEpisodes) * 100}%` }} className="bg-status-completed h-full"></span>
                          <span style={{ width: `${(season.statistics.episodesDownloading / season.statistics.totalEpisodes) * 100}%` }} className="bg-accent-primary h-full"></span>
                          <span style={{ width: `${(season.statistics.episodesMissing / season.statistics.totalEpisodes) * 100}%` }} className="bg-status-error h-full"></span>
                        </span>
                      ) : null}
                    </span>
                  </button>
                  <button
                    type="button"
                    className="rounded-sm border border-border-subtle px-2 py-1 text-xs text-text-secondary"
                    aria-label={`Search Season ${season.seasonNumber}`}
                    onClick={() => setSearchModal({ level: 'season', season: season.seasonNumber })}
                  >
                    Search
                  </button>
                  <RowActionMenu label={`Season ${season.seasonNumber} actions`}>
                    <RowActionMenuItem
                      variant="primary"
                      onSelect={() => { void handleRequestSeason(season.seasonNumber); }}
                    >
                      Request missing episodes
                    </RowActionMenuItem>
                    <RowActionMenuItem onSelect={() => { void handleSearchSeasonSubtitles(season.seasonNumber); }}>
                      Search subtitles
                    </RowActionMenuItem>
                  </RowActionMenu>
                  <button
                    type="button"
                    className="rounded-sm border border-border-subtle px-2 py-1 text-xs text-text-secondary disabled:opacity-50"
                    aria-label={`Search Subtitles Season ${season.seasonNumber}`}
                    disabled={searchingSubtitlesSeason === season.seasonNumber}
                    onClick={() => { void handleSearchSeasonSubtitles(season.seasonNumber); }}
                  >
                    {searchingSubtitlesSeason === season.seasonNumber ? 'Searching...' : 'Sub Search'}
                  </button>
                  <label className="flex items-center gap-1 text-xs text-text-secondary">
                    <input
                      type="checkbox"
                      checked={season.monitored ?? false}
                      aria-label={`Season ${season.seasonNumber} Monitored`}
                      onChange={() => { void handleToggleSeasonMonitored(season.seasonNumber, season.monitored ?? false); }}
                    />
                    Monitored
                  </label>
                </div>

                {/* Episode list (expanded) */}
                {expandedSeasons.has(season.seasonNumber) && (
                  <ul className="bg-surface-0 py-2">
                    {season.episodes.map(ep => {
                      const episodeSummary = episodeSubtitleSummaries[ep.id];

                      return (
                        <li
                          key={ep.id}
                          className="flex flex-wrap items-center gap-3 px-6 py-2 text-sm"
                          onContextMenu={event => {
                            event.preventDefault();
                            setEpisodeMenu({
                              x: event.clientX,
                              y: event.clientY,
                              episodeId: ep.id,
                              episodeNumber: ep.episodeNumber,
                            });
                          }}
                        >
                          <span className="w-16 flex-shrink-0 text-xs text-text-secondary font-mono">
                            S{String(ep.seasonNumber).padStart(2, '0')}E{String(ep.episodeNumber).padStart(2, '0')}
                          </span>
                          <span className="flex min-w-0 flex-1 flex-wrap items-center gap-2">
                            {ep.title}
                            {(() => {
                              const chip = watchChip(ep.playbackState);
                              return chip ? (
                                <span className={`rounded-sm px-1.5 py-0.5 text-[10px] font-medium tracking-wide ${chip.className}`}>
                                  {chip.label}
                                </span>
                              ) : null;
                            })()}
                            {ep.isDownloading ? (
                              <span className="rounded-sm bg-accent-primary/20 px-1.5 py-0.5 text-[10px] text-accent-primary font-medium tracking-wide">Downloading</span>
                            ) : ep.hasFile ? (
                              <span className="rounded-sm bg-status-completed/20 px-1.5 py-0.5 text-[10px] text-status-completed font-medium tracking-wide">Available</span>
                            ) : ep.monitored ? (
                              <span className="rounded-sm bg-status-error/20 px-1.5 py-0.5 text-[10px] text-status-error font-medium tracking-wide">Missing</span>
                            ) : (
                              <span className="rounded-sm bg-surface-2 px-1.5 py-0.5 text-[10px] text-text-secondary font-medium tracking-wide">Unmonitored</span>
                            )}
                            {episodeSummary ? (
                              <span className={`rounded-sm px-1.5 py-0.5 text-[10px] ${subtitleStatusBadgeClass(episodeSummary.status)}`}>
                                {subtitleStatusLabel(episodeSummary.status)}
                              </span>
                            ) : null}
                            {episodeSummary?.availableLanguages.slice(0, 3).map(code => (
                              <LanguageBadge key={`episode-${ep.id}-available-${code}`} languageCode={code} variant="available" />
                            ))}
                            {episodeSummary?.missingLanguages.slice(0, 3).map(code => (
                              <LanguageBadge key={`episode-${ep.id}-missing-${code}`} languageCode={code} variant="missing" />
                            ))}
                          </span>
                          {ep.airDateUtc ? (
                            <span className="text-xs text-text-secondary">
                              {new Date(ep.airDateUtc).toLocaleDateString()}
                            </span>
                          ) : null}
                          <button
                            type="button"
                            className="rounded-sm border border-border-subtle px-2 py-0.5 text-xs text-text-secondary flex-shrink-0"
                            aria-label={`Search S${String(ep.seasonNumber).padStart(2, '0')}E${String(ep.episodeNumber).padStart(2, '0')}`}
                            onClick={() => setSearchModal({
                              level: 'episode',
                              season: ep.seasonNumber,
                              episode: ep.episodeNumber,
                            })}
                          >
                            Search
                          </button>
                          <button
                            type="button"
                            className="rounded-sm border border-border-subtle px-2 py-0.5 text-xs text-text-secondary flex-shrink-0"
                            aria-label={`Manual subtitles S${String(ep.seasonNumber).padStart(2, '0')}E${String(ep.episodeNumber).padStart(2, '0')}`}
                            onClick={() => setSelectedSubtitleEpisodeId(ep.id)}
                          >
                            Subtitles
                          </button>
                          <label className="flex items-center gap-1 text-xs text-text-secondary flex-shrink-0">
                            <input
                              type="checkbox"
                              checked={ep.monitored}
                              aria-label={`S${String(ep.seasonNumber).padStart(2, '0')}E${String(ep.episodeNumber).padStart(2, '0')} Monitored`}
                              onChange={() => { void handleToggleEpisodeMonitored(ep.id, ep.seasonNumber, ep.monitored); }}
                            />
                            Monitored
                          </label>
                          {/* Episode subtitle inventory */}
                          {(episodeSubtitleTracks[ep.id]?.length > 0 || episodeSubtitleSummaries[ep.id]?.missingLanguages.length > 0) && (
                            <div className="col-span-full mt-2">
                              <SubtitleTrackList
                                tracks={episodeSubtitleTracks[ep.id] ?? []}
                                missingLanguages={episodeSubtitleSummaries[ep.id]?.missingLanguages ?? []}
                                onSearch={() => setSelectedSubtitleEpisodeId(ep.id)}
                                onDelete={(trackId) => { void handleDeleteEpisodeSubtitle(ep.id, trackId); }}
                                className="text-xs"
                              />
                            </div>
                          )}
                        </li>
                      );
                    })}
                  </ul>
                )}
              </div>
            ))}
          </section>
        </>
      ) : null}

      {searchModal && series && (
        <SeriesInteractiveSearchModal
          isOpen
          onClose={() => setSearchModal(null)}
          seriesId={series.id}
          seriesTitle={series.title}
          initialLevel={searchModal.level}
          initialSeason={searchModal.season}
          initialEpisode={searchModal.episode}
        />
      )}
      {selectedSubtitleEpisodeId !== null ? (
        <ManualSearchModal
          isOpen
          episodeId={selectedSubtitleEpisodeId}
          onClose={() => {
            setSelectedSubtitleEpisodeId(null);
            if (series) {
              void loadSeriesSubtitleSummaries(series.id);
            }
          }}
        />
      ) : null}


          {episodeMenu ? (
            <ContextMenu
              label={`Episode ${episodeMenu.episodeNumber} actions`}
              state={episodeMenu}
              onClose={() => setEpisodeMenu(null)}
            >
              <ContextMenuItem
                variant="primary"
                onSelect={() => {
                  const { episodeId, episodeNumber } = episodeMenu;
                  setEpisodeMenu(null);
                  void handleSearchEpisodeSubtitles(episodeId, episodeNumber);
                }}
              >
                Search subtitles
              </ContextMenuItem>
            </ContextMenu>
          ) : null}
          {seasonMenu ? (
            <ContextMenu
              label={`Season ${seasonMenu.seasonNumber} actions`}
              state={seasonMenu}
              onClose={() => setSeasonMenu(null)}
            >
              <ContextMenuItem
                variant="primary"
                onSelect={() => { const n = seasonMenu.seasonNumber; setSeasonMenu(null); void handleRequestSeason(n); }}
              >
                Request missing episodes
              </ContextMenuItem>
              <ContextMenuItem
                onSelect={() => { const n = seasonMenu.seasonNumber; setSeasonMenu(null); void handleSearchSeasonSubtitles(n); }}
              >
                Search subtitles
              </ContextMenuItem>
              <ContextMenuItem
                onSelect={() => { const n = seasonMenu.seasonNumber; setSeasonMenu(null); setSearchModal({ level: 'season', season: n }); }}
              >
                Search releases…
              </ContextMenuItem>
            </ContextMenu>
          ) : null}
          <SimilarTitlesSection
            heading="More like this"
            items={similarTitles}
            isLoading={similarLoading}
            error={similarError}
            onSearchTitle={(item) => navigate(`/search?q=${encodeURIComponent(item.title)}`)}
          />
    </RouteScaffold>
  );
}
