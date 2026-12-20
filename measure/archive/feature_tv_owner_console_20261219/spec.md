# Spec — TV owner console: implement the API-review items #1–6 (and audit #7)

## Owner request (2026-12-19)

> "Implement #1-6, and you can audit #7 (security) but don't act on anything findings yet."

Refers to the recommended additions in
[`device-20261107/backend-api-review-20261219.md`](../../../device-20261107/backend-api-review-20261219.md)
(DeepSeek subagent review, commit `e7375daf`):
1. **Release picker + Grab** on the TV (wire existing `POST /api/releases/search` + `/api/releases/grab`)
   and a **Wanted/Missing** screen.
2. **Downloads + failed-imports** screen (existing torrents + `/api/activity` retry).
3. **TV-safe settings**: new redacted `GET/PATCH /api/settings/client` and
   `GET/PUT /api/settings/subtitles` (language priority, provider status/keys) — so subtitle
   fetching is not SPA-only.
4. **Library management** on TV: monitor/unmonitor, delete-with-files confirmation, rescan, fix
   match — plus the missing `rescan/file/link` routes the SPA already calls.
5. **System panel**: storage for all roots + DB + backups, health, jobs, backups, logs, version.
6. **YouTube management** (subscriptions, poll, queue actions, download/retry/delete), then
   **Music management**, **subtitle maintenance**, **add-title flow** (metadata search + request
   movie/series), **activity/notification centre**, and the **missing parity routes**
   (discover/tags/language-profiles/cutoff-unmet).
7. **Security/safety audit — report only, no code/config/DB actions** (owner: "don't act on
   anything findings yet").

## Constraints and decisions

- The owner's only interface is the Flutter TV client. Every capability must be reachable with the
  remote; the SPA is secondary.
- The rail stays at 8 destinations (a 9th made it scroll on the TV, owner/UI review history).
  New owner tools are reached **contextually** (Movie/Series detail → Manage; YouTube/Music
  screens; Search) and from a **Manage** section in **Settings** (Wanted & missing, Downloads &
  activity, System). New pages are pushed fullscreen with `NetflixScaffold` like the detail screens.
- Backend changes follow the review's §4.2 shapes: redacted projections (never echo API keys /
  passwords), safe defaults, and only the routes the TV actually needs now.
- Destructive actions get an explicit in-TV confirmation step with a safe default (Keep files /
  Cancel focused), and the server keeps its own defaults (no silent `deleteData=true`).
- Security audit is read-only: the report goes to `device-20261107/security-audit-20261219.md`;
  findings are not acted on in this program.
- Each phase ships an APK (versionCode/versionName continues from 1.4.17/175), installs on the TV
  in an idle window, verifies on the device, and archives its evidence.

## Acceptance

- Each numbered item has: client API/models, TV screen(s) with remote focus/Back, tests
  (widget + server where backend changes), `flutter analyze --no-pub` clean and full
  `flutter test --no-pub` green; backend `npx tsc -p server/tsconfig.json --noEmit` clean and the
  touched vitest suites green for server changes; APK built/published/installed/verified on the TV.
- Security audit report committed; no security fixes applied.
- Program track archived with evidence docs + metadata.
