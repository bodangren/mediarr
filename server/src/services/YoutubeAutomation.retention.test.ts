import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import Database from 'better-sqlite3';
import { drizzle, type BetterSQLite3Database } from 'drizzle-orm/better-sqlite3';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import * as schema from '../db/schema';
import { runRetention } from './YoutubeAutomation';

type Db = BetterSQLite3Database<typeof schema>;
const REPO_ROOT = path.resolve(import.meta.dirname, '../../..');

function makeDb(): Db {
  const sqlite = new Database(':memory:');
  sqlite.exec('PRAGMA foreign_keys = ON;');
  const journal = JSON.parse(
    fs.readFileSync(path.join(REPO_ROOT, 'drizzle', 'meta', '_journal.json'), 'utf8'),
  ) as { entries: Array<{ tag: string }> };
  for (const entry of journal.entries) {
    const sql = fs.readFileSync(path.join(REPO_ROOT, 'drizzle', `${entry.tag}.sql`), 'utf8');
    for (const statement of sql.split('--> statement-breakpoint')) {
      const trimmed = statement.trim();
      if (trimmed) sqlite.exec(trimmed);
    }
  }
  return drizzle(sqlite, { schema });
}

let counter = 0;
function insertSubscription(db: Db, options: Record<string, unknown>): number {
  counter += 1;
  const row = db.insert(schema.youtubeSubscriptions).values({
    kind: 'CHANNEL',
    url: `https://www.youtube.com/@retention-${counter}`,
    externalId: `retention-${counter}`,
    options,
  }).returning({ id: schema.youtubeSubscriptions.id }).get();
  if (!row) throw new Error('subscription insert failed');
  return row.id;
}

function insertVideo(
  db: Db,
  values: Partial<typeof schema.youtubeVideos.$inferInsert> & { title: string },
): void {
  counter += 1;
  db.insert(schema.youtubeVideos).values({
    videoId: `retention-${counter}`,
    source: 'SUBSCRIPTION',
    status: 'AVAILABLE',
    ...values,
  }).run();
}

describe('runRetention — viewed podcasts leave on the daily pass', () => {
  let db: Db;
  let configDir: string;

  beforeEach(() => {
    db = makeDb();
    configDir = fs.mkdtempSync(path.join(os.tmpdir(), 'youtube-retention-'));
  });

  afterEach(() => {
    fs.rmSync(configDir, { recursive: true, force: true });
  });

  it('retires by publish age and still retires a viewed podcast immediately', async () => {
    const podcastId = insertSubscription(db, { podcast: true, keepLatest: 3 });
    const plainId = insertSubscription(db, {});
    const now = Date.now();
    const eightDaysAgo = new Date(now - 8 * 24 * 60 * 60 * 1000);
    insertVideo(db, {
      subscriptionId: podcastId,
      title: 'Podcast just watched',
      path: '/data/Youtube/Podcast/just-watched.mp4',
      isWatched: true,
      watchedAt: new Date(now - 60_000),
      publishedAt: new Date(now - 60_000),
    });
    insertVideo(db, {
      subscriptionId: podcastId,
      title: 'Podcast not watched yet',
      path: '/data/Youtube/Podcast/unwatched.mp4',
      isWatched: false,
      publishedAt: new Date(now - 60_000),
    });
    insertVideo(db, {
      subscriptionId: plainId,
      title: 'Plain channel just watched',
      path: '/data/Youtube/Channel/just-watched.mp4',
      isWatched: true,
      watchedAt: new Date(now - 60_000),
      publishedAt: new Date(now - 60_000),
    });
    insertVideo(db, {
      subscriptionId: plainId,
      title: 'Plain channel watched a week ago',
      path: '/data/Youtube/Channel/week-old.mp4',
      isWatched: true,
      watchedAt: eightDaysAgo,
      publishedAt: eightDaysAgo,
    });

    const receipt = await runRetention(db, {
      configDir,
      mediaRoot: '/data/Youtube',
      quarantineRoot: '/data/Youtube/_quarantine',
      dryRun: true,
    });

    expect(receipt.candidates).toBe(2);
    expect(receipt.moved).toHaveLength(2);
    const receiptFile = path.join(configDir, 'youtube-retention-receipts.jsonl');
    const lines = fs.readFileSync(receiptFile, 'utf8').trim().split('\n');
    expect(JSON.parse(lines[0]!)).toMatchObject({ dryRun: true, candidates: 2, retentionDays: 7 });
  });
});
