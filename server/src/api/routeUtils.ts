import {
  ConflictError,
  NotFoundError,
  ValidationError,
} from '../errors/domainErrors';

export async function assertNoAssociatedTorrents(
  prisma: any,
  mediaType: 'series' | 'movie',
  id: number,
): Promise<void> {
  if (!prisma.torrent?.count) {
    return;
  }

  const whereClause =
    mediaType === 'series'
      ? { seriesId: id }
      : { movieId: id };

  const count = await prisma.torrent.count({
    where: whereClause,
  });

  if (count > 0) {
    throw new ConflictError(
      `${mediaType === 'series' ? 'Series' : 'Movie'} has associated torrents`,
      { context: { mediaType, id }, activeCount: count },
    );
  }
}

export function parseIdParam(input: string, entityName = 'entity'): number {
  const parsed = Number.parseInt(input, 10);
  if (!Number.isInteger(parsed) || parsed <= 0) {
    throw new ValidationError(`Invalid ${entityName} id`);
  }

  return parsed;
}

export function parseBoolean(value: unknown, fallback?: boolean): boolean {
  if (typeof value === 'boolean') {
    return value;
  }

  if (typeof value === 'string') {
    const normalized = value.trim().toLowerCase();
    if (normalized === 'true') {
      return true;
    }
    if (normalized === 'false') {
      return false;
    }
  }

  if (fallback !== undefined) {
    return fallback;
  }

  throw new ValidationError('Expected boolean value');
}

export function parseDate(value: unknown): Date | undefined {
  if (typeof value !== 'string' || value.trim().length === 0) {
    return undefined;
  }

  const parsed = new Date(value);
  return Number.isNaN(parsed.getTime()) ? undefined : parsed;
}

export function parseOptionalNumber(value: unknown): number | undefined {
  if (typeof value === 'number' && Number.isFinite(value)) {
    return value;
  }

  if (typeof value === 'string' && value.trim().length > 0) {
    const parsed = Number.parseFloat(value);
    if (Number.isFinite(parsed)) {
      return parsed;
    }
  }

  return undefined;
}

export function sortByField<T extends Record<string, unknown>>(
  values: T[],
  field: string,
  direction: 'asc' | 'desc',
): T[] {
  const sign = direction === 'desc' ? -1 : 1;

  return [...values].sort((left, right) => {
    const a = left[field];
    const b = right[field];

    if (typeof a === 'number' && typeof b === 'number') {
      return (a - b) * sign;
    }

    const leftValue = a instanceof Date ? a.getTime() : String(a ?? '').toLowerCase();
    const rightValue =
      b instanceof Date ? b.getTime() : String(b ?? '').toLowerCase();

    if (leftValue > rightValue) {
      return 1 * sign;
    }

    if (leftValue < rightValue) {
      return -1 * sign;
    }

    return 0;
  });
}

export async function assertNoActiveTorrents(
  prisma: {
    torrent?: {
      count: (input: { where: { status: { in: string[] } } }) => Promise<number>;
    };
  },
  context: string,
): Promise<void> {
  if (!prisma.torrent?.count) {
    return;
  }

  const activeCount = await prisma.torrent.count({
    where: {
      status: {
        in: ['downloading', 'seeding'],
      },
    },
  });

  if (activeCount > 0) {
    throw new ConflictError('Active torrents exist', { context, activeCount });
  }
}

export function assertFound<T>(value: T | null | undefined, message: string): T {
  if (!value) {
    throw new NotFoundError(message);
  }

  return value;
}

/**
 * Sanitizes a wanted-subtitle-language list (owner console #3, 2026-12-19): trimmed, lower-cased
 * and de-duplicated so `EN` and `en` cannot both appear. Shared by the TV-safe settings endpoints.
 */
export function normalizeWantedLanguages(value: unknown): string[] {
  if (!Array.isArray(value)) {
    throw new ValidationError('wantedLanguages must be an array of language codes');
  }
  if (value.length > 20) {
    throw new ValidationError('wantedLanguages can hold at most 20 languages');
  }
  const out: string[] = [];
  for (const item of value) {
    if (typeof item !== 'string' || item.trim().length === 0) {
      throw new ValidationError('wantedLanguages must only contain non-empty strings');
    }
    const code = item.trim().toLowerCase();
    if (!/^[a-z]{2,3}(-[a-z0-9]{2,8})?$/.test(code)) {
      throw new ValidationError(`wantedLanguages entry '${item}' is not a language code`);
    }
    if (!out.includes(code)) out.push(code);
  }
  return out;
}
