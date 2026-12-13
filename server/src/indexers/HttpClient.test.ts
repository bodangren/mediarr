import { afterEach, describe, expect, it, vi } from 'vitest';
import { HttpClient } from './HttpClient';

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'content-type': 'application/json' },
  });
}

function dnsFailure(): TypeError {
  const cause = Object.assign(new Error('getaddrinfo EAI_AGAIN api.themoviedb.org'), { code: 'EAI_AGAIN' });
  return Object.assign(new TypeError('fetch failed'), { cause });
}

describe('HttpClient transport retry', () => {
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('retries an idempotent GET once after a DNS transport failure', async () => {
    const fetchFn = vi.fn()
      .mockRejectedValueOnce(dnsFailure())
      .mockResolvedValueOnce(jsonResponse({ ok: true }));
    const client = new HttpClient({ timeout: 5_000 });

    const response = await client.get('https://api.themoviedb.org/3/configuration', {}, fetchFn);

    expect(response.status).toBe(200);
    expect(fetchFn).toHaveBeenCalledTimes(2);
  });

  it('surfaces the failure when the single retry also fails', async () => {
    const fetchFn = vi.fn().mockRejectedValue(dnsFailure());
    const client = new HttpClient({ timeout: 5_000 });

    await expect(client.get('https://api.themoviedb.org/3/configuration', {}, fetchFn)).rejects.toThrow('fetch failed');
    expect(fetchFn).toHaveBeenCalledTimes(2);
  });

  it('does not retry an HTTP error response', async () => {
    const fetchFn = vi.fn().mockResolvedValue(jsonResponse({ error: 'nope' }, 404));
    const client = new HttpClient({ timeout: 5_000 });

    const response = await client.get('https://api.themoviedb.org/3/configuration', {}, fetchFn);

    expect(response.status).toBe(404);
    expect(fetchFn).toHaveBeenCalledTimes(1);
  });

  it('does not retry POST (non-idempotent) transport failures', async () => {
    const fetchFn = vi.fn().mockRejectedValue(dnsFailure());
    const client = new HttpClient({ timeout: 5_000 });

    await expect(client.post('https://example.test/hook', {}, fetchFn)).rejects.toThrow('fetch failed');
    expect(fetchFn).toHaveBeenCalledTimes(1);
  });

  it('honours a per-request timeout shorter than the client default', async () => {
    const fetchFn = vi.fn((_url: string, init?: { signal?: AbortSignal }) => new Promise<Response>((_resolve, reject) => {
      init?.signal?.addEventListener('abort', () => reject(Object.assign(new Error('aborted'), { name: 'AbortError' })));
    }));
    const client = new HttpClient({ timeout: 30_000 });
    const started = Date.now();

    await expect(client.get('https://example.test/slow', { timeoutMs: 25 }, fetchFn as never)).rejects.toThrow('aborted');

    expect(Date.now() - started).toBeLessThan(1_000);
    expect(fetchFn).toHaveBeenCalledTimes(1);
  });

  it('does not retry an abort from our own request timeout', async () => {
    const fetchFn = vi.fn().mockRejectedValue(Object.assign(new Error('aborted'), { name: 'AbortError' }));
    const client = new HttpClient({ timeout: 5_000 });

    await expect(client.get('https://example.test/slow', {}, fetchFn)).rejects.toThrow('aborted');
    expect(fetchFn).toHaveBeenCalledTimes(1);
  });
});
