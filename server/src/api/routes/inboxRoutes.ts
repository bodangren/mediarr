/**
 * Owner-facing notification inbox (owner console #6, 2026-12-20; review #22).
 *
 * The TV had no place to tell the owner something needs attention: notifications were outbound
 * integrations (Discord/Telegram/…) and the activity log is dominated by 250k+ SEARCH_EXECUTED
 * rows. The inbox is a derived feed over recent failure ActivityEvents that are not
 * SEARCH_EXECUTED; read state lives in OwnerInboxRead (ActivityEvent id -> readAt), so the inbox
 * can never drift from the activity log and needs no second writer.
 *
 *   GET  /api/notifications/inbox?limit=&unreadOnly=  -> {items, unreadCount}
 *   POST /api/notifications/inbox/:id/read           -> {id, readAt}
 *   POST /api/notifications/inbox/read-all            -> {marked, unreadCount}
 */
import type { FastifyInstance } from 'fastify';
import { eq, inArray } from 'drizzle-orm';
import * as schema from '../../db/schema';
import { NotFoundError, ValidationError } from '../../errors/domainErrors';
import { sendSuccess } from '../contracts';
import { parseIdParam } from '../routeUtils';
import type { ApiDependencies } from '../types';

/** Repeated indexer/release search failures are noise, not owner-facing notices. */
const NOISE_EVENT_TYPES = new Set(['SEARCH_EXECUTED']);
const INBOX_WINDOW_MS = 30 * 24 * 60 * 60 * 1000;

function titleForEvent(eventType: string): string {
  const words = eventType.toLowerCase().split('_').filter(Boolean);
  if (words.length === 0) return 'Notice';
  const first = words[0]!;
  return [first[0]!.toUpperCase() + first.slice(1), ...words.slice(1)].join(' ');
}

interface InboxItem {
  id: number;
  level: string;
  title: string;
  message: string;
  eventType: string;
  sourceModule: string;
  entityRef: string | null;
  createdAt: string;
  readAt: string | null;
}

export function registerInboxRoutes(app: FastifyInstance, deps: ApiDependencies): void {
  const drizzle = (): any => (deps.prisma as unknown as { drizzle?: any })?.drizzle;

  const readMap = async (ids: number[]): Promise<Map<number, Date>> => {
    const db = drizzle();
    if (!db || ids.length === 0) return new Map();
    const rows = (await db
      .select()
      .from(schema.ownerInboxReads)
      .where(inArray(schema.ownerInboxReads.activityEventId, ids))) as Array<{
      activityEventId: number;
      readAt: Date;
    }>;
    return new Map(rows.map((row) => [row.activityEventId, row.readAt]));
  };

  const collect = async (): Promise<{
    events: Array<{ id: number; title: string; message: string; eventType: string; sourceModule: string; entityRef: string | null; createdAt: Date }>;
    reads: Map<number, Date>;
  }> => {
    if (!deps.activityEventRepository?.query) {
      throw new ValidationError('Activity event repository is not configured');
    }
    const cutoff = Date.now() - INBOX_WINDOW_MS;
    const page = await deps.activityEventRepository.query({ success: false, pageSize: 200 });
    const events = page.items
      .filter((event) => {
        if (NOISE_EVENT_TYPES.has(event.eventType)) return false;
        const occurred = new Date(event.occurredAt).getTime();
        return Number.isFinite(occurred) && occurred >= cutoff;
      })
      .map((event) => ({
        id: event.id,
        title: titleForEvent(event.eventType),
        message: event.summary,
        eventType: event.eventType,
        sourceModule: event.sourceModule,
        entityRef: event.entityRef ?? null,
        createdAt: new Date(event.occurredAt),
      }));
    const reads = await readMap(events.map((event) => event.id));
    return { events, reads };
  };

  app.get('/api/notifications/inbox', {
    schema: {
      querystring: {
        type: 'object',
        properties: {
          limit: { type: ['number', 'string'] },
          unreadOnly: { type: ['boolean', 'string'] },
        },
      },
    },
  }, async (request, reply) => {
    const query = request.query as { limit?: string | number; unreadOnly?: string | boolean };
    const requested = Number(query.limit ?? 20);
    const limit = Number.isFinite(requested) ? Math.min(Math.max(Math.trunc(requested), 1), 100) : 20;
    const unreadOnly = query.unreadOnly === true || query.unreadOnly === 'true' || query.unreadOnly === '1';
    const { events, reads } = await collect();
    const unreadCount = events.filter((event) => !reads.has(event.id)).length;
    const items: InboxItem[] = events
      .filter((event) => !unreadOnly || !reads.has(event.id))
      .slice(0, limit)
      .map((event) => ({
        id: event.id,
        level: 'error',
        title: event.title,
        message: event.message,
        eventType: event.eventType,
        sourceModule: event.sourceModule,
        entityRef: event.entityRef,
        createdAt: event.createdAt.toISOString(),
        readAt: reads.get(event.id)?.toISOString() ?? null,
      }));
    return sendSuccess(reply, { items, unreadCount });
  });

  app.post('/api/notifications/inbox/read-all', async (_request, reply) => {
    const db = drizzle();
    if (!db) throw new ValidationError('Database is not available');
    const { events, reads } = await collect();
    const unread = events.filter((event) => !reads.has(event.id)).map((event) => event.id);
    if (unread.length > 0) {
      await db.insert(schema.ownerInboxReads).values(unread.map((id) => ({ activityEventId: id }))).onConflictDoNothing();
    }
    return sendSuccess(reply, { marked: unread.length, unreadCount: 0 });
  });

  app.post('/api/notifications/inbox/:id/read', async (request, reply) => {
    const db = drizzle();
    if (!db) throw new ValidationError('Database is not available');
    const id = parseIdParam((request.params as { id?: string }).id ?? '', 'inbox item');
    const existing = (await db
      .select({ id: schema.activityEvents.id })
      .from(schema.activityEvents)
      .where(eq(schema.activityEvents.id, id))
      .limit(1))[0];
    if (!existing) throw new NotFoundError(`Inbox item ${id} not found`);
    const readAt = new Date();
    await db.insert(schema.ownerInboxReads).values({ activityEventId: id, readAt }).onConflictDoNothing();
    const row = (await db
      .select()
      .from(schema.ownerInboxReads)
      .where(eq(schema.ownerInboxReads.activityEventId, id))
      .limit(1))[0] as { readAt: Date } | undefined;
    return sendSuccess(reply, {
      id,
      readAt: (row?.readAt ?? readAt).toISOString(),
    });
  });
}
