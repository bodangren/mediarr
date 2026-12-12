/**
 * One process-wide single-flight gate for heavy maintenance jobs.
 *
 * Measured 2026-11-26 06:23–06:33: `folder-import`, `episode-thumbnails`,
 * `embedded-track-sweep`, `youtube-download` and `subtitle-sidecar-register` overlapped, each
 * spawning ffmpeg/ffprobe or walking the whole USB library. The engine's event loop stalled up to
 * 31.1 s, `GET /api/health` took 7.48 s, node-cron missed executions, and the TV could not open a
 * stream — it retried three times and gave up. The jobs only checked playback *before* starting, so
 * nothing prevented them from piling up on each other.
 *
 * These are periodic sweeps: skipping one cycle costs nothing, while overlapping cycles cost
 * playback. The gate makes them single-flight.
 */
export class HeavyJobGate {
  private running: string | null = null;
  /**
   * One pending wake-up per job name. A job whose cycle cannot be skipped — e.g.
   * `subtitle-sidecar-register`, which exists to make a sidecar placed seconds ago visible — is
   * deferred by the gate and would otherwise lose the whole tick; it asks to be re-run the moment
   * the holder releases. Deduped by job name so repeated deferred ticks cannot pile up sweeps.
   */
  private idleWaiters = new Map<string, () => void>();

  /** Claims the gate for `job`; false when another heavy job already holds it. */
  tryEnter(job: string): boolean {
    if (this.running !== null) return false;
    this.running = job;
    return true;
  }

  /** Releases the gate; a non-owner cannot clear somebody else's claim. */
  leave(job: string): void {
    if (this.running !== job) return;
    this.running = null;
    this.flushIdleWaiters();
  }

  /**
   * Runs `callback` once when the gate next frees (or on the next tick when it is already free).
   * Keyed by `job`, so asking twice before the gate frees still schedules one wake-up.
   */
  onIdle(job: string, callback: () => void): void {
    if (this.running === null) {
      setImmediate(callback);
      return;
    }
    this.idleWaiters.set(job, callback);
  }

  private flushIdleWaiters(): void {
    if (this.running !== null || this.idleWaiters.size === 0) return;
    const waiters = [...this.idleWaiters.values()];
    this.idleWaiters.clear();
    for (const waiter of waiters) setImmediate(waiter);
  }

  owner(): string | null {
    return this.running;
  }
}

/**
 * Runs `body` only when no other heavy job is in flight. Returns true when it ran, false when the
 * cycle was skipped (the caller's scheduler job then simply ends). The gate is always released,
 * including when the body throws, so one failed sweep cannot block the whole maintenance class.
 *
 * `retryOnIdle` is for jobs whose cycle is NOT genuinely free to skip — the register sweep that makes
 * a freshly placed subtitle visible. It queues one retry for the next gate release instead of losing
 * the tick; the retry re-attempts (and re-queues if it loses the race), so it runs within seconds of
 * the heavy job finishing while still never overlapping one.
 */
export async function runExclusiveHeavyJob(
  gate: HeavyJobGate,
  job: string,
  body: () => Promise<void>,
  log: (message: string) => void,
  options: { retryOnIdle?: boolean } = {},
): Promise<boolean> {
  if (!gate.tryEnter(job)) {
    log(`${job}: deferred while ${gate.owner()} is running a heavy maintenance pass.`);
    if (options.retryOnIdle) {
      gate.onIdle(job, () => {
        log(`${job}: retrying after the gate freed.`);
        void runExclusiveHeavyJob(gate, job, body, log, options).catch((error: unknown) => {
          log(`${job}: idle retry failed: ${error instanceof Error ? error.message : String(error)}`);
        });
      });
    }
    return false;
  }
  try {
    await body();
    return true;
  } finally {
    gate.leave(job);
  }
}
