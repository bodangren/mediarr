import fs from 'node:fs';
import path from 'node:path';
import Database from 'better-sqlite3';
import { drizzle, type BetterSQLite3Database } from 'drizzle-orm/better-sqlite3';
import Fastify, { type FastifyInstance } from 'fastify';
import { afterEach, beforeEach, describe, expect, it } from 'vitest';
import * as schema from '../../db/schema';
import { registerApiErrorHandler } from '../errors';
import type { ApiDependencies } from '../types';
import { registerTagRoutes } from './tagRoutes';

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

// Owner console #6 (2026-12-20; review #2.2): the SPA's tagsApi had no backend storage or routes.
describe('Tags routes', () => {
  let db: Db;
  let app: FastifyInstance;

  beforeEach(() => {
    db = makeDb();
    app = Fastify({ logger: false });
    app.setErrorHandler((error, request, reply) => registerApiErrorHandler(request, reply, error));
    registerTagRoutes(app, { prisma: { drizzle: db } } as unknown as ApiDependencies);
  });

  afterEach(async () => {
    await app.close();
  });

  it('creates, lists, updates and deletes a tag', async () => {
    const created = await app.inject({
      method: 'POST',
      url: '/api/tags',
      payload: { label: '4K', color: '#22c55e' },
    });
    expect(created.statusCode).toBe(201);
    expect(created.json().data).toEqual({
      id: 1,
      label: '4K',
      color: '#22c55e',
      indexerIds: [],
      applicationIds: [],
      downloadClientIds: [],
    });

    const list = await app.inject({ method: 'GET', url: '/api/tags' });
    expect(list.json().data).toHaveLength(1);

    const updated = await app.inject({
      method: 'PUT',
      url: '/api/tags/1',
      payload: { label: 'UHD', color: '#000000' },
    });
    expect(updated.statusCode).toBe(200);
    expect(updated.json().data).toMatchObject({ id: 1, label: 'UHD', color: '#000000' });

    const duplicate = await app.inject({
      method: 'POST',
      url: '/api/tags',
      payload: { label: 'UHD' },
    });
    expect(duplicate.statusCode).toBe(409);

    const details = await app.inject({ method: 'GET', url: '/api/tags/1/details' });
    expect(details.json().data).toEqual({
      tag: { id: 1, label: 'UHD', color: '#000000' },
      indexers: [],
      applications: [],
      downloadClients: [],
    });

    const removed = await app.inject({ method: 'DELETE', url: '/api/tags/1' });
    expect(removed.statusCode).toBe(200);
    expect(removed.json().data).toEqual({ id: 1 });
    expect((await app.inject({ method: 'GET', url: '/api/tags' })).json().data).toEqual([]);
  });

  it('replaces assignments per target type and keeps the other types', async () => {
    await app.inject({ method: 'POST', url: '/api/tags', payload: { label: 'Fast' } });

    const first = await app.inject({
      method: 'PUT',
      url: '/api/tags/1/assignments',
      payload: { indexerIds: [5, 7], downloadClientIds: [2] },
    });
    expect(first.statusCode).toBe(200);
    expect(first.json().data).toEqual({
      id: 1,
      label: 'Fast',
      color: '#808080',
      indexerIds: [5, 7],
      applicationIds: [],
      downloadClientIds: [2],
    });

    const second = await app.inject({
      method: 'PUT',
      url: '/api/tags/1/assignments',
      payload: { indexerIds: [9] },
    });
    expect(second.json().data).toMatchObject({
      indexerIds: [9],
      downloadClientIds: [2],
      applicationIds: [],
    });

    const cleared = await app.inject({
      method: 'PUT',
      url: '/api/tags/1/assignments',
      payload: { indexerIds: [], downloadClientIds: [] },
    });
    expect(cleared.json().data).toMatchObject({ indexerIds: [], downloadClientIds: [] });
  });

  it('validates input and 404s for unknown tags', async () => {
    expect((await app.inject({ method: 'POST', url: '/api/tags', payload: { color: '#ffffff' } })).statusCode).toBe(422);
    expect((await app.inject({ method: 'POST', url: '/api/tags', payload: { label: 'x', color: 'green' } })).statusCode).toBe(422);
    await app.inject({ method: 'POST', url: '/api/tags', payload: { label: 'T' } });
    expect((await app.inject({ method: 'PUT', url: '/api/tags/999', payload: { label: 'Ghost' } })).statusCode).toBe(404);
    expect((await app.inject({ method: 'DELETE', url: '/api/tags/999' })).statusCode).toBe(404);
    expect((await app.inject({ method: 'GET', url: '/api/tags/999/details' })).statusCode).toBe(404);
    expect((await app.inject({ method: 'PUT', url: '/api/tags/1/assignments', payload: { indexerIds: 'nope' } })).statusCode).toBe(422);
    expect((await app.inject({ method: 'PUT', url: '/api/tags/abc', payload: { label: 'x' } })).statusCode).toBe(422);
  });
});
