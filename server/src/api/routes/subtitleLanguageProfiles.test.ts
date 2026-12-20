import fs from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';
import { drizzle, type BetterSQLite3Database } from 'drizzle-orm/better-sqlite3';
import Fastify, { type FastifyInstance } from 'fastify';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import * as schema from '../../db/schema';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerSubtitleRoutes } from './subtitleRoutes';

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

// Owner console #6 (2026-12-20; review #18): the SPA's /api/subtitles/language-profiles CRUD had no
// backend and no profile table; the Movie/Series rows only carried a dangling languageProfileId.
describe('Subtitle language profiles', () => {
  let db: Db;
  let app: FastifyInstance;

  beforeEach(() => {
    db = makeDb();
    app = Fastify({ logger: false });
    app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
    registerSubtitleRoutes(app, { prisma: { drizzle: db } } as unknown as ApiDependencies);
  });

  afterEach(async () => {
    await app.close();
  });

  it('creates, lists, updates and deletes a profile with its languages', async () => {
    const created = await app.inject({
      method: 'POST',
      url: '/api/subtitles/language-profiles',
      payload: {
        name: 'English + Chinese',
        languages: [
          { languageCode: 'en', score: 90 },
          { languageCode: 'zh', isForced: false, isHi: false, audioExclude: false, score: 80 },
        ],
        cutoff: 80,
        upgradeAllowed: true,
      },
    });
    expect(created.statusCode).toBe(201);
    const row = created.json().data;
    expect(row).toMatchObject({ id: 1, name: 'English + Chinese', cutoff: 80, upgradeAllowed: true });
    expect(row.languages).toEqual([
      { languageCode: 'en', isForced: false, isHi: false, audioExclude: false, score: 90 },
      { languageCode: 'zh', isForced: false, isHi: false, audioExclude: false, score: 80 },
    ]);

    const list = await app.inject({ method: 'GET', url: '/api/subtitles/language-profiles' });
    expect(list.statusCode).toBe(200);
    expect(list.json().data).toHaveLength(1);

    const updated = await app.inject({
      method: 'PUT',
      url: '/api/subtitles/language-profiles/1',
      payload: { name: 'English only', cutoff: null, upgradeAllowed: false, languages: [{ languageCode: 'en' }] },
    });
    expect(updated.statusCode).toBe(200);
    expect(updated.json().data).toMatchObject({
      id: 1,
      name: 'English only',
      cutoff: null,
      upgradeAllowed: false,
    });
    expect(updated.json().data.languages).toEqual([
      { languageCode: 'en', isForced: false, isHi: false, audioExclude: false, score: null },
    ]);

    const removed = await app.inject({ method: 'DELETE', url: '/api/subtitles/language-profiles/1' });
    expect(removed.statusCode).toBe(200);
    expect(removed.json().data).toEqual({ success: true, id: 1 });
    const after = await app.inject({ method: 'GET', url: '/api/subtitles/language-profiles' });
    expect(after.json().data).toEqual([]);
  });

  it('validates the body and rejects duplicate names and unknown ids', async () => {
    const noName = await app.inject({
      method: 'POST',
      url: '/api/subtitles/language-profiles',
      payload: { languages: [] },
    });
    expect(noName.statusCode).toBe(422);

    const badLang = await app.inject({
      method: 'POST',
      url: '/api/subtitles/language-profiles',
      payload: { name: 'Broken', languages: [{ isForced: true }] },
    });
    expect(badLang.statusCode).toBe(422);

    const first = await app.inject({
      method: 'POST',
      url: '/api/subtitles/language-profiles',
      payload: { name: 'Default', languages: [{ languageCode: 'en' }] },
    });
    expect(first.statusCode).toBe(201);
    const duplicate = await app.inject({
      method: 'POST',
      url: '/api/subtitles/language-profiles',
      payload: { name: 'Default', languages: [] },
    });
    expect(duplicate.statusCode).toBe(409);

    const second = await app.inject({
      method: 'POST',
      url: '/api/subtitles/language-profiles',
      payload: { name: 'Other', languages: [] },
    });
    const clash = await app.inject({
      method: 'PUT',
      url: `/api/subtitles/language-profiles/${second.json().data.id}`,
      payload: { name: 'Default' },
    });
    expect(clash.statusCode).toBe(409);

    const unknownPut = await app.inject({
      method: 'PUT',
      url: '/api/subtitles/language-profiles/999',
      payload: { name: 'Ghost' },
    });
    expect(unknownPut.statusCode).toBe(404);
    const unknownDelete = await app.inject({ method: 'DELETE', url: '/api/subtitles/language-profiles/999' });
    expect(unknownDelete.statusCode).toBe(404);
  });
});
