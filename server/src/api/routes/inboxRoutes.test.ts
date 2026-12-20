import fs from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';
import { drizzle, type BetterSQLite3Database } from 'drizzle-orm/better-sqlite3';
import Fastify, { type FastifyInstance } from 'fastify';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import * as schema from '../../db/schema';
import { ActivityEventRepository } from '../../repositories/ActivityEventRepository';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerInboxRoutes } from './inboxRoutes';

type Db = BetterSQLite3Database<typeof schema>;
const REPO_ROOT = path.resolve(import.meta.dirname, '../../../..');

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

// Owner console #6 (2026-12-20; review #22): the owner inbox is a derived feed of recent failure
// ActivityEvents (SEARCH_EXECUTED noise excluded) with read state in OwnerInboxRead.
describe('Owner notification inbox', () => {
  let db: Db;
  let repo: ActivityEventRepository;
  let app: FastifyInstance;

  beforeEach(() => {
    db = makeDb();
    repo = new ActivityEventRepository({ drizzle: db } as never);
    app = Fastify({ logger: false });
    app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
    registerInboxRoutes(app, {
      prisma: { drizzle: db },
      activityEventRepository: repo,
    } as unknown as ApiDependencies);
  });

  afterEach(async () => {
    await app.close();
  });

  it('lists recent non-search failures, exposes unread state and marks one read', async () => {
    await repo.create({
      eventType: 'IMPORT_FAILED',
      sourceModule: 'import-manager',
      summary: 'Import failed: bad file',
      success: false,
    });
    await repo.create({
      eventType: 'SEARCH_EXECUTED',
      sourceModule: 'search',
      summary: 'Search failed (noise)',
      success: false,
    });
    await repo.create({
      eventType: 'MOVIE_IMPORTED',
      sourceModule: 'import-manager',
      summary: 'Imported movie X',
      success: true,
    });

    const first = await app.inject({ method: 'GET', url: '/api/notifications/inbox' });
    expect(first.statusCode).toBe(200);
    const data = first.json().data;
    expect(data.items).toHaveLength(1);
    expect(data.items[0]).toMatchObject({
      title: 'Import failed',
      message: 'Import failed: bad file',
      level: 'error',
      eventType: 'IMPORT_FAILED',
      readAt: null,
    });
    expect(data.unreadCount).toBe(1);

    const id = data.items[0].id as number;
    const read = await app.inject({ method: 'POST', url: `/api/notifications/inbox/${id}/read` });
    expect(read.statusCode).toBe(200);
    expect(read.json().data.id).toBe(id);
    expect(typeof read.json().data.readAt).toBe('string');

    const after = await app.inject({ method: 'GET', url: '/api/notifications/inbox' });
    expect(after.json().data.unreadCount).toBe(0);
    expect(after.json().data.items[0].readAt).not.toBeNull();

    const unreadOnly = await app.inject({ method: 'GET', url: '/api/notifications/inbox?unreadOnly=true' });
    expect(unreadOnly.json().data.items).toEqual([]);
  });

  it('read-all marks every pending item; unknown and invalid ids are 404/422', async () => {
    await repo.create({ eventType: 'IMPORT_FAILED', sourceModule: 'import-manager', summary: 'Fail A', success: false });
    await repo.create({ eventType: 'IMPORT_FAILED', sourceModule: 'import-manager', summary: 'Fail B', success: false });

    const all = await app.inject({ method: 'POST', url: '/api/notifications/inbox/read-all' });
    expect(all.statusCode).toBe(200);
    expect(all.json().data).toEqual({ marked: 2, unreadCount: 0 });
    const list = await app.inject({ method: 'GET', url: '/api/notifications/inbox' });
    expect(list.json().data.unreadCount).toBe(0);
    expect(list.json().data.items).toHaveLength(2);
    expect(list.json().data.items.every((item: { readAt: string | null }) => item.readAt !== null)).toBe(true);

    const unknown = await app.inject({ method: 'POST', url: '/api/notifications/inbox/999999/read' });
    expect(unknown.statusCode).toBe(404);
    const invalid = await app.inject({ method: 'POST', url: '/api/notifications/inbox/abc/read' });
    expect(invalid.statusCode).toBe(422);
  });

  it('ignores failures older than the 30-day inbox window', async () => {
    await repo.create({
      eventType: 'IMPORT_FAILED',
      sourceModule: 'import-manager',
      summary: 'Old failure',
      success: false,
      occurredAt: new Date(Date.now() - 40 * 24 * 60 * 60 * 1000),
    });
    const list = await app.inject({ method: 'GET', url: '/api/notifications/inbox' });
    expect(list.json().data.items).toEqual([]);
    expect(list.json().data.unreadCount).toBe(0);
  });
});
