# Mediarr security audit (#7) — 2026-12-19

**Read-only audit. No code, config, database, service, firewall, or setting was changed; no service
was restarted; no mutating engine endpoint was called. No commit was made. The only file created is
this report.**

Scope: the Mediarr Node/tsx engine (`server/`), the SQLite DB and `/data`, the Flutter TV client,
the React SPA, the systemd unit, `.env`, and the git history. Line numbers are from the working tree
at audit time.

## 0. Bottom line

The no-auth posture is a deliberate, documented decision (`measure/workflow.md:12-16`; the same
position appears in `measure/security_audit_report.md:8-20` and `measure/tech-stack.md:57-58`). The
compensating control the code claims to rely on — path validation — is incomplete
(`server/src/api/utils/pathValidation.ts:6-11` promises every user path is validated). Several
unauthenticated paths escape it, and the server still listens on every interface (`server/src/main.ts:74`;
verified with `ss -ltnp`: `0.0.0.0:5174`). That turns the accepted "trusted LAN" model into a
Critical risk for any untrusted LAN device or any hostile web page open in the owner's browser.

| ID | Finding | Severity | Attacker |
|---|---|---|---|
| F-01 | Unauthenticated arbitrary recursive directory delete via movie `path` + `?deleteFiles=true` | **Critical** | A, B |
| F-02 | Unauthenticated arbitrary file write / code-execution path via WebTorrent destination + settings | **Critical** | A, B |
| F-03 | Unauthenticated arbitrary file read via writable media roots + import variant + `/api/stream` | **Critical** | A, B |
| F-04 | No auth + no `Host`/`Origin` validation: whole LAN has admin; malicious web pages can reach it via DNS rebinding | **High** (Critical if LAN is not fully trusted) | A, B |
| F-05 | Secrets returned in plaintext by settings, indexers, subtitle providers, proxies, notifications; DB backups downloadable unauthenticated | **High** | A, B |
| F-06 | Live provider API keys + encryption key in git history (`.env` tracked until 2026-06-20); GitHub remote | **High** (Critical if repo is public) | E, D |
| F-07 | Subtitle upload `language` path traversal: arbitrary write of `.srt`/`.ass`/etc. anywhere writable | **High** | A; B if media id known/guessed |
| F-08 | TV in-app updater does not verify `sha256`, auto-installs after countdown, over HTTP | **High** | C, B |
| F-09 | SSRF / argument injection: indexer URL test, webhook test, YouTube subscription URL to yt-dlp, LAN discovery scan | **High/Medium** | A |
| F-10 | Restore / update install / delete / clears have no server-side confirmation; some unsafe defaults | **Medium/High** | A, B |

**Headline for the owner:** anyone on the Wi-Fi can currently do anything the server can — read
your API keys, browse/delete host files, stream the adult library, or replace software. A web page
you merely visit can also reach the API (some actions via plain HTML forms; everything via DNS
rebinding). "Trusted LAN" does not cover hostile web pages, and the path checks that were supposed
to make no-auth acceptable are bypassable.

## 1. Attacker model, preconditions, trust model

| Class | Capability | Precondition |
|---|---|---|
| **A — LAN peer** | Opens TCP to `192.168.10.65:5174` and calls any `/api/*` route; no credentials | Same LAN/subnet, guest Wi-Fi, IoT device, or any host that can route to the server |
| **B — hostile web page** | Owner's browser is on the LAN and visits an attacker page; B1 simple-request CSRF, B2 DNS rebinding for full read/write | Browser only; B1 needs a route that accepts `GET`/`POST` with no JSON object body; B2 needs a rebindable attacker domain |
| **C — on-path LAN attacker** | ARP/MITM/rogue AP; sees or modifies HTTP traffic | Cleartext HTTP is in use (`network_security_config.xml:11`); no TLS |
| **D — local user** | Reads files/process env/git objects owned by or readable to the account; can read world-readable files under the config/media tree | Host account or backup of the host |
| **E — internet user** | Reaches port 5174 or the GitHub repository | Only if port is forwarded or the GitHub repo is public; not verified in this session |

Out of scope but observed, and part of the same trust surface: `transmission-daemon` listens on
`0.0.0.0:9091` with no auth but an IP whitelist of `127.0.0.1`; the engine's WebTorrent peer server
listens on `*:34805`; `kimi-webbridge mcp` listens on `*:10086`; the TV updater uses network ADB
(`192.168.10.60:5555`) (`automation/scripts/tv-updater.sh:7-8`). These should be firewalled/owned
separately.

## 2. Authentication / authorization

**No enforcement exists on the main API.** There is no `onRequest`/`preHandler` auth hook, no
`Authorization` handling, no user/session table; `grep` found none in `server/src/api`. The only
`Authorization` in the server is an *outbound* indexer header (`indexerRoutes.ts:697`).
`createApiServer.ts:145-159` creates Fastify with no auth/CORS plugins; only multipart and route
registration.

| Surface | AuthN/AuthZ | Evidence / effect |
|---|---|---|
| All `/api/*` routes | None | Every route in `server/src/api/routes` is reachable by class A; TV also uses no auth |
| `security.authenticationRequired`, `.authenticationMethod`, `.apiKey` | **Inert** | Stored with defaults `false`/`none`/`null` (`AppSettingsRepository.ts:48-50,158-160`); stored/read only by the repository; no runtime code reads them |
| Host settings (`host.bindAddress`, `host.port`) | **Inert** | Stored (`AppSettingsRepository.ts:149-150`); runtime uses `API_HOST`/`API_PORT` env only (`main.ts:73-74`); setting the UI to loopback would not change the listener |
| `pathVisibility` | **Inert server-side** | Stored only; routes still return full paths (e.g. `/api/adult/items` selects `path`, `adultLibraryRoutes.ts:55`) |
| Bind address | `0.0.0.0` | `API_HOST` unset; default at `main.ts:74`; verified `ss -ltnp` shows `0.0.0.0:5174` |
| Jellyfin compat (`JELLYFIN_ENABLED=false`) | None (stub) | `createJellyfinServer.ts:188` returns a static `AccessToken` for any credentials; routes never validate it; no Authorization checks found. Currently disabled by `.env` |
| Network/TLS | Cleartext HTTP | No TLS in the server; `.env` has no TLS/reverse-proxy config; `ss` also shows mDNS/WebTorrent peer traffic |

SSE, client-update/error ingestion, subtitle upload, and static/SPA serving are likewise
unauthenticated (see §3, §10). **Jellyfin:** enabling `JELLYFIN_ENABLED` adds a second unauthenticated
HTTP surface on port 8096 (`createJellyfinServer.ts:187-192`; `main.ts:142-146`);
`/Users/AuthenticateByName` is a static-token stub (`:188`). Keep disabled unless behind the same auth
boundary. **Network:** `0.0.0.0:5174` exposes every route to the LAN; the README warns the deployment
has no auth and exposes listener/mDNS/torrent traffic (`README.md:293-295`). Plain HTTP means class C
can read SPA/API traffic, watch history, adult streams, and TV update traffic.

## 3. Browser-origin risk (CORS, CSRF, DNS rebinding)

Verified: `GET /api/health` over loopback returns only `content-type`, `content-length`, `Date`,
`Connection`, `Keep-Alive` — no `Access-Control-Allow-Origin`. There is no `@fastify/cors`
dependency in `package.json` and no CORS configuration. Preflight `OPTIONS /api/...` has no route;
the static not-found handler returns 404 for `/api` (`staticServing.ts:109-111`). Therefore
cross-origin `fetch` with `application/json` or custom headers is blocked by the browser's
preflight, and responses are unreadable via SOP.

That is not sufficient protection:

1. **Simple-request CSRF is live.** An HTML `<form>` can send `GET`/`POST` with
   `multipart/form-data` or `text/plain` without a preflight; Fastify has a built-in `text/plain`
   parser, so routes with **no body schema** accept a string body (ignored) and perform their action.
   Confirmed no-body/GET mutating routes: `POST /api/backups` (full DB copy, `backupRoutes.ts:31-33`),
   `POST /api/backups/:id/restore` (`:57-60`), `POST /api/setup/complete`
   (`setupRoutes.ts:134-147`), `POST /api/tasks/scheduled/:taskId/run`
   (`systemRoutes.ts:463-511`), `POST /api/scheduler/:taskId/trigger`
   (`schedulerRoutes.ts:150-169`), `POST /api/wanted/search-all` (`mediaRoutes.ts:604-613`),
   `POST /api/media/:id/auto-search` (`:615-...`), `POST /api/youtube/automation/poll|download`
   (`youtubeRoutes.ts:220-236`), `POST /api/libraries/youtube|adult/import`
   (`youtubeRoutes.ts:253-259`; `adultLibraryRoutes.ts:745-...`), `POST /api/music/scan`
   (`musicRoutes.ts:532-...`), `POST /api/updates/check` (`updatesRoutes.ts:142-158`), and
   `GET /api/indexers/detect` (`indexerRoutes.ts:640-646`, 254 hosts × 2 ports). The browser cannot
   read responses, but the action happens; backups and scans are the DoS levers.

2. **`multipart/form-data` is a simple request.** `POST /api/subtitles/upload` is multipart and has
   no JSON-body requirement (`subtitleRoutes.ts:286-330`). A hostile page can submit the form with
   the required `language`, `mediaId`, `mediaType`, flags, and a file part. With a known/guessed
   media id this reaches the path traversal in F-07 without a preflight.

3. **DNS rebinding defeats CORS/SOP completely.** The server validates neither `Host` nor `Origin`
   anywhere (`grep` for host checks found none outside comments; no Host allowlist middleware). An
   attacker page can load content from `evil.example`, rebind that name to `192.168.10.65`, and then
   issue same-origin requests (including JSON, `PUT`, `PATCH`, `DELETE`, and response reading) with
   `Host: evil.example`. The request reaches Fastify, which does not care about the Host. This gives
   class B the same power as class A and is why F-01–F-03 are reachable from a web page, not just a
   LAN device.

4. **The SPA is served same-origin with the API.** There is no CSP and no `X-Content-Type-Options`,
   `X-Frame-Options`, `Referrer-Policy`, or `Permissions-Policy` (grep found none). React escapes
   by default and no `dangerouslySetInnerHTML` was found, which is good, but the absence of defense
   in depth and clickjacking protection remains. `/reports/features.html` is raw same-origin HTML
   from the workspace (`reportRoutes.ts:18-31`); if automation/agent-generated reports ever include
   untrusted text unescaped, it becomes stored XSS on the API origin.

**Remediation direction:** do **not** add permissive CORS. Add a `Host`/`Origin` allowlist (LAN
IPs/hostnames and `localhost`), require `Authorization` on `/api` (pairing token for the TV and
SPA), drop `text/plain`/form parsing for `/api` (reject non-JSON body content types), require
server-side confirmation tokens for dangerous POSTs, and keep preflight non-support. Add CSP/security
headers. DNS rebinding still requires knowing/validating `Host` even with auth cookies; use headers,
not cookies alone, or validate both.

## 4. Secret exposure and redaction

| Endpoint / file | What is returned or stored | Evidence | Does TV need it? |
|---|---|---|---|
| `GET /api/settings`, and the response to `PATCH /api/settings` | Full app settings: `apiKeys` (TMDB, OpenSubtitles, ASSRT, SubDL), `security` (including `apiKey`), host/update/logging/path settings | `operationsRoutes.ts:306-312,314-342`; defaults `AppSettingsRepository.ts:141-160`; merge retains existing values (`:374-389`) | **No** — TV client has no `/api/settings` call |
| `GET /api/indexers` | Decrypted indexer settings incl. `apiKey`; repository decrypts rows on read | `indexerRoutes.ts:139-150`; `IndexerRepository.ts:44`; secrets stored encrypted | No (TV exposes only non-secret indexer health) |
| `GET /api/subtitles/providers`, `GET .../:id`, and `PUT .../:id` response | Provider `apiKey` in clear | `subtitleRoutes.ts:382-451,454-499` | No |
| `GET /api/settings/proxies`, plus POST/PUT responses | Proxy username/password in clear; not encrypted in the route/repository | `proxySettingsRoutes.ts:33-39,57-73,105-120` | No |
| `GET /api/notifications` (and POST/PUT responses) | Notification config: email password, Telegram bot token, Pushover appToken/userKey are masked; **Discord/Slack/webhook URLs are not masked**, and those URLs often contain secrets | `notificationRoutes.ts:17-20,173-182`; encryption list omits Discord/Slack/webhook (`NotificationRepository.ts:7-14`) | No |
| `GET /api/backups/:id/file` | Full SQLite DB (includes AppSettings plaintext API keys, proxy passwords, encrypted indexer/notification/download-client fields) | `backupRoutes.ts:71-78`; `BackupService.create` copies the DB (`BackupService.ts:33-59`); no auth | No |
| Git history `.env` | Live provider keys and encryption key from before untracking | `git show a908b569^:.env`; commit `a908b569` "untrack .env with live API keys"; 8 historical `.env` versions; `origin` = `https://github.com/bodangren/mediarr.git` | Not applicable |
| `server/src/maintenance`/settings storage | `AppSettings.apiKeys` and `security.apiKey` are JSON, not encrypted by `utils/encryption` (only indexer, notification sensitive fields, download-client config use it) | `server/src/db/schema.ts` AppSettings JSON; usage grep; `utils/encryption.ts` | Not applicable |
| Logs (`GET /api/logs/files/mediarr.log...`) and client-errors | Server ring buffer up to 2000 entries; client errors include message, stack (16 KB), route, context (40 keys × 1 KB) with no redaction | `logsRoutes.ts:39-47`; `LogReaderService.ts:44,185-187`; `clientErrorRoutes.ts:78-145` | TV logs? Only triage reads |

**At rest:** `.env` is `0600`, config/backup dirs `0700`, DB `0644`. The current `ENCRYPTION_KEY`
differs from the historical key; whether historical `GLM_API_KEY`/`DEEPSEEK_API_KEY` remain valid was
not tested. `utils/encryption.ts` is AES-256-CBC without an authentication tag (fixed scrypt salt,
random IV), and `decrypt()` returns raw text on failure (`:3,12,15-22,42-45`). AppSettings secrets
are not encrypted at all.

**Recommended redaction.** Use allowlisted serializers: never return `apiKeys`, `security.apiKey`,
indexer/provider keys, proxy passwords, or notification webhook URLs to GET or write responses; return
`{configured:true|false}` (optionally last-4). Make secret updates write-only with an "unchanged"
sentinel. Encrypt AppSettings secrets with AEAD (or a vault) and use a rotatable key. Redact logs and
client errors by allowlist; never log request bodies or full provider URLs. Encrypt/authenticate
backups and require auth + encryption for download. The TV and SPA read views need none of this.

**Git history (F-06).** `.env` was tracked until `a908b569` (2026-06-20); `git log --all -- .env`
shows 8 versions, the parent of that commit contains `GLM_API_KEY`, `DEEPSEEK_API_KEY`,
`ENCRYPTION_KEY`, and the current remote is GitHub. **Rotate every key ever in those files, then
purge the objects** (history rewrite/force-push; not done here). Treat the keys as compromised if the
repo was public. Add history secret scanning in CI.

## 5. Destructive / irreversible operations

| Route | Effect | Default / guard | Evidence | Gap |
|---|---|---|---|---|
| `DELETE /api/torrents/:infoHash` | Removes torrent; deletes data unless `deleteData=false` | **`deleteData` defaults to `true`** | `torrentRoutes.ts:169-195`; bulk variant defaults `true` too (`:240-276`) | Unsafe default; one unauthenticated request destroys downloads; no confirmation |
| `DELETE /api/movies/:id?deleteFiles=true` | Deletes DB row and `fs.rm(movie.path, {recursive:true,force:true})` | `deleteFiles` defaults false, but caller can set true; `path` writable via PUT | `movieRoutes.ts:556-598` (path write at `:356`); `MediaService.ts:122-142` | **Critical F-01**; no root check, no confirmation |
| `DELETE /api/series/:id?deleteFiles=true` | Same for series | `deleteFiles` defaults false; series path can be set via rescan `folderPath` when roots allow | `seriesRoutes.ts:949-990`; `MediaService.ts:122-142`; rescan `:1029-1036` | Same; root guard depends on writable settings |
| `POST /api/backups/:id/restore` | Overwrites live DB with chosen backup, creates safety backup, returns `restartRequired` | No confirmation; auth absent | `backupRoutes.ts:57-60`; `BackupService.ts:118-148` | A stale backup can silently roll back state; needs auth + confirmation + backup-id allowlist |
| `POST /api/updates/install` | Replaces executable with staged, checksum-verified GitHub asset | Checks `UPDATE_INSTALL_TARGET` (`UpdateService.ts:735-740`); not set in current `.env` | `updatesRoutes.ts:177-201`; `UpdateService.ts:371-405` | No confirmation/auth; currently unavailable in this deployment but exposed when configured |
| `POST /api/adult/items/:id/decision` | Marks keep or quarantines + purges + deletes the AdultItem row | No confirmation; irreversible DELETE branch (`adultLibraryRoutes.ts:402-535`) | `adultLibraryRoutes.ts:402-535` | Auth absent; path containment uses lexical checks |
| `POST /api/youtube/retention/purge` | Deletes one quarantined file | Requires `dryRun=false`; guarded to quarantine root | `youtubeRoutes.ts:316-344` | Unauthenticated; no confirmation |
| `DELETE /api/youtube/videos/:id/file` | Unlinks library file/thumb | Guarded to `YOUTUBE_DIR`; no confirmation | `youtubeRoutes.ts:847-895` | Unauthenticated; no confirmation |
| `DELETE /api/music/tracks/:id` | Deletes track row + file if inside `MUSIC_DIR` | Root check present; no confirmation | `musicRoutes.ts:351-395` | Unauthenticated; no confirmation |
| `DELETE /api/subtitles/:id` | Unlinks subtitle file and DB row | Path from DB only; no confirmation | `subtitleRoutes.ts:1399-1419`; repository unlink | Unauthenticated; no confirmation |
| `DELETE /api/activity`, `/api/system/events/clear`, subtitle history/blacklist clears, logs delete/clear, blocklist clears | Wipes audit/history state | No confirmation | `operationsRoutes.ts:173-197`; `systemRoutes.ts:571-606`; subtitle/blacklist; `logsRoutes.ts:49-63`; blocklist routes | Evidence/history destruction with one request |
| `PATCH /api/settings`, `PUT /api/settings/media`, `PUT /api/download-client`, filter/config CRUD | Changes roots, download dirs, keys, intervals, update settings | Only partial validation; no auth | `operationsRoutes.ts:314-342`; `mediaSettingsRoutes.ts:67-75`; `downloadClientRoutes.ts:85-145` | Settings writes amplify every other finding |
| `POST /api/scheduler/:taskId/trigger`, `PUT .../toggle`, `PUT .../interval` | Runs/disables/reschedules jobs | Auth absent; `triggerTask` returns false if disabled/running | `schedulerRoutes.ts:58-169`; `systemRoutes.ts:463-511` | DoS/state changes |

Adult quarantine/purge and YouTube retention run default to `dryRun=true` (`adultLibraryRoutes.ts:298-343,560-579`;
`youtubeRoutes.ts:238-251`), which is good; `POST /api/updates/download` (`updatesRoutes.ts:160-175`)
and all clears remain unauthenticated. **Requirement before exposing destructive actions to the TV:** an authenticated route + a server-side
one-time confirmation token (or typed phrase) for restore, update install, file deletion, purge,
torrent delete-with-data, and clears. Safe defaults should be `deleteData=false` and
`deleteFiles=false` (already false for movie/series, not for torrents). The API should support
"dry-run" previews for destructive endpoints. The TV should not be able to call backup restore or
update install at all.

## 6. Filesystem and path handling

| User-controlled input | Sink | Existing guard | Verdict |
|---|---|---|---|
| `GET /api/filesystem?path=` | `realpath` then `readdir`; returns entries' full paths and read/write flags | None; follows symlinks and allows `..`/`/` | **No allowlist.** Class A/B can enumerate the host (`filesystemRoutes.ts:46-103`) |
| `PUT /api/movies/:id {path}` and `PUT /api/movies/bulk changes.path` | Stored as `Movie.path`; later used by `deleteMedia` -> `fs.rm -rf` | None | **Critical:** arbitrary recursive delete via DELETE with `deleteFiles=true` (`movieRoutes.ts:356,577-582`; `MediaService.ts:135-137`) |
| `POST /api/series/:id/rescan {folderPath}` | Stored as `Series.path`; delete uses it | Root check only if configured roots exist (`seriesRoutes.ts:1029-1035`); roots can be set/emptied via `PUT /api/settings/media` | Guard is fail-open when roots are empty; series delete then deletes path (`:970-975`) |
| `PUT /api/settings/media {movieRootFolder,tvRootFolder,adultRootFolder}` | Sets playback root allowlist and organize roots | Only type string; no existence/allowlist; accepts `/` or `""` | **Critical amplifier:** makes `assertPathAllowed` accept `/`; can also clear roots so series guards skip (`mediaSettingsRoutes.ts:33-75`) |
| `POST /api/import/execute` (`folderPath`, `files[].path`, `rootFolderPath`, `renameFiles`) | Creates Movie/Series row and `MediaFileVariant` with arbitrary file path; may `fs.rename` source into `moviePath`/root | No allowlist; `isInsideRoot` only gates move when `renameFiles` is true; `BulkImportService.ts:127-173,262-...` | **Critical:** with `renameFiles=false`, registers a variant pointing at any file; with roots `/`, `/api/stream` reads it (F-03). Also arbitrary file move |
| `POST /api/import/scan {path}` | Recursive filesystem scan | None | Arbitrary directory enumeration/DoS (`importRoutes.ts:57-95`) |
| `POST /api/movies/import/scan {path}` | Recursive scan | None | Same (`movieRoutes.ts:781-806`); series import has root check but only when roots exist (`seriesRoutes.ts:1404-1409`) |
| `POST /api/movies/import/apply {files[].path}` | `safePath(movie.path, folder)` + `fs.rename(file.path, dest)` | `safePath` relative to attacker-writable `movie.path` | Moves arbitrary files into attacker-chosen base (name constrained by movie title) (`movieRoutes.ts:812-873`) |
| `POST /api/subtitles/upload` `language` field | `SubtitleNamingService` builds `videoBaseName + "." + language + ext`; `path.join(dir, name)` | Upload schema only `z.string()` (`contracts/subtitle.ts:11-17`); no sanitizer (`SubtitleNamingService.ts:33-46`) | **Path traversal:** language can include `../`; arbitrary write of allowed subtitle extension anywhere service user can write. Extension validated to `.srt/.vtt/.ass/.ssa/.sub` |
| `POST /api/torrents {path}`; `PUT /api/download-client {incompleteDirectory,completeDirectory}` | `client.add(source, {path: downloadPath})`; sets later move roots | Only non-empty string checks; no root allowlist (`downloadClientRoutes.ts:35-45`; `TorrentManager.ts:284-285,345`) | **Critical:** attacker-chosen directory + attacker-controlled torrent filenames/content; see F-02 |
| `POST /api/music/tag {path}` | Beets move from staging | posix `normalize().startsWith(stagingDir + '/')`; lexical, no realpath | Symlink in staging can escape; lower risk (no obvious way to create symlink) |
| Playback `resolveStreamSource`/subtitles | Stream file | Lexical root containment (`PlaybackService.ts:610-645`) | Root set is attacker-writable; no realpath, so symlinks escape roots |

Other path inputs reviewed: `/api/backups/:id` uses a regex allowlist plus no `..`
(`BackupService.ts:178-183`); `/api/client/download?file=` requires basename equality + `.apk`
(`clientUpdateRoutes.ts:25-36`); `/api/logs/files/:filename` is an exact match
(`LogReaderService.ts:185-187`) — all good. `/api/images/proxy` is host-allowlisted but has no scheme
check, timeout, or size cap and follows redirects (low SSRF/resource risk, `imageRoutes.ts:22-57`).
Static SPA serving uses `startsWith(staticDir)` without a separator and no `realpath`
(`staticServing.ts:119-127`); currently `app/dist` has no symlinks, so this is Low.

**Documented exploitation chains (not executed in this audit):**

- **Delete:** `PUT /api/movies/{id}` with `path=/home/daniel-bo/Desktop/mediarr` (or `/data`, `/config`)
  → `DELETE /api/movies/{id}?deleteFiles=true` → `fs.rm(...{recursive:true,force:true})` runs as the
  service user. Movie ids come from unauthenticated `GET /api/movies`; choose one with no associated
  torrents (`assertNoAssociatedTorrents`). No confirmation, no root check.
- **Write (F-02):** `POST /api/torrents` with a small base64 `.torrent` and `path` set to
  `~/.config/autostart` (or any writable directory). WebTorrent writes the torrent's file content
  there. Setting `completeDirectory` via `PUT /api/download-client` to the same directory lets the
  completed file stay; otherwise the completion move rejects the out-of-root path but does not
  remove the already-written file. Torrent filenames and content are attacker-controlled; the
  filenames are not extension-restricted, so this is a code-execution path (e.g. a `.desktop`
  autostart file or `~/.ssh/authorized_keys`). Precondition: class A/B can reach the API and provide
  the torrent bytes.
- **Read (F-03):** `PUT /api/settings/media {movieRootFolder:"/"}` → `POST /api/import/execute` with
  `renameFiles:false`, a valid TMDB id, and `files[0].path` pointing at `/config/mediarr.db` or
  `/home/daniel-bo/.ssh/id_rsa` → `GET /api/stream/{movieId}?type=movie`. The variant row stores the
  arbitrary path (`BulkImportService.ts:160-173`), and with root `/` the lexical playback check
  passes (`PlaybackService.ts:610-645`). Precondition: metadata provider configured (normal for this
  library) and a valid profile id.

**Good guards found:** backup names (`BackupService.ts:178-183`), client APK filenames
(`clientUpdateRoutes.ts:27-29`), log filename exact match (`LogReaderService.ts:185-187`), YouTube
delete root checks (`youtubeRoutes.ts:847-863`), quarantine containment (`QuarantineService.ts:46-75`),
music delete root check (`musicRoutes.ts:363-381`). These show the project can do containment; the
unvalidated routes above are gaps, not an absence of design.

**Realpath/symlink note:** all containment checks (`safePath`, `isPathWithinRoots`,
`PlaybackService.assertPathAllowed`, `isInsideRoot`) are lexical `path.resolve`/`relative` checks.
A symlink inside a media root or a torrent/media file path can resolve outside the root; none of the
checks call `realpath`/`lstat`. This matters even after the root writes are fixed.

## 7. Injection and SSRF

### SQL
No user-controlled raw SQL found. The only `sql.raw` users are `statsRoutes.ts:225` with constants
supplied by its own callers (`'Torrent'`, `'downloaded'`, `'uploaded'` at `:152-153`) and subtitle
coverage queries with constant language lists. Drizzle query builders parameterize other inputs.
No string-concatenated SQL injection found.

### Command / argument injection
All spawns use `execFile`/`spawn` with argument arrays, not a shell, so shell metacharacter
injection is not present. `grep` found no `child_process.exec` usage. Remaining risks:

| Tool | Input | Evidence | Risk |
|---|---|---|---|
| yt-dlp (feed poller) | Raw `subscription.url` after `parseSubscriptionUrl` validation | `youtubeRoutes.ts:75-125`; `YoutubeLibrary.ts:41-55`; poller passes `subscription.url` as the final argv item (`YoutubeFeedPoller.ts:165-189`) | **Argument injection:** `parseSubscriptionUrl` only searches for a substring (`youtube.com/@handle`, `?list=`, `/channel/UC...`); it does not require a URL scheme or canonical host and does not reject a leading `-`. A value beginning with `--` is parsed by yt-dlp as an option. Reachable options include `--config-locations`, `--batch-file`, `--cookies`, `--plugin-dirs`, `--exec`. In the installed yt-dlp 2026.11.23, these options exist. End-to-end RCE was **not** demonstrated; a plausible chain requires writing a config/plugin file first (F-07/F-02 supply arbitrary writes). Severity High because any credential-less LAN client can create the subscription and trigger the poll. Fix: require `new URL()`, `https`, youtube.com/youtu.be host allowlist, reject leading `-`, and pass `--` before the URL |
| yt-dlp (download/music) | `videoId` after `normalizeYoutubeVideoId` (`^[A-Za-z0-9_-]{11}$`) | `YoutubeLibrary.ts:20-38`; `YoutubeDownloadService.ts:264-275`; `MusicIngestService.ts:88-103` | Safe id construction; no injection |

Other tools: ffmpeg/ffprobe/ffsubsync/beets/df use argument arrays (no shell), but paths from DB or
settings are passed without `--`; a filename starting with `-` could be parsed as an option
(`FfsubsyncAligner.ts:42-50`; `MusicTaggerService.ts:62-68`; `dashboardRoutes.ts:30`). Low likelihood.
WebTorrent is not a shell issue; its destination-path issue is F-02.

### SSRF
| Route/flow | Fetch target | Validation | Evidence | Risk |
|---|---|---|---|---|
| `POST /api/indexers/import-from/:type` | `${url}/api/v1/system/status` or `/api/v2.0/indexers`, optional `Authorization: Bearer <body.apiKey>` | None beyond type = prowlarr/jackett | `indexerRoutes.ts:649-745` | Class A can make the server fetch any HTTP(S) URL, including internal/LAN/metadata; error text reflects failure; can store the target as an indexer |
| `POST /api/indexers/test` / `POST /api/indexers/:id/test` | Indexer settings URL (Torznab/Newznab) | Settings supplied by caller / stored; no egress allowlist | `indexerRoutes.ts:252-330,379-...` | SSRF via saved or draft URL; can create an indexer with arbitrary URL (`POST /api/indexers` at `:222-250`) |
| `POST /api/notifications/test`, `POST /api/notifications/:id/test` | Arbitrary `webhookUrl`/`url` (Discord/Slack/webhook) | Only `http:`/`https:` protocol; no host allowlist | `notificationRoutes.ts:74-107,259-280,303-307` | SSRF POSTs to internal services; webhook URLs stored/echoed plain (see §4) |
| YouTube subscription + poll | yt-dlp fetches `subscription.url`; generic extractor can fetch arbitrary HTTP(S) URLs if regex matches | Substring URL check only | `YoutubeLibrary.ts:41-55`; `YoutubeRoutes.ts:75-125,127-...`; `YoutubeFeedPoller.ts:165-189` | SSRF via arbitrary URL with `?list=`/handle substring, plus option injection |
| `GET /api/indexers/detect` | Parallel probes of `192.168.*.{1..254}` on ports 9696/9117 | None; prints discovered Prowlarr/Jackett | `indexerRoutes.ts:640-646`; `IndexerServiceDiscovery.ts` | LAN service discovery/DoS via a simple GET (CSRF-able with `<img>`) |
| `GET /api/images/proxy` | Only allowlisted hosts; no scheme restriction; no timeout/size; redirects followed | Host exact match | `imageRoutes.ts:22-57` | Low SSRF (open redirect would be needed); resource DoS if upstream returns huge content |

Not arbitrary-target: Jellyfin artwork (allowlisted, timeout, bounded, `jellyfin/artwork.ts:4-118`),
metadata/subtitle providers (fixed endpoints), import lists (provider-validated), and
`POST /api/updates/check` (fixed GitHub repo, `UpdateService.ts:211-212,432-...`). No egress allowlist
or private-IP blocking exists. `fetch` follows redirects by default in these
flows, so an allowed public host that redirects to an internal address could become SSRF if such an
open redirect exists. Fix with a central outbound fetch wrapper: scheme allowlist, DNS resolution +
private/link-local/metadata IP rejection, no redirects (or re-validate each hop), timeouts, size caps.

### Template/HTML/JS and log injection
- SPA: no `dangerouslySetInnerHTML`/`innerHTML`/`eval` found in non-test `app/src`; React escapes.
  TV update notes are rendered as Flutter `Text` (`update_prompt.dart:81-85`), so no HTML injection.
- `/reports/features.html` is served raw as `text/html` from the workspace (`reportRoutes.ts:18-31`)
  with no CSP. Treat its content as trusted; escape or remove if agents can include external text.
- Server console logs capture attacker-influenced strings (titles, paths, errors) in a ring buffer;
  client-error records are JSON-encoded (newlines escaped), but the **content is attacker-
  controllable** and read by the operator/triage agent. That is an operational prompt-injection
  vector, not a markup-XSS one: a LAN attacker can seed `client-errors.jsonl` with instructions or
  fake crash reports and influence agent triage. Treat all client-error text and indexer/page text
  as untrusted data in the triage loop.

## 8. Resource / DoS

| Vector | Limit in code | Gap |
|---|---|---|
| General request body | Fastify default ~1 MiB (no `bodyLimit` configured; `createApiServer.ts:149-159`) | No rate limit; large arrays/operations still reach heavy handlers; JSON parsing unauthenticated |
| Multipart upload | File 10 MB, 1 file (`createApiServer.ts:167-172`), default field/parts limits | No per-IP/rate limit; each accepted upload writes to disk; path traversal allows writing outside intended dir |
| Client-error flooding | 5 MB file + one rotated `.1` (`clientErrorRoutes.ts:20,67-75`) | Not unbounded on disk, but every POST does `stat`+append and every GET reads/parses 5 MB; a flood of requests is I/O/CPU DoS and can rotate away real reports. No auth/rate limit |
| Backups | None | `POST /api/backups` copies the live ~88 MB DB each call; no cap/rate; can fill the 4 TB USB or stall I/O |
| SSE | `Set<ServerResponse>`, no cap (`eventHub.ts:17,29-32`) | Unlimited connections; no auth; only shutdown closes them; file descriptor/memory pressure |
| Scans/heavy jobs | Some internal locks/caps | Unauthenticated triggers: `POST /api/import/scan` (recursive, arbitrary root), `/api/library/scan`, `/api/metadata/refresh`, `/api/wanted/search-all`, `/api/youtube/automation/*`, `/api/music/scan`, `GET /api/indexers/detect` (508 probes), scheduler trigger; no request rate limit |
| Backups/file download | Streams | Multiple concurrent 88 MB downloads; no rate limit |
| Image proxy | None | No timeout/size cap on upstream response; allowed hosts only |
| `POST /api/updates/download` | Checksum verification | No rate/size cap; GitHub asset size trusted |
| Torrents | `maxActiveDownloads` default 3, but settings writable; WebTorrent `maxConns:15` | Any LAN client can add torrents / change limits / set paths; disk and bandwidth abuse; peer port `34805` exposed |
| ffmpeg/yt-dlp/ffsubsync | Some service-level locks/timeouts | Unauthenticated triggers can spawn work (YouTube poll/download, music scan/ingest, thumbnails, subtitle automation); no API-edge concurrency cap |
| Search/regex | No catastrophic regex found; DB `contains` filters | Not fuzzed; release-parser regexes process attacker-ish release names. Low confidence, no specific ReDoS demonstrated |
| Error-report GET | Reads and parses entire file each call | CPU amplification |

**Missing globally:** no `@fastify/rate-limit` or equivalent; no per-IP limiter; no auth; no
request timeout config beyond library defaults; no audit log. Add a global/per-IP rate limit, an SSE
client cap, upload counts, backup throttling, and concurrency gates on scan/yt-dlp/ffmpeg triggers.

## 9. Data confidentiality

- **Adult library:** `GET /api/adult/items` returns title, filename, studio, `path`, tags, watched
  state and more (`adultLibraryRoutes.ts:41-108`); `GET /api/adult/items/:id/stream` streams the file
  with Range support (`:161-207`); no PIN, no per-user separation, no auth. Any LAN peer can browse
  and stream it. The adult root is mode `0755` (`/data/Porn`), and adult files are under `/data`;
  filesystem permissions do not compensate for API access.
- **Path exposure:** movie/series/adult/music endpoints return stored paths even though
  `pathVisibility` exists; that setting is stored but unused (grep). `/api/system/status` returns DB
  location, configured roots, disk paths (`systemRoutes.ts:339-344`); `/api/filesystem` enumerates
  any host directory. Information disclosure enables targeted exploits.
- **DB and backups:** `/config/mediarr.db` is mode `0644` (parent `mediarr-config` is `0700`); backup
  files are `0644` inside a `0700` directory. Local users (class D) who can traverse the config dir
  can read the DB; the HTTP backup endpoint makes it readable without FS access. The DB contains
  watch history, adult metadata, settings, plaintext AppSettings API keys and proxy passwords.
- **Logs and error reports:** server ring buffer and `/config/client-errors.jsonl` are returned
  without redaction; client errors include stack traces, route, context (possibly file paths,
  device data, server URL). Failure messages can include URLs; no dedicated secret redaction was
  found. Fastify request logging is off (`logger: false`), which limits request-line logging.
- **Cleartext transport:** HTTP on LAN means class C can read secrets returned to the SPA, watch
  history, stream content, and adult metadata. The TV also uses HTTP. No HSTS/TLS available.
- **Update channels:** server updates fetch GitHub over HTTPS and verify a SHA-256 from the release
  notes; the release channel/checksum is not cryptographically signed. TV update channel is HTTP
  (see §10). Update manifest itself is not secret, but shows version/notes.
- **Process environment:** `.env` is copied into the service environment; `yt-dlp` inherits
  `MINIMAX_API_KEY`, `XIAOMI_API_KEY`, `ENCRYPTION_KEY`, etc., and is configured to read Chrome
  cookies (`YTDLP_COOKIES_FROM_BROWSER=chrome`, unit line 9). Any yt-dlp invocation (or argument
  injection) can access those capabilities. Child env should be minimized.

## 10. Client-facing integrity

- **Manifest:** `GET /api/client/update` returns `CONFIG_DIR/client-updates/manifest.json`
  unauthenticated (`clientUpdateRoutes.ts:15-23`); it carries version, file, sha256, size, notes.
- **Host updater verifies; TV app does not.** `tv-updater.sh:14-52` fetches from loopback, verifies
  sha256, then `adb install -r`. The TV's `ClientUpdateInfo` omits sha256
  (`update_service.dart:29-56`), downloads over the HTTP base URL (`api_client.dart:589-604`), and
  `update_prompt.dart:10-11,33-49,63-70` auto-installs after 30 s by default. The manifest/APK
  channel is cleartext; Android's package signature is the only gate (different-key APKs are
  rejected; same-key/downgrade/social-engineering paths are not covered by app logic).
- **Cleartext is global:** base-config allows cleartext for all destinations
  (`network_security_config.xml:11`); `usesCleartextTraffic="true"` in the manifest.
- **mDNS/identity:** `DiscoveryService` probes the LAN /24 for `/api/health` and shows any 200 as
  "Mediarr" (`discovery_service.dart:89-129`); no identity/auth, so a LAN host can emulate a server.
  The TV stores only host/port in SharedPreferences (`connection_provider.dart:7-50`) — no secrets.
- **ADB:** the updater connects to `192.168.10.60:5555` and installs
  (`tv-updater.sh:7-8,50-54`); any LAN host reaching TV ADB can control it. Restrict/disable.
- **Server update:** `UpdateService` verifies the release-note SHA-256 before download and
  replacement (`UpdateService.ts:284-405`), but the checksum is from the same GitHub release (no
  signature); install needs `UPDATE_INSTALL_TARGET` (`:735-740`), absent, so it is inactive now.
- **Client-error ingestion:** `POST /api/client-errors` accepts message/stack/route/context from
  anyone (`clientErrorRoutes.ts:78-111`); the triage loop reads them. An attacker can inject
  arbitrary text/fake crashes and rotate the 5 MB file to hide real failures. Treat records as
  untrusted (never instructions); authenticate, rate-limit, and validate them.

## 11. Configuration and dependency hygiene

| Item | Finding | Evidence |
|---|---|---|
| `.env` permissions | `0600`, owned by service user; config dir/backups `0700`. Good in the working tree | `stat`: `-rw------- .env`; `/run/media/.../mediarr-config` `drwx------` |
| `.env` git history | **Leak:** `.env` tracked until `a908b569`; 8 historical versions; contains live-looking `GLM_API_KEY`, `DEEPSEEK_API_KEY`, `ENCRYPTION_KEY`; remote GitHub | `git log --all -- .env`; `git show a908b569^:.env` (values not reproduced here) |
| Current `.env` values | `MINIMAX_API_KEY`, `XIAOMI_API_KEY`, `ENCRYPTION_KEY` not found in tracked files/history (checked via value grep); still protect as secrets | grep/current env |
| `.env.example` | Tracked template only; no live values found | git ls-files; keys are empty |
| Systemd unit | `EnvironmentFile=.env`; `YTDLP_COOKIES_FROM_BROWSER=chrome`; runs tsx from repo; `Restart=always`; no `NoNewPrivileges`, `ProtectSystem`, `ProtectHome`, `PrivateTmp`, or filesystem read-only hardening | `~/.config/systemd/user/mediarr.service:9-17` |
| `NODE_ENV` | Not set; test route only registered when `NODE_ENV === 'test'` (`testRoutes.ts:12-14`), so not exposed now. Report route `/reports/features.html` is always on | `reportRoutes.ts:18`; unit has no NODE_ENV |
| Dead settings | `security.*`, `host.*`, `pathVisibility` stored/returned but not enforced; UI/API may imply protection that does not exist | `AppSettingsRepository.ts`; no runtime reads; grep |
| Encryption at rest | Indexer settings, notification sensitive fields, download-client config use AES-256-CBC (no auth tag, fixed salt); AppSettings keys, proxy passwords, Discord/Slack/webhook URLs are plaintext; `decrypt` falls back to raw | `utils/encryption.ts`; `NotificationRepository.ts:7-14`; schema/usage |
| Default credentials | No auth on main API; Transmission `--no-auth` + RPC whitelist 127.0.0.1 (LAN RPC blocked by whitelist, but server-local SSRF could reach it); Jellyfin stub token; `security.apiKey` null | `/home/daniel-bo/.config/transmission/settings.json`; `createJellyfinServer.ts:188`; `.env` `JELLYFIN_ENABLED=false` |
| Debug/dev endpoints | `/api/__test__/emit-event` gated by NODE_ENV==='test'; `/reports/features.html` served in all modes; no Swagger found | `testRoutes.ts:12-32`; `reportRoutes.ts` |
| Jellyfin stub | Static token login; no validation; second surface if enabled. **Currently disabled** | `createJellyfinServer.ts:188`; `.env` |
| Dependencies | `npm audit` not run (needs network); no `@fastify/cors`; `fastify`, `@fastify/multipart`, `@fastify/websocket`, `better-sqlite3`, `drizzle-orm`, `webtorrent`, `nodemailer` etc. Caret ranges; both `bun.lock` and `package-lock.json` present | `package.json`; `npm audit` skipped by design |
| Test-only routes | Not active in current process; ensure production never sets `NODE_ENV=test` | `testRoutes.ts` |

## 12. What this means for you (plain language)

- **No password.** Any device on your Wi-Fi that can reach `192.168.10.65:5174` — guest phone, smart
  TV app, IoT gadget, laptop — can change settings, delete the library, read API keys, browse your
  home folder, and download the database. The plan says "trusted LAN", but the path checks meant to
  compensate are incomplete.
- **A web page can reach it too.** The server accepts any website origin and does not check `Host`;
  DNS rebinding lets a malicious page read and change everything, not just push a button. "Trusted
  LAN" does not cover hostile web pages.
- **Provider keys are in git history.** An old `.env` with live-looking keys and an encryption key was
  committed then removed. If the GitHub repo was ever public, rotate those keys now; locking down the
  current `.env` does not remove history.
- **Do not expose dangerous actions on the TV yet.** Delete-with-files, backup restore, update
  install, quarantine purge, and history clears need a fresh confirmation and a paired/authenticated
  device.
- **The TV updater is weaker than the host script.** The host updater verifies SHA-256; the TV app
  downloads over HTTP and can auto-install after 30 s without checking the hash. Android's app
  signature is the last gate.
- **Remote access is not safe.** Do not forward 5174; use a VPN or authenticated TLS reverse proxy.
  Plain HTTP exposes API keys and watch history to the LAN.
- **Trust model.** No-auth is an accepted convenience only if every device and every web page is
  trusted; that is not realistic. With the P0 fixes plus a pairing token and Host checks the risk
  drops substantially. I would not call today's state safe.

**No changes were made; findings only.**

## 13. Prioritized remediation roadmap

**P0 — do first (hours; smallest safe changes).**
1. **Contain the network now.** Firewall `5174` to the TV/owner laptop only; never port-forward; prefer
   binding to the LAN IP or loopback + TLS reverse proxy.
2. **Rotate and purge historical secrets.** Rotate `GLM_API_KEY`, `DEEPSEEK_API_KEY`, the historical
   `ENCRYPTION_KEY`, and overlapping current keys; check repo visibility; rewrite history/force-push
   (owner decision); add CI secret scanning.
3. **Fix the path primitives regardless of the auth decision.** (a) Reject/ignore movie/bulk `path`;
   validate movie/series paths with `realpath`; default torrent delete to `deleteData=false`.
   (b) Ignore/validate `POST /api/torrents.path`; restrict `PUT /api/download-client` dirs and
   `PUT /api/settings/media` roots with `realpath`; make empty roots fail closed. (c) Restrict
   `import/execute`, `import/scan`, `movies/import/scan`, and `/api/filesystem` to configured roots;
   allowlist subtitle `language` and verify the resolved file is inside the variant dir/`SUBTITLES_DIR`.
4. **Stop returning secrets.** Redact `settings`, `indexers`, `subtitles/providers*`, proxies, and
   notification webhook URLs; make secret writes write-only; disable unauthenticated backup download.
5. **Gate the API.** Fastify `onRequest` auth for `/api/*` (except health/discovery) with a paired TV/SPA
   token; allowlist `Host`/`Origin`; reject non-JSON body content types for `/api` (kills plain-form
   CSRF and DNS rebinding). Until the TV is updated, block dangerous routes via the firewall or 403s.
6. **Safe defaults + one-time confirmation tokens** for restore, install, purge, delete-with-files, and
   clears; never rely on the TV UI alone.

**P1 — next (days).**
- Central outbound-fetch guard (scheme allowlist, private/metadata IP rejection, no redirects, timeouts,
  size caps) for indexers, notification tests, image proxy, and yt-dlp; canonicalize YouTube URLs,
  reject leading `-`, pass `--`.
- Global/per-IP rate limits, SSE client cap, upload caps, backup throttling, concurrency limits on
  scans/yt-dlp/ffmpeg.
- TV updater: verify `sha256` before `installApk`, require explicit confirmation, sign/pin manifest,
  TLS; scope cleartext to the LAN host.
- Redact logs/client errors; rate-limit and validate client-error ingestion; treat triage inputs as
  untrusted.
- Encrypt AppSettings/proxy secrets and backups with AEAD; re-auth restore/download; add CSP/security
  headers; fix static prefix check with `path.relative`+`realpath`; remove/sanitize the report route;
  keep Jellyfin disabled unless authenticated.

**P2 — hardening.**
- systemd hardening (`NoNewPrivileges`, `ProtectSystem`, `ProtectHome`, `PrivateTmp`); minimize child
  env; run yt-dlp with cookies only when needed.
- Dependency audit (`npm audit --omit=dev`, pinned lockfile); remove dev tools from production deps;
  resolve `bun.lock`/`package-lock.json` drift.
- Remove/implement dead settings (`security.*`, `host.*`, `pathVisibility`); update
  `measure/workflow.md`/`README.md` for the real threat model.
- Adult library PIN/access separation; per-user playback identity; destructive-operation audit log;
  restrict TV ADB and review `*:10086`/Transmission exposure.

## 14. Verification notes

**Checked (read-only):** read `main.ts`, `createApiServer.ts`, `createJellyfinServer.ts`,
`eventHub.ts`, `staticServing.ts`, `routeUtils.ts`, and the route modules for settings, indexers,
subtitles, proxies, notifications, backups, updates, torrents, movies, series, import, media
settings, filesystem, images, playback, adult, YouTube, music, scheduler, system, setup, logs,
client errors/update, reports, test; read the relevant services (`MediaService`, `TorrentManager`,
`PlaybackService`, `BulkImportService`, `BackupService`, `UpdateService`, `LogReaderService`,
`SubtitleNamingService`, `IndexerRepository`, `NotificationRepository`, `utils/encryption`). Grepped
for auth hooks, `Authorization`, CORS, rate limits, `bodyLimit`, child_process, raw SQL, path helpers,
secret fields. Ran `ss -ltnp`, `ps`/`lsof`, and `curl -sS -D - GET /api/health` (loopback; 200, no
auth challenge, no CORS headers). `stat` on `.env`/config/DB/backups/media; `systemctl --user cat
mediarr.service`; `git log --all -- .env`, `git show a908b569^:.env` (key names only), `git remote -v`,
`git ls-files`, secret-pattern grep; current env values not present in tracked tree. Read the Flutter
update/error/discovery/storage code and `tv-updater.sh`; read `measure/workflow.md` and prior audit
notes. Read-only `sqlite3` on the untracked repo-root `mediarr.db` only. No live-DB writes or
restarts.

**Not attempted:** no mutating endpoint (the delete/write/read chains are source-derived, not
executed); no browser/DNS-rebinding/CSRF exploit; no network scans, `npm audit`, GitHub visibility
check, or public-Internet test; Jellyfin was not started; end-to-end yt-dlp option-injection/RCE was
not demonstrated (only the argument-passing path and available options were verified). Fastify's
~1 MiB body limit and `text/plain` parser are library defaults, not explicit config. Severity is
conditional: F-04 is High under the declared trusted-LAN scope and Critical if any untrusted LAN
device or hostile web page is in scope.

**Inferred:** DNS-rebinding effectiveness (Host/Origin absence verified), browser form content-type
behavior, and that a failed out-of-root completion move leaves the already-written torrent file
behind (no unlink found in the error path).
