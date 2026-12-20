/**
 * Tags (owner console #6, 2026-12-20; review #2.2).
 *
 * The SPA's tagsApi calls GET/POST/PUT/DELETE /api/tags, GET /api/tags/:id/details and
 * PUT /api/tags/:id/assignments, but the server registered none of them and there was no Tag
 * table. A tag is {id, label, color, indexerIds, applicationIds, downloadClientIds}; assignments
 * live in TagAssignment (tagId, targetType, targetId). There is no Applications table in this
 * codebase, so applicationIds/details.applications stay empty unless that domain is added.
 */
import type { FastifyInstance } from 'fastify';
import { and, asc, eq, inArray } from 'drizzle-orm';
import * as schema from '../../db/schema';
import { ConflictError, NotFoundError, ValidationError } from '../../errors/domainErrors';
import { sendSuccess } from '../contracts';
import { parseIdParam } from '../routeUtils';
import type { ApiDependencies } from '../types';

type TargetType = 'indexer' | 'application' | 'downloadClient';
const TARGET_TYPES: TargetType[] = ['indexer', 'application', 'downloadClient'];

function normalizeLabel(value: unknown): string | undefined {
  if (value === undefined) return undefined;
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new ValidationError('label must be a non-empty string');
  }
  return value.trim();
}

function normalizeColor(value: unknown): string | undefined {
  if (value === undefined) return undefined;
  if (typeof value !== 'string' || !/^#[0-9a-fA-F]{3,8}$/.test(value.trim())) {
    throw new ValidationError('color must be a hex colour such as #3b82f6');
  }
  return value.trim();
}

function normalizeIds(value: unknown, field: string): number[] | undefined {
  if (value === undefined) return undefined;
  if (!Array.isArray(value)) throw new ValidationError(`${field} must be an array of ids`);
  const ids: number[] = [];
  for (const raw of value) {
    const id = Number(raw);
    if (!Number.isInteger(id) || id <= 0) {
      throw new ValidationError(`${field} must contain positive integer ids`);
    }
    if (!ids.includes(id)) ids.push(id);
  }
  return ids;
}

export function registerTagRoutes(app: FastifyInstance, deps: ApiDependencies): void {
  const drizzle = (): any => (deps.prisma as unknown as { drizzle?: any })?.drizzle;

  const loadAssignments = async (tagIds: number[]): Promise<Array<{ tagId: number; targetType: string; targetId: number }>> => {
    const db = drizzle();
    if (!db || tagIds.length === 0) return [];
    return (await db
      .select()
      .from(schema.tagAssignments)
      .where(inArray(schema.tagAssignments.tagId, tagIds))) as Array<{
      tagId: number;
      targetType: string;
      targetId: number;
    }>;
  };

  const toTagItem = (
    tag: { id: number; label: string; color: string },
    assignments: Array<{ tagId: number; targetType: string; targetId: number }>,
  ) => {
    const idsFor = (type: TargetType) => assignments
      .filter((a) => a.tagId === tag.id && a.targetType === type)
      .map((a) => a.targetId)
      .sort((a, b) => a - b);
    return {
      id: tag.id,
      label: tag.label,
      color: tag.color,
      indexerIds: idsFor('indexer'),
      applicationIds: idsFor('application'),
      downloadClientIds: idsFor('downloadClient'),
    };
  };

  const findTag = async (id: number): Promise<{ id: number; label: string; color: string } | null> => {
    const db = drizzle();
    if (!db) throw new ValidationError('Database is not available');
    const row = (await db.select().from(schema.tags).where(eq(schema.tags.id, id)).limit(1))[0];
    return row ?? null;
  };

  app.get('/api/tags', async (_request, reply) => {
    const db = drizzle();
    if (!db) throw new ValidationError('Database is not available');
    const rows = (await db.select().from(schema.tags).orderBy(asc(schema.tags.label))) as Array<{
      id: number;
      label: string;
      color: string;
    }>;
    const assignments = await loadAssignments(rows.map((row) => row.id));
    return sendSuccess(reply, rows.map((row) => toTagItem(row, assignments)));
  });

  app.post('/api/tags', async (request, reply) => {
    const db = drizzle();
    if (!db) throw new ValidationError('Database is not available');
    const body = (request.body ?? {}) as Record<string, unknown>;
    const label = normalizeLabel(body.label);
    if (!label) throw new ValidationError('label is required');
    const color = normalizeColor(body.color) ?? '#808080';
    const existing = (await db
      .select({ id: schema.tags.id })
      .from(schema.tags)
      .where(eq(schema.tags.label, label))
      .limit(1))[0];
    if (existing) throw new ConflictError(`A tag named "${label}" already exists`);
    const row = (await db.insert(schema.tags).values({ label, color }).returning())[0] as {
      id: number;
      label: string;
      color: string;
    };
    return reply.code(201).send({ ok: true, data: toTagItem(row, []) });
  });

  app.put('/api/tags/:id', async (request, reply) => {
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'tag');
    const existing = await findTag(id);
    if (!existing) throw new NotFoundError(`Tag ${id} not found`);
    const body = (request.body ?? {}) as Record<string, unknown>;
    const label = normalizeLabel(body.label);
    const color = normalizeColor(body.color);
    const update: Record<string, unknown> = {};
    if (label !== undefined) {
      const clash = (await drizzle()
        .select({ id: schema.tags.id })
        .from(schema.tags)
        .where(eq(schema.tags.label, label))
        .limit(1))[0];
      if (clash && clash.id !== id) throw new ConflictError(`A tag named "${label}" already exists`);
      update.label = label;
    }
    if (color !== undefined) update.color = color;
    if (Object.keys(update).length > 0) {
      await drizzle().update(schema.tags).set(update).where(eq(schema.tags.id, id));
    }
    const row = (await findTag(id))!;
    return sendSuccess(reply, toTagItem(row, await loadAssignments([id])));
  });

  app.delete('/api/tags/:id', async (request, reply) => {
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'tag');
    const existing = await findTag(id);
    if (!existing) throw new NotFoundError(`Tag ${id} not found`);
    await drizzle().delete(schema.tagAssignments).where(eq(schema.tagAssignments.tagId, id));
    await drizzle().delete(schema.tags).where(eq(schema.tags.id, id));
    return sendSuccess(reply, { id });
  });

  app.get('/api/tags/:id/details', async (request, reply) => {
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'tag');
    const existing = await findTag(id);
    if (!existing) throw new NotFoundError(`Tag ${id} not found`);
    const assignments = await loadAssignments([id]);
    const db = drizzle();
    const indexerIds = assignments.filter((a) => a.targetType === 'indexer').map((a) => a.targetId);
    const clientIds = assignments.filter((a) => a.targetType === 'downloadClient').map((a) => a.targetId);
    const indexers = indexerIds.length > 0
      ? ((await db.select({ id: schema.indexers.id, name: schema.indexers.name }).from(schema.indexers).where(inArray(schema.indexers.id, indexerIds))) as Array<{ id: number; name: string }>)
      : [];
    const downloadClients = clientIds.length > 0
      ? ((await db.select({ id: schema.downloadClients.id, name: schema.downloadClients.name }).from(schema.downloadClients).where(inArray(schema.downloadClients.id, clientIds))) as Array<{ id: number; name: string }>)
      : [];
    return sendSuccess(reply, {
      tag: { id: existing.id, label: existing.label, color: existing.color },
      indexers,
      applications: [],
      downloadClients,
    });
  });

  app.put('/api/tags/:id/assignments', async (request, reply) => {
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'tag');
    const existing = await findTag(id);
    if (!existing) throw new NotFoundError(`Tag ${id} not found`);
    const db = drizzle();
    const body = (request.body ?? {}) as Record<string, unknown>;
    const byType: Partial<Record<TargetType, number[] | undefined>> = {
      indexer: normalizeIds(body.indexerIds, 'indexerIds'),
      application: normalizeIds(body.applicationIds, 'applicationIds'),
      downloadClient: normalizeIds(body.downloadClientIds, 'downloadClientIds'),
    };
    for (const type of TARGET_TYPES) {
      const ids = byType[type];
      if (ids === undefined) continue;
      // Replace only this target type's assignments; other types stay as they are.
      await db
        .delete(schema.tagAssignments)
        .where(and(
          eq(schema.tagAssignments.tagId, id),
          eq(schema.tagAssignments.targetType, type),
        ));
      if (ids.length > 0) {
        await db.insert(schema.tagAssignments).values(
          ids.map((targetId) => ({ tagId: id, targetType: type, targetId })),
        );
      }
    }
    return sendSuccess(reply, toTagItem(existing, await loadAssignments([id])));
  });
}
