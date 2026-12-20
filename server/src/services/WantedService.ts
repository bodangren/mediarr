/**
 * Service to manage the "Wanted" list of missing monitored episodes.
 */
import { isCutoffUnmet, pickBestVariant } from './CutoffUnmet';

export class WantedService {
  constructor(private readonly prisma: any) {}

  /**
   * Gets a list of monitored episodes that do not have a file path.
   */
  async getMissingEpisodes(): Promise<any[]> {
    return this.prisma.episode.findMany({
      where: {
        path: null,
        monitored: true,
        series: { monitored: true }
      },
      include: {
        series: true
      },
      orderBy: {
        airDateUtc: 'desc'
      }
    });
  }

  /**
   * Gets a list of monitored episodes whose existing file is below their series' quality-profile
   * cutoff (owner console #6, 2026-12-20; review #19 — this used to alias getMissingEpisodes).
   * The real HTTP routes use services/CutoffUnmet.ts directly; this method shares that comparison.
   */
  async getCutoffUnmetEpisodes(): Promise<any[]> {
    const episodes = await this.prisma.episode.findMany({
      where: { path: { not: null }, monitored: true, series: { monitored: true } },
      include: { series: true, fileVariants: true },
    });
    const profiles = (await this.prisma.qualityProfile?.findMany?.()) ?? [];
    const byId = new Map<number, any>(profiles.map((profile: any) => [profile.id, profile] as [number, any]));
    return episodes.filter((episode: any) => {
      const files = Array.isArray(episode.fileVariants) ? episode.fileVariants : [];
      const best = pickBestVariant(files);
      return best !== null && isCutoffUnmet(best.quality, byId.get(episode.series?.qualityProfileId)).unmet;
    });
  }
}
