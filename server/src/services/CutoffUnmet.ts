/**
 * Cutoff-unmet comparison (owner console #6, 2026-12-20; review #19).
 *
 * A quality profile stores `cutoff` as an index into its `items` array (e.g. HD-1080p: cutoff 9 ->
 * HDTV-1080p, resolution 1080). A title's file is cutoff-unmet when its parsed resolution is
 * strictly below the cutoff item's resolution. Files whose quality is unknown (empty on many
 * legacy rows) are NOT flagged: the data cannot prove they are below the cutoff.
 */
const RESOLUTION = /(\d{3,4})p/i;

export interface QualityProfileLike {
  cutoff?: number | null;
  items?: unknown;
}

export interface CutoffComparison {
  unmet: boolean;
  current: string;
  cutoff: string;
}

export function qualityResolution(text: unknown): number {
  if (typeof text !== 'string') return 0;
  const match = RESOLUTION.exec(text);
  return match ? Number(match[1]) : 0;
}

export function cutoffOf(profile: QualityProfileLike | null | undefined): { resolution: number; name: string } {
  if (!profile) return { resolution: 0, name: 'Unknown' };
  const items = Array.isArray(profile.items) ? (profile.items as Array<any>) : [];
  const index = Number.isInteger(profile.cutoff) ? Number(profile.cutoff) : 0;
  const item = items[index];
  const resolution = Number(item?.quality?.resolution ?? 0);
  const name = typeof item?.quality?.name === 'string' && item.quality.name.length > 0
    ? item.quality.name
    : 'Unknown';
  return { resolution: Number.isFinite(resolution) ? resolution : 0, name };
}

export function isCutoffUnmet(
  fileQuality: unknown,
  profile: QualityProfileLike | null | undefined,
): CutoffComparison {
  const { resolution: cutoffResolution, name: cutoffName } = cutoffOf(profile);
  const current = typeof fileQuality === 'string' && fileQuality.trim().length > 0
    ? fileQuality.trim()
    : 'Unknown';
  const fileResolution = qualityResolution(current);
  const unmet = cutoffResolution > 0 && fileResolution > 0 && fileResolution < cutoffResolution;
  return { unmet, current, cutoff: cutoffName };
}

/** The file that counts for a title: the highest-resolution variant (ties keep the first). */
export function pickBestVariant<T extends { quality?: string | null }>(variants: T[]): T | null {
  let best: T | null = null;
  let bestResolution = -1;
  for (const variant of variants) {
    const resolution = qualityResolution(variant.quality);
    if (resolution > bestResolution) {
      best = variant;
      bestResolution = resolution;
    }
  }
  return best;
}
