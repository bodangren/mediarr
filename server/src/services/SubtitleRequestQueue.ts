import { appendFile, mkdir, readFile } from 'node:fs/promises';
import path from 'node:path';

/**
 * Subtitles are acquired by the operator through the zimuku browser SOP — provider APIs were
 * deliberately removed (owner directive 2026-11-11). A client "Search subtitles" action therefore
 * must not call the dead provider automation: it queues a durable **request** that the operator run
 * consumes and resolves (DONE/FAILED with the placed sidecar).
 *
 * The queue is a JSONL file under /config so it survives restarts and is readable by scheduled
 * operator runs without going through the REST API.
 */
export interface SubtitleRequestTarget {
  mediaType: 'MOVIE' | 'EPISODE' | 'SERIES' | 'SEASON' | 'COLLECTION';
  movieId?: number | undefined;
  seriesId?: number | undefined;
  seasonNumber?: number | undefined;
  episodeId?: number | undefined;
  collectionId?: number | undefined;
  title?: string | undefined;
  variantIds: number[];
}

export interface SubtitleRequestResult {
  requested: number;
  deduped: boolean;
  file: string;
}

interface SubtitleRequestLine extends SubtitleRequestTarget {
  id: string;
  at: string;
  state: 'PENDING' | 'DONE' | 'FAILED';
  note?: string | undefined;
}

const TARGET_KEYS = ['mediaType', 'movieId', 'seriesId', 'seasonNumber', 'episodeId', 'collectionId'] as const;

function targetKey(target: SubtitleRequestTarget): string {
  return TARGET_KEYS.map((key) => `${key}=${target[key] ?? ''}`).join('|');
}

export class SubtitleRequestQueue {
  constructor(private readonly filePath: string) {}

  get file(): string {
    return this.filePath;
  }

  async request(target: SubtitleRequestTarget): Promise<SubtitleRequestResult> {
    const pending = await this.pendingLines();
    const key = targetKey(target);
    const duplicate = pending.some((line) => targetKey(line) === key);
    if (duplicate) {
      return { requested: 0, deduped: true, file: this.filePath };
    }
    const line: SubtitleRequestLine = {
      id: `${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`,
      at: new Date().toISOString(),
      state: 'PENDING',
      ...target,
    };
    await mkdir(path.dirname(this.filePath), { recursive: true });
    await appendFile(this.filePath, `${JSON.stringify(line)}\n`, 'utf8');
    return { requested: Math.max(1, target.variantIds.length), deduped: false, file: this.filePath };
  }

  /**
   * Pending requests with latest-line-wins semantics: the operator resolves a request by appending a
   * line with the same `id` and `state: DONE|FAILED`, so the earlier PENDING line for that id must no
   * longer count.
   */
  async pendingLines(): Promise<SubtitleRequestLine[]> {
    try {
      const raw = await readFile(this.filePath, 'utf8');
      const latestById = new Map<string, SubtitleRequestLine>();
      for (const line of raw.split('\n')) {
        if (line.trim().length === 0) continue;
        let parsed: SubtitleRequestLine | null = null;
        try {
          parsed = JSON.parse(line) as SubtitleRequestLine;
        } catch {
          continue;
        }
        if (parsed && typeof parsed.id === 'string') latestById.set(parsed.id, parsed);
      }
      return [...latestById.values()].filter((line) => line.state === 'PENDING');
    } catch {
      return [];
    }
  }
}
