import { scanAdultLibrary, type AdultScanSummary } from './AdultLibraryScanner';

/**
 * Adult library import (track feature_adult_library_20261107, Phase 1).
 *
 * Ties the filesystem scanner to the `Library`/`AdultItem` tables. It never renames or moves files.
 * Rows are additive while a scan cannot prove the root: a missing root is an error, and an
 * unreadable directory keeps its rows. Only after a complete root scan (no unreadable directories)
 * are rows that were not seen and that live inside the root retired, so a renamed/duplicated file
 * cannot leave a dead card in the TV/SPA list (2026-12-18: AdultItem 1924 pointed at a path that no
 * longer existed and its stream 404'd six times). Movies/TV rows cannot see these items — they live
 * in their own table keyed by path.
 */

export interface AdultLibraryDatabase {
  library: {
    findFirst(args: { where: { kind: string } }): Promise<{ id: number } | null>;
    update(args: { where: { id: number }; data: Record<string, unknown> }): Promise<unknown>;
  };
  adultItem: {
    findMany(args?: Record<string, unknown>): Promise<Array<{ id: number; path: string }>>;
    upsert(args: Record<string, unknown>): Promise<unknown>;
    deleteMany(args: { ids: number[] }): Promise<unknown>;
  };
}

export interface AdultImportSummary {
  root: string;
  libraryId: number;
  scanned: number;
  created: number;
  updated: number;
  needsReview: number;
  unreadableDirectories: string[];
  /** Rows whose file was not seen in this scan. */
  notSeen: number;
  /**
   * Not-seen rows retired (deleted) by this scan. Only set when the scan enumerated the root with
   * no unreadable directories and the row's path is inside the root; 0 otherwise.
   */
  retired: number;
  scan: AdultScanSummary;
}

export async function importAdultLibrary(
  db: AdultLibraryDatabase,
  options: { root: string; libraryId?: number; now?: Date; scan?: typeof scanAdultLibrary },
): Promise<AdultImportSummary> {
  const scan = await (options.scan ?? scanAdultLibrary)(options.root);

  let libraryId = options.libraryId ?? null;
  if (libraryId === null) {
    const library = await db.library.findFirst({ where: { kind: 'ADULT' } });
    if (!library) throw new Error('ADULT library is not registered; set adultRootFolder first');
    libraryId = library.id;
  }

  const existing = await db.adultItem.findMany({ select: { id: true, path: true } });
  const existingByPath = new Map(existing.map((row) => [row.path, row.id]));
  const seen = new Set<string>();
  let created = 0;
  let updated = 0;

  for (const entry of scan.entries) {
    seen.add(entry.path);
    const isNew = !existingByPath.has(entry.path);
    await db.adultItem.upsert({
      where: { path: entry.path },
      create: {
        libraryId,
        path: entry.path,
        fileName: entry.path.split('/').pop() ?? entry.path,
        title: entry.title,
        studio: entry.studio,
        quality: entry.quality,
        releaseDate: entry.releaseDate,
        needsReview: entry.needsReview,
        sizeBytes: entry.sizeBytes,
      },
      update: {
        title: entry.title,
        studio: entry.studio,
        quality: entry.quality,
        releaseDate: entry.releaseDate,
        needsReview: entry.needsReview,
        sizeBytes: entry.sizeBytes,
        lastSeenAt: options.now ?? new Date(),
      },
    });
    if (isNew) created += 1;
    else updated += 1;
  }

  await db.library.update({ where: { id: libraryId }, data: { rootFolder: options.root } });

  // A row not seen in a complete root scan is gone (renamed or deleted): the file's bytes now live
  // under the new path as a new row. Rows outside the scanned root (older root config) and rows of
  // an incomplete scan (an unreadable directory) are kept. Never delete based on a partial view.
  const rootPrefix = options.root.endsWith('/') ? options.root : `${options.root}/`;
  const notSeen = existing.filter((row) => !seen.has(row.path));
  const inRootNotSeen = notSeen.filter((row) => row.path.startsWith(rootPrefix));
  const retired = scan.unreadableDirectories.length === 0 ? inRootNotSeen : [];
  if (retired.length > 0) {
    await db.adultItem.deleteMany({ ids: retired.map((row) => row.id) });
  }

  return {
    root: options.root,
    libraryId,
    scanned: scan.videos,
    created,
    updated,
    needsReview: scan.needsReview,
    unreadableDirectories: scan.unreadableDirectories,
    notSeen: notSeen.length,
    retired: retired.length,
    scan,
  };
}
