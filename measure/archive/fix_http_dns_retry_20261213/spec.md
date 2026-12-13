# The engine must survive a one-second DNS hiccup — Spec

Opened 2026-12-13 from the deploy verification of `fix_similar_titles_degrade_20261213`.

## Problem

The host's LAN resolver (`192.168.10.1`) intermittently fails. Measured 15:07 on 2026-12-13 with five
Node `fetch` calls to `https://api.themoviedb.org`:

```
ERR fetch failed :: getaddrinfo EAI_AGAIN api.themoviedb.org   (10.1 s)
401  3.0 s
401  0.99 s
401  0.28 s
401  0.29 s
```

The same flake surfaced as `fetch failed` 500s on the TV's "More like this" route and as
`Could not resolve host: github.com` on git pushes. Node's `fetch` (undici) makes no retry, so a
one-second resolver hiccup becomes a client-visible failure on any engine GET (TMDB, indexers, YouTube
metadata).

## Fix

`HttpClient.get` retries once, after 250 ms, when the failure never reached the origin: a transport
error code in `EAI_AGAIN`, `ECONNRESET`, `ETIMEDOUT`, `ENETUNREACH`, `UND_ERR_CONNECT_TIMEOUT`,
`UND_ERR_SOCKET`, or a bare `fetch failed` with no code. `post()` is not retried (non-idempotent), and
an `AbortError` from our own request timeout is not retried (it already spent the full timeout).

## Acceptance

- `HttpClient.test.ts`: DNS failure then success = two fetch calls and a 200; two failures = one retry
  then the error; HTTP 404 is not retried; POST is not retried; our own timeout is not retried.
- `npx vitest run server/src/indexers/HttpClient.test.ts` and
  `npx tsc -p server/tsconfig.json --noEmit` clean.
- Deployed: `GET /api/series/58/similar` returns 12 items (was `[]`/500 during the flake) and the same
  call served from cache answers in ~36 ms.

## Out of scope

- Replacing the host resolver or adding a second upstream DNS server — that is a host/network change;
  recorded as an owner-facing recommendation in `measure/tech-debt.md`.
