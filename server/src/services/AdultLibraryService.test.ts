import { describe, expect, it, vi } from 'vitest';
import { importAdultLibrary, type AdultLibraryDatabase } from './AdultLibraryService';
import type { AdultScanSummary } from './AdultLibraryScanner';

function scanOf(
  entries: Array<{ path: string; title: string | null; needsReview: boolean }>,
  unreadableDirectories: string[] = [],
): AdultScanSummary {
  return {
    root: '/porn',
    videos: entries.length,
    needsReview: entries.filter((entry) => entry.needsReview).length,
    unreadableDirectories,
    entries: entries.map((entry) => ({
      className: 'plain-title' as const,
      studio: null,
      quality: null,
      releaseDate: null,
      sizeBytes: 10,
      relativePath: entry.path.replace('/porn/', ''),
      ...entry,
    })),
  } as AdultScanSummary;
}

function fakeDb(existing: Array<{ id: number; path: string }> = []): {
  db: AdultLibraryDatabase;
  upserts: unknown[];
  deletes: number[][];
} {
  const upserts: unknown[] = [];
  const deletes: number[][] = [];
  const db: AdultLibraryDatabase = {
    library: {
      findFirst: vi.fn().mockResolvedValue({ id: 7 }),
      update: vi.fn().mockResolvedValue({}),
    },
    adultItem: {
      findMany: vi.fn().mockResolvedValue(existing),
      upsert: vi.fn(async (args: unknown) => { upserts.push(args); }),
      deleteMany: vi.fn(async ({ ids }: { ids: number[] }) => { deletes.push(ids); }),
    },
  };
  return { db, upserts, deletes };
}

describe('importAdultLibrary', () => {
  it('creates new rows, updates known ones and reports review cases', async () => {
    const { db, upserts } = fakeDb([{ id: 1, path: '/porn/a.mp4' }]);
    const summary = await importAdultLibrary(db, {
      root: '/porn',
      scan: async () => scanOf([
        { path: '/porn/a.mp4', title: 'Known', needsReview: false },
        { path: '/porn/001 [h].mp4', title: null, needsReview: true },
      ]),
    });

    expect(summary).toMatchObject({ scanned: 2, created: 1, updated: 1, needsReview: 1, libraryId: 7 });
    expect(upserts).toHaveLength(2);
    expect(db.library.update).toHaveBeenCalledWith({ where: { id: 7 }, data: { rootFolder: '/porn' } });
  });

  // 2026-12-18: AdultItem 1924 pointed at a path that no longer exists (the release-named
  // duplicate of the renamed 1792), so the TV listed a dead card whose stream 404'd six
  // times. The import was additive and only counted notSeen. A complete root scan can
  // safely retire rows that are gone from the root.
  it('retires rows not seen in a complete scan when they are inside the root', async () => {
    const { db, deletes } = fakeDb([{ id: 1, path: '/porn/a.mp4' }, { id: 2, path: '/porn/gone.mp4' }]);
    const summary = await importAdultLibrary(db, {
      root: '/porn',
      scan: async () => scanOf([{ path: '/porn/a.mp4', title: 'A', needsReview: false }]),
    });
    expect(summary.notSeen).toBe(1);
    expect(summary.retired).toBe(1);
    expect(deletes).toEqual([[2]]);
  });

  it('keeps not-seen rows when a directory could not be read', async () => {
    const { db, deletes } = fakeDb([{ id: 1, path: '/porn/a.mp4' }, { id: 2, path: '/porn/sub/gone.mp4' }]);
    const summary = await importAdultLibrary(db, {
      root: '/porn',
      scan: async () => scanOf(
        [{ path: '/porn/a.mp4', title: 'A', needsReview: false }],
        ['/porn/sub'],
      ),
    });
    expect(summary.notSeen).toBe(1);
    expect(summary.retired).toBe(0);
    expect(deletes).toEqual([]);
  });

  it('keeps not-seen rows that are outside the scanned root', async () => {
    const { db, deletes } = fakeDb([{ id: 1, path: '/porn/a.mp4' }, { id: 2, path: '/old-root/gone.mp4' }]);
    const summary = await importAdultLibrary(db, {
      root: '/porn',
      scan: async () => scanOf([{ path: '/porn/a.mp4', title: 'A', needsReview: false }]),
    });
    expect(summary.notSeen).toBe(1);
    expect(summary.retired).toBe(0);
    expect(deletes).toEqual([]);
  });

  it('retires only the in-root rows when a mix is not seen', async () => {
    const { db, deletes } = fakeDb([
      { id: 1, path: '/porn/a.mp4' },
      { id: 2, path: '/porn/gone.mp4' },
      { id: 3, path: '/old/gone.mp4' },
    ]);
    const summary = await importAdultLibrary(db, {
      root: '/porn',
      scan: async () => scanOf([{ path: '/porn/a.mp4', title: 'A', needsReview: false }]),
    });
    expect(summary.notSeen).toBe(2);
    expect(summary.retired).toBe(1);
    expect(deletes).toEqual([[2]]);
  });

  it('handles a root given with a trailing slash', async () => {
    const { db, deletes } = fakeDb([{ id: 1, path: '/porn/a.mp4' }, { id: 2, path: '/porn/gone.mp4' }]);
    const summary = await importAdultLibrary(db, {
      root: '/porn/',
      scan: async () => scanOf([{ path: '/porn/a.mp4', title: 'A', needsReview: false }]),
    });
    expect(summary.retired).toBe(1);
    expect(deletes).toEqual([[2]]);
  });

  it('fails loudly when the ADULT library is not registered', async () => {
    const db: AdultLibraryDatabase = {
      library: { findFirst: vi.fn().mockResolvedValue(null), update: vi.fn() },
      adultItem: {
        findMany: vi.fn().mockResolvedValue([]),
        upsert: vi.fn(),
        deleteMany: vi.fn(),
      },
    };
    await expect(importAdultLibrary(db, { root: '/porn', scan: async () => scanOf([]) }))
      .rejects.toThrow('ADULT library is not registered');
  });
});
