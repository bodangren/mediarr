export interface HttpClientOptions {
  timeout?: number;
  userAgent?: string;
}

export interface HttpResponse {
  status: number;
  ok: boolean;
  body: string;
  headers: Record<string, string>;
}

type FetchFn = typeof globalThis.fetch;

const DEFAULT_TIMEOUT = 30000;
const DEFAULT_USER_AGENT = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36';

/**
 * The host's LAN resolver (192.168.10.1) intermittently fails: measured 2026-12-13 15:07, five Node
 * fetches to `api.themoviedb.org` produced one `getaddrinfo EAI_AGAIN` after 10 s and then four
 * successes (283–3035 ms). The same flake surfaced as `fetch failed` 500s on the TV's "More like this"
 * route and as `Could not resolve host: github.com` on git pushes. A single short retry on a
 * transport-level failure keeps a one-second DNS hiccup from becoming a client-visible error; it is
 * limited to idempotent GETs and to failures that never reached the origin.
 */
const TRANSPORT_RETRY_DELAY_MS = 250;

const RETRIABLE_TRANSPORT_CODES = new Set([
  'EAI_AGAIN',
  'ECONNRESET',
  'ETIMEDOUT',
  'ENETUNREACH',
  'UND_ERR_CONNECT_TIMEOUT',
  'UND_ERR_SOCKET',
]);

function transportErrorCode(error: unknown): string | null {
  let cursor: unknown = error;
  for (let depth = 0; cursor && depth < 4; depth += 1) {
    if (cursor instanceof AggregateError) {
      cursor = cursor.errors?.[0];
      continue;
    }
    if (cursor instanceof Error) {
      const code = (cursor as { code?: unknown }).code;
      if (typeof code === 'string') return code;
      cursor = (cursor as { cause?: unknown }).cause;
      continue;
    }
    break;
  }
  return null;
}

/** True only for request-level transport failures that never got a response. */
function isRetriableTransportError(error: unknown): boolean {
  if (error instanceof Error && error.name === 'AbortError') return false;
  if (!(error instanceof Error)) return false;
  const code = transportErrorCode(error);
  if (code !== null) return RETRIABLE_TRANSPORT_CODES.has(code);
  // undici wraps DNS/connect failures in a TypeError with the detail one level down; without a code,
  // only the well-known messages qualify (never an HTTP status error).
  return error.message.startsWith('fetch failed');
}

/**
 * HTTP client with configurable timeouts, user-agent, headers, and cookie support.
 */
export class HttpClient {
  private timeout: number;
  private userAgent: string;
  private cookieJar: Map<string, string[]> = new Map();

  constructor(options: HttpClientOptions = {}) {
    this.timeout = options.timeout ?? DEFAULT_TIMEOUT;
    this.userAgent = options.userAgent ?? DEFAULT_USER_AGENT;
  }

  buildHeaders(extra: Record<string, string> = {}): Record<string, string> {
    return {
      'User-Agent': this.userAgent,
      ...extra,
    };
  }

  async get(
    url: string,
    options: { headers?: Record<string, string>; timeoutMs?: number } = {},
    fetchFn: FetchFn = globalThis.fetch,
  ): Promise<HttpResponse> {
    try {
      return await this.getOnce(url, options, fetchFn);
    } catch (error) {
      if (!isRetriableTransportError(error)) throw error;
      await new Promise((resolve) => setTimeout(resolve, TRANSPORT_RETRY_DELAY_MS));
      return this.getOnce(url, options, fetchFn);
    }
  }

  private async getOnce(
    url: string,
    options: { headers?: Record<string, string>; timeoutMs?: number },
    fetchFn: FetchFn,
  ): Promise<HttpResponse> {
    const controller = new AbortController();
    // A caller with a shorter budget than the client's (e.g. the TV's 30 s detail-screen request)
    // must fail fast and degrade instead of passing the timeout up as a client-visible hang.
    const budget = Math.max(1, options.timeoutMs ?? this.timeout);
    const timer = setTimeout(() => controller.abort(), budget);

    try {
      const response = await fetchFn(url, {
        method: 'GET',
        headers: this.buildHeaders(options.headers),
        signal: controller.signal,
      });

      return this.toHttpResponse(response);
    } finally {
      clearTimeout(timer);
    }
  }

  async post(
    url: string,
    options: { headers?: Record<string, string>; body?: string } = {},
    fetchFn: FetchFn = globalThis.fetch,
  ): Promise<HttpResponse> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.timeout);

    try {
      const init: RequestInit = {
        method: 'POST',
        headers: this.buildHeaders(options.headers),
        signal: controller.signal,
      };
      if (options.body !== undefined) {
        init.body = options.body;
      }
      const response = await fetchFn(url, init);

      return this.toHttpResponse(response);
    } finally {
      clearTimeout(timer);
    }
  }

  setCookie(url: string, cookie: string): void {
    const domain = new URL(url).hostname;
    const existing = this.cookieJar.get(domain) ?? [];
    existing.push(cookie);
    this.cookieJar.set(domain, existing);
  }

  getCookies(url: string): string {
    const domain = new URL(url).hostname;
    const cookies = this.cookieJar.get(domain) ?? [];
    return cookies.join('; ');
  }

  private async toHttpResponse(response: Response): Promise<HttpResponse> {
    const body = await response.text();
    const headers: Record<string, string> = {};
    response.headers.forEach((value, key) => {
      headers[key] = value;
    });

    return {
      status: response.status,
      ok: response.ok,
      body,
      headers,
    };
  }
}
