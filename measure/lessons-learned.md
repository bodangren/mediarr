## Lessons Learned

> This file is curated working memory, not an append-only log. Keep it at or below **50 lines**.
> Remove or condense entries that are no longer relevant to near-term planning.

### Architecture & Design

- (2026-10-04, feature_tv_browse_playback_20261003 archive) **Run the root suite under Node 24 (`~/.nvm/versions/node/v24.18.0`), not the PATH-default Node 26.** `better-sqlite3@11.9.0` cannot compile against Node 26 (V8 API break) and no prebuilt exists, so under Node 26 every repository/schema test fails at `new Database(...)` with a bindings error — 42 files / 101 tests red, all environmental. A failed `npm rebuild` under Node 26 also **deletes the working binding first**, so the failure is sticky. Recovery: `cd node_modules/better-sqlite3 && node <npm's bundled node-gyp> rebuild --release` under Node 24. Note npm's `allowScripts` block silently no-ops `npm rebuild` ("rebuilt successfully" with no artifact). If Node 26 must become the default, upgrading `better-sqlite3` to a Node-26-compatible major is a separate, deliberate change.
- (2026-09-25, feature_tv_home_redesign_20260924) **Before you size anything in a media player, prove which layer draws it.** The FR-10 fix drove libmpv's `sub-font-size` to 112 and did nothing: `media_kit_video` renders cue text in Flutter's `SubtitleView` from `player.state.subtitle`, so the property never reached the visible text. The visible size was `32 px × sqrt(surfaceArea / 1920×1080)` — computed in **logical** pixels, so on the TV (1920×1080 at density 240 = 1280×720 logical) the factor is exactly 2/3 and the owner measured "half the size it needs to be" twice. The real knob was `Video.subtitleViewConfiguration` with `TextScaler.noScaling`. Companion lesson, the hero half of the same track: **contract drift hides behind nullable fields** — `Movie.fromJson` read `fanartUrl`, a key the server has never sent (the row field is `backdropUrl`), `LibraryItem.fromJson` silently dropped `backdropUrl`, and episode heroes fetched no metadata at all; every landscape URL was null and the UI degraded to a poster tile without any error. Pin DTO parsing with a contract test that mirrors the server serializer (`movie_response_test.dart`), and remember `flutter analyze` cannot catch a wrong JSON key.

- (2026-07-28, bug_ai_release_parser_lockdown_20260728) **`env -u FOO` does not hide `FOO` from a script that imports `dotenv/config`.** An agent tried to exercise the benchmark's "no provider configured" exit path with `env -u OPENROUTER_API_KEY … npx tsx scripts/benchmark-release-parser.ts`, reasonably expecting the unset to make the key absent. The script's own `import 'dotenv/config'` then reloaded the key straight from `.env`, the provider came up configured, and it made a **real paid API call** against an explicit instruction not to run the benchmark. Cost was trivial (1 title); the reasoning error is the point. **A shell-level unset is not a test seam for anything that loads `.env` at import time** — dotenv runs *after* the shell hands over, and by default does not overwrite… but the variable was already unset, so there was nothing to protect. Inject the absence in-process instead: stub the config resolver, point `dotenv` at an empty file (`DOTENV_CONFIG_PATH=/dev/null`), or gate on a dedicated flag. Corollary: **when a "safe" verification of a paid path depends on an assumption about env precedence, prove the assumption on a free path first** (echo the resolved value and exit) rather than proving it by making the call. The exit-1 branch remains verified by inspection only, which is the honest state to record.
- (2026-04-24, chore_test_quality_strengthening) **React test ergonomics, three rules:** DOM node identity (`toBe`) does not verify memoization — use render-count instrumentation with `React.memo`-wrapped spy components. Radix Dialog backdrop clicks need `userEvent.click(overlay)`, not `fireEvent.click`, which fails silently. Async component tests need `act()` around both renders and event fires (FilesystemBrowser's `useEffect` + API calls warn otherwise).
- (2026-07-28, bug_ai_release_parser_lockdown_20260728) **A timeout shorter than the work is a silent no-op, and a silent fallback hides it forever.** The AI release parser had never worked as shipped: the default model measured 77–88s per call against 15s/20s abort deadlines, so every call aborted, `parse()` returned regex and `parseBatch()` returned `[]` — with nothing in the logs. Three lessons. **(a) Measure latency against the deadline, not in isolation** — "the model works" and "the model works inside 15s" are different claims, and only the second one ships. **(b) Every silent fallback needs a loud signal**; the fix was not just a faster model but a warning when the configured model is unmeasured, because the next operator override can reintroduce the defect. **(c) Never zip two arrays by position when one came from an LLM.** `parseBatch` results were assigned to releases by index; cheap models truncate (observed 7-of-8 and 6-of-8 live), which shifts every later parse onto the wrong release — and that score drives auto-grab, so the failure mode was downloading the wrong thing. Make the model echo an id and match on it; leave unmatched slots empty. Fail-soft on the instruction, fail-closed on the attribution. Notably `parseFiles()` in the same file already had the length guard `parseBatch()` lacked — **when fixing a defect, check whether a sibling function already solved it.** Two more, learned when the user rejected the pinned model mid-track: **(d) "pick the best model" is the wrong frame for a long-lived app** — a pin is a maintenance debt that comes due on the vendor's schedule, so prefer a router (or an explicit fallback list) and spend the effort on making unavailability *loud* instead. **(e) Measure the vendor's quality/cost dial before accepting its default.** Sweeping `min_coding_score` 0→1 found every rung parsed the probe set correctly while cost varied **12.9×** ($0.142 → $1.827/1000 titles); defaulting to the floor and escalating only on retry buys recovery without paying for it in steady state. And **a benchmark's job is to falsify your prompt, not just rank models** — the first run scored `title` 0/46, which was not the model failing but `BATCH_PROMPT` never having had a `title` rule at all, while `PARSE_PROMPT` always did.
- (2026-04-24, chore_lint_debt_reduction) **File-level `eslint-disable` is acceptable for framework-level mismatches.** 10 files exported both components and helpers; disabling `react-refresh/only-export-components` per-file is safer than risky refactors. Prefer block-level disables for rule-of-thumb exceptions like `react-hooks/set-state-in-effect`.
- (2026-07-27, database_migration_strategy_20260713) **Drizzle SQLite gotchas and safe migrations:** `integer()` has no `mode: "bigint"`; `onDelete` is lowercase; avoid `0n` defaults. `PRAGMA foreign_keys=OFF` is a **no-op inside a transaction**, and `drizzle-kit migrate` wraps every pending migration in one — so a parent-table rebuild cascade-deletes children *and still commits successfully*. Noting the hazard (2026-07-24) was not enough; the migration path kept using `drizzle-kit migrate` for three more days. Fixed by owning application in `server/src/db/migrationRunner.ts`: pragma outside the transaction, one transaction per migration, `PRAGMA foreign_key_check` before each commit. **A hazard recorded in memory but left wired into the entrypoint is not mitigated.**
- (2026-04-09, chore_drizzle_migration) **Avoid static Bun-only imports in Node-compatible code paths.** `drizzle-orm/bun-sqlite` eagerly requires `bun:sqlite`; load Bun/Node adapters lazily via `createRequire` runtime detection.
- (2026-04-09, chore_drizzle_migration) **Bun + WebTorrent native addons can hard-crash on hosts missing libuv/N-API coverage.** Launch daemon with `bun --no-addons` to disable addon loading and allow graceful fallback manager startup.
- (2026-04-09, feature_playback_resume_sync) **Router-level Flutter widget tests must override every network-backed provider used by shell screens.** New top sections (like continue-watching) can trigger unmocked Dio calls and pending discovery timers unless explicitly overridden in `app_router_test.dart`.
- (2026-04-09, feature_notification_transports) **Treat `CI=true npm test` as the authoritative suite in this repo.** `bun test` is useful for spot checks but can hang/fail on Vitest-specific semantics; keep Bun-runner deviations explicit in track metadata.
- (2026-07-27, chore_home_network_deployment_hardening) **An intermittent failure needs repeated runs before you call it fixed, and a control arm before you call it diagnosed.** The clean-image `Rollup failed to resolve import "<dep>" from "/app/app/..."` defect names a different module each run. A probe *inside the failing build layer* settled what it is not: immediately before rollup and again after it fails, all 47 app deps resolve from `/app/app` and all 37 `@radix-ui` packages are complete; `tsc -b` passes on the same specifier seconds earlier. The files are present and resolvable — so the **"overlay write-visibility" explanation previously recorded here was wrong**, as were missing-dependency, npm-flag, fd-exhaustion, and disk-pressure. Node 22 and npm 10.9.8 each *looked* like the fix until a control arm — same added layer, stock Node 20 + npm 10.8.2 — went 3/3 green, showing the added layer, not the version, tracked the outcome. Four process lessons: **probe before adopting a workaround**; **a structural test that pins the current Dockerfile shape locks in the bug** (assert the invariant, not the status quo); **when an experiment adds a variable, add a control that changes nothing else** — every green arm measured before that control was uninterpretable; and, once a defect stops reproducing on demand, **stop running arms and make the build self-diagnosing instead** (2026-07-28: `scripts/docker-build-spa.sh` re-runs a failed SPA build under `DEBUG=vite:resolve`). Two hazards when doing that: such a wrapper **must exit with the original status, never the retry's**, or it silently converts an intermittent failure into a pass; and a multi-minute `docker build` belongs behind an env gate (`CLEAN_IMAGE_BUILD_TESTS`), not inside `vitest run`. It paid off on its first live failure and produced the lesson that outranks all the above: **measure a limit in the namespace that actually runs the code.** `ulimit -n` is **1024/1024 inside a buildah `RUN` layer** but 1048576 under `podman run` and on the host — so the earlier "fd exhaustion excluded" was a correct reading of the wrong context, and cost a week. A two-line Dockerfile settles it in 20 seconds; `podman run`, `docker exec`, and a host shell are all different namespaces from the build. **RESOLVED 2026-07-28, and the closing lesson is sharper than the namespace one: a limit is only half a measurement — measure the *demand* too.** Rollup defaults `maxParallelFileOps` to **1000**; the buildah `RUN` layer allows **1024**; measured peak demand with the limit raised out of the way was **1029 fds — five over**. That five-descriptor margin *is* the intermittency, and it explains every symptom at once (different module each run, the 118–143 band, greens for 13 builds, clean under `podman run` where the limit is 1048576). Two transferable rules. **(a) When you suspect a resource ceiling, raise the ceiling and measure peak usage; do not infer from pass/fail.** The first control run at `ulimit -n 1024` *passed*, and would have re-excluded the true cause for a third time — one green run is no more evidence of absence than it was of a fix. **(b) Reproduce the mechanism in the cheapest environment that can host it.** Setting `ulimit -n 1024` on the *host* reproduced it in 40s with the `EMFILE: too many open files` that seven minutes of container builds had never surfaced — because rollup reports the same exhaustion as `Rollup failed to resolve import` depending on which `open` loses, so the error *text* was never the defect's identity. Fixed portably in `app/vite.config.ts` (cap 128 → peak 156), not with `--ulimit nofile=`, since a rootless container cannot raise its own limit.

### Patterns That Worked Well

- (2026-04-05, bug_pipeline_integration_corner_cases) **Integration tests across service boundaries catch data-flow bugs.** Use event-emitter mocks with manual `emit()` + microtask flush.
- (2026-04-08, chore_form_standardization_completion) **useFieldArray return value is NOT stable** — do NOT put `dynamicFieldArray` from `useFieldArray` in useEffect dependency arrays; causes infinite loops. Only put primitive dependencies like `selectedPreset`.
- (2026-04-08, chore_form_standardization_completion) **Don't use explicit `id` on Radix SelectTrigger inside FormField** — FormLabel's `htmlFor` is auto-generated, conflicting with explicit `id="edit-indexer-protocol"`. NumberInput needs explicit id since it's not a Radix component.
- (2026-04-08, chore_form_standardization_completion) **`form.formState.isValid` starts false despite valid defaultValues** — use computed `canSave` from actual form values instead of `isValid` to enable save button. `isValid` only updates after validation runs, not on form reset.
- (2026-04-16, feature_flutter_search_add) **`StateProvider.overrideWith` factory returns the state directly** — use `overrideWith((ref) => 'value')`, NOT `ref.state = 'value'; return 'value';`. The `ref` inside override is an `OverrideRef`, not a `StateProviderRef`.
- (2026-04-17, feature_flutter_activity_queue) **Flutter mock class must implement ALL interface methods** — Adding new methods to `MediarrApiClient` breaks any `_MockMediarrApiClient` that uses `implements`. Must add empty implementations for `getTorrents`, `getActivity`, `pauseTorrent`, `resumeTorrent`, `removeTorrent`.
- (2026-07-24, bug_server_integrity_remediation_20260724) **Quality-profile resolution must fail closed.** Strictly reject unknown requested IDs; when no ID is requested, require the configured named default to exist. Never fall back to the first row or a literal ID, because that silently assigns the wrong policy or causes FK failures.
- (2026-04-23, bug_manual_test_player_client_findings) **SSE event contracts need explicit documentation.** Server and client must agree on event names (e.g., 'torrent:stats' not 'torrent:progress'). Add regression tests to prevent drift.
- (2026-04-23, bug_manual_test_player_client_findings) **Player-first navigation requires explicit product decision.** Admin surfaces (Activity, Search) should not be default routes. Home/Continue Watching should be the primary entry point for a media player client.
- (2026-07-27, measure_orchestration) **Verify claims against source — specs, code comments, and test *names* all lie.** Three failure modes seen: (a) specs describing code that does not exist (`filter_service_test_coverage` specified filters `FilterService` never had; `settings_and_tvsearch_test_coverage` specified `TvSearchService`, deleted six weeks earlier); (b) a code comment asserting a missing dependency — Flutter's movie Delete was a no-op "until the server exposes a DELETE endpoint" that had existed all along; (c) **a test whose title and `reason` claimed it verified an API call "fires exactly once" while its only assertion was that a dialog closed** — it passed green against `onPressed: () {}`. Grep every named symbol, and read a test's *assertions*, never its name. A task marked "human-gated" can be hiding unimplemented work. **Extend this to visual evidence (2026-09-24, tv-ux investigation):** a Phase 4b "verified on device" record cited eight byte-identical frames, one frame of the TV's own AppInstaller instead of our client, and one frame from an older build than the code it proved; a green D-pad suite meanwhile tested a hand-written mock of `HomeScreen` (`_DpadHomeProbe`) whose activation assertion was wrapped in `if (activated != null)`. Hash every artifact you cite (MD5), name the state it shows, and make tests mount the production widget — a mock proves only the mock. When behaviour is invisible (focus), instrument it instead of looking at pixels: a probe that prints `FocusManager.instance.primaryFocus` after each key press turned "not navigable" into four named defects in one run. **And match the harness to the production tree (2026-09-24):** the same probe first reported "Left reaches the rail" because it mounted `LeanbackScaffold` directly; under the real `GoRouter` shell every routed page sits in its own `ModalRoute` `FocusScope`, and Flutter's directional traversal never leaves the focused node's `enclosingScope` — so the rail was unreachable in production and reachable only in the simplified test. A finding from a simplified tree is a hypothesis until the production composition reproduces it; mount the real router/scaffold when asserting navigation.
- (2026-07-27, measure_orchestration) **Re-derive the backlog from the build, and re-run the gates before recording them as green.** Seven app tracks carrying ~106 "open" tasks were already satisfied upstream; one `npm test` + `tsc --noEmit` turned ~200 phantom tasks into a doc reconciliation. But the 2026-07-26 commit that recorded "SPA 204 files / 1960 passed / 0 failures" **also pruned the tech-debt row that `app/src/lib/msw/handlers.s6.test.ts` asserted on**, so it broke the SPA suite in the same commit that declared it green. Two rules: run the gates *after* the last edit, not before; and **never let a product test assert on curated project docs** — `tech-debt.md` explicitly instructs pruning of resolved rows, so a track-closure check pinned to its contents is a time bomb that fires on the next cleanup.
- (2026-07-26, settings_and_tvsearch_test_coverage) **A branch-coverage target on a pass-through wrapper is unfalsifiable.** `SettingsService.ts` is a 3-method delegation to `AppSettingsRepository` with zero branches, so "≥80% branch coverage" was satisfied at 0 tests. When setting coverage goals, target the layer that actually holds the conditionals — here `AppSettingsRepository.ts` (582 LOC, ~34 branch points).
- (2026-07-26, measure_orchestration) **Parallel subagents need disjoint file ownership and a single committer.** Four agents ran concurrently on one worktree with zero collisions by giving each agent its own service test files plus its own track docs, while the orchestrator retained `tracks.md`, `tech-debt.md`, `lessons-learned.md`, and every git write. Agents that share a worktree must never run `git add`/`commit`, and must never run the full suite while siblings are editing.
- (2026-05-01, feature_flutter_subtitle_quality) **Flutter detail screens should use ConsumerStatefulWidget for async sections.** Converting MovieDetailScreen from ConsumerWidget to ConsumerStatefulWidget allows subtitle inventory to load on mount without blocking the main UI. Stateful local loading keeps the scaffold responsive while async data populates.
- (2026-05-01, feature_flutter_subtitle_quality) **Reusable bottom sheet pattern with callback refresh keeps detail screens in sync.** SubtitleSearchSheet and QualityUpgradeSheet both accept `onDownloaded`/`onGrabbed` callbacks that trigger parent reload. This avoids provider complexity for one-off modal flows.
- (2026-05-05, webtorrent_download_management) **Enhance existing pages before creating new ones.** The ActivityQueuePage already had core torrent management; adding sort/filter/search/SSE/priority to it was faster and more maintainable than building separate DownloadList/TorrentRow components. Reuse existing DataTable and API patterns.
- (2026-05-06, dashboard_statistics) **Integration tests using `createApiServer` verify end-to-end route wiring.** Mocking prisma at the API server level tests the full request/response cycle including Fastify route registration, error handling, and JSON serialization. Two integration tests replaced the need for a full browser smoke test when browser-harness was unavailable.
- (2026-06-19, feature_scheduler_automation_dashboard) **Cron validation parity + hot-reload pattern:** Backend node-cron validate and frontend CronIntervalPicker share the same library; Scheduler.reschedule stops old + schedules new with no-op early-return on same expression, triggered by PUT /api/scheduler/:taskId/interval.
- (2026-07-04, bug_app_modal_close_behavior_20260703) **Radix Dialog test ergonomics:** Radix `useEscapeKeydown` listens on `document` in capture phase, so `fireEvent.keyDown(window, ...)` never triggers `onOpenChange` in jsdom. Add a bubble-phase `window` listener for tests (bail on `defaultPrevented` to avoid double-firing), and expose `data-testid="modal-backdrop"` + an overlay `onClick` fallback so `fireEvent.click(backdrop)` works alongside Radix's `pointerdown` dismissal.
### Shared Type Contracts

- (2026-05-26, chore_type_contract_sharing) **Zod schemas as shared contracts prevent server/app type drift.** Extract duplicate interfaces to `server/src/contracts/*.ts` with Zod schemas. App imports via `@server/contracts/*` alias (configured in tsconfig.app.json and vite.config.ts). Server-specific fields (Buffer, File) extend the shared base type. Changes to shared schema cause compile errors in both workspaces.
- (2026-06-07, bug_variant_subtitle_test_coverage) **Measure workflow + SubtitleVariantRepository mock patterns:** (a) Clean the tree first — run `git status` before any work and `git checkout --` pre-existing drift; skip full-project tsc (~108s, exit 124 under supervisor) in per-task attempts, trusting per-file diagnostics + targeted vitest run. (b) Mock SubtitleVariantRepository with `vi.hoisted()` factory, `vi.mock(...)` with `fn().mockImplementation(() => mock)`, mocking only the 2–6 methods each service calls.
- (2026-06-08, chore_close_drizzle_migration_20260607) **Drizzle mock-naming convention:** after the Prisma→Drizzle migration, rename all Prisma-named test helpers (`createPrismaMock→createDbMock`, `createMockPrisma→createMockDb`, `makePrisma→makeDb`, `makeMoviePrisma→makeMovieDb`) across test files. The old names cause false-positive grep hits during migration closeout and confuse new contributors. 30 test files, 4 helper names, 278 total occurrences renamed in S5.
- (2026-06-12, chore_test_infrastructure_hardening_20260612) **MSW `setupServer` can hang/leak handles with Vitest's default threads pool; prefer prop injection over `vi.mock`.** Switch to `pool: 'forks'` (or isolate the server per file); raise `testTimeout` for modal/user-event suites; pair with `userEvent.setup({ delay: null })`. Passing callbacks (e.g., `searchMovies`) as props removes per-file API mocks and keeps tests deterministic when run together.
- (2026-06-13, chore_untested_server_services_20260526) **Scheduler mock patterns + vi.useFakeTimers caveat:** `vi.mock('node-cron')` with `vi.hoisted()` exposing scheduleMock/validateMock + tasks[] registry; schedule returns `{ stop: vi.fn() }`; clear tasks in beforeEach. **`vi.useFakeTimers()` blocks `setTimeout`-wrapped indexer timeouts** (e.g., `MediaSearchService.searchWithTimeout` with `INDEXER_TIMEOUT_MS = 30000`). Fix in `bug_mediasearch_timeout_tests_20260630`: expose an optional `timeoutMs` on `searchAllIndexers` for tests, use `vi.useFakeTimers({ toFake: ['Date'] })` when only `Date.now()` needs pinning, and run timeout assertions with real timers + a short injected timeout.
- (2026-07-27, database_migration_strategy_20260713) **`scripts/` cannot statically import from `server/`.** Root tsconfig is `module: nodenext`, `server/` is `module: preserve`; a static named import across that boundary yields a default-only CJS namespace and dies at load with *"does not provide an export named …"*. It had silently broken `reconcile-migration-compatibility.ts`, so the documented `npm run migrate` could not run at all on Node 22. Use dynamic `import()` in `scripts/`, and always execute a new script once — a passing typecheck proves nothing here.
- (2026-07-03, chore_app_pre_existing_failures_20260630) **Umbrella cleanup tracks with >100 failures should be split after initial cataloging.** Fixing typecheck errors and the most obvious runtime guards first quickly narrows the failure surface; the remaining failures then cluster by root cause (modal wiring, API drift, validation UI, view props). Smaller tracks are easier to validate and less likely to time out during full-suite runs.
- (2026-06-29, scheduler_persistence_missed_task_recovery) **Scheduler durability pattern:** keep Scheduler DB-agnostic with injected AppSettings-backed state; persist nextRun on schedule/reschedule/execute, clear on stop, and call `start()` after registration for one missed run per task. Health endpoints expose live state additively.
- (2026-06-20, release_v1_cut_20260607) **Release-Cut Retrospective:** The open-ended testing tail cost ~2 weeks of continuous corner-case testing across 12+ subsystems; while the suite found 7 bugs, the diminishing-returns churn delayed the highest user-facing value tracks (Scheduler dashboard, Flutter media detail). The value-first reordering — cutting remaining untested services to post-v1.0 and shipping the scheduler + Flutter detail as v1.0 gate features — recovered delivery momentum. For future cuts: ship value over coverage, draw a hard line at the stated scope, and defer exhaustive testing to post-release.

## 2026-11-08 — Few scripts, more judgement; the harness is part of the product

The owner corrected two long-standing habits in one turn:

1. **Scripts are a liability when the step needs judgement.** The inherited automation was a stack
   of DOM scrapers and regex over rendered pages; they broke silently and needed constant repair.
   Rule: if a step involves judgement (what to download, which subtitle matches, whether a page
   changed, why a run failed) it belongs in an agent turn with tools. A script is justified only
   for stable APIs, maintained CLIs (`yt-dlp`, `ffmpeg`, `beets`) and bookkeeping (ledger, receipts,
   retention math, quarantine manifests). When an agent run replaces a script, delete the script.
2. **The DSH harness is an integrated part of the system**, not an external tool: scheduled tasks,
   the client-error triage loop and the Measure guard all run on it. Its plugin is therefore
   versioned in this repository (`automation/dsh-plugins/dsh-measure-guard/`) with the profile copy
   as a deployed instance. Same rule as the server and client: owned, versioned, evolved.

Also recorded: untracked work is *not* someone else's — every file in the tree is owned here, so
leave nothing untracked (commit it or delete it) and never assume another session will finish it.

## 2026-11-08 — Priority only matters if the queue can drain; measure the blocker before the feature

Building the viewing-priority system end to end produced three lessons:

1. **Ordering beats insertion order only when work can actually happen.** The wanted queues held
   1,740 rows and zero configured subtitle providers, so the ordering moved ~9 % of the queue to the
   front of a queue that idles by design. Measure the *blocker* (no credential, no indexer) before
   optimising the order; then say so in the UI instead of letting the list imply progress.
2. **A missing item is a modelling problem, not a display problem.** A missing episode has no
   playback progress of its own, so "rank by what we watch" silently degraded to "rank by added
   date". The fix was to inherit series-level activity from sibling episodes — the same aggregation
   now shared by the acquisition list and the subtitle queues (`aggregateSeriesProgress`).
3. **"Nothing to pass through" is a valid, valuable measurement.** The TV-client task assumed a
   wanted surface existed; `grep` proved zero references and zero priority usage. Closing the task
   with that evidence is progress — inventing a screen to satisfy a task would have been the defect.


## 2026-11-08 — Ships in the order the review says, and never fix a panel you do not own

The Adult library went from schema to a device-verified section in one stretch. What kept it honest:

1. **Every surface was verified where it runs.** SPA in Chrome, TV over ADB, quarantine on the real
   filesystem with a throwaway file — not "tests pass, therefore it works". The TV exposed a real
   defect the widget tests missed (the remote centre button did nothing because the card only handled
   tap and the test had used a `Shortcuts` wrapper the app does not have).
2. **Three different model families reviewed the same screenshots and disagreed productively.**
   Kimi caught the cropped stills and the silent paging, MiMo caught the clipped review badge and the
   white-on-white Wanted pill, MiniMax caught the seek-target size and the flattened review bucket.
   But all three attributed the TV box's own system overlay to the app; grep proved it was not ours.
   **Never implement a fix for UI you cannot find in your codebase.**
3. **Batch work that spawns processes must yield.** Five concurrent ffmpeg thumbnail batches stalled
   the event loop to 16.9 s and the TV reported "server unreachable". The fix was not "do less", it was
   single-flight + `-threads 1` + a 200 ms yield per item — the backfill then finished with 1 ms lag.
4. **Deletion is a two-step move, never a delete.** The quarantine engine plans purely, defaults to
   dry-run, copies+verifies across devices, and its delete function refuses any path outside the
   quarantine root. A destructive API that cannot be pointed at the library is worth the extra code.

## 2026-11-08 — Live schedules find what unit tests cannot

The YouTube track's biggest defects were invisible until the poller and downloader ran on a schedule:

1. **A channel URL returns tabs, not videos.** `--dump-single-json` gave `seen: 0` because entries were
   nested under Videos/Shorts/Live tabs. A silent zero is indistinguishable from "nothing new", so the
   flattening is now tested — and the live poll (463 entries) is the check that matters.
2. **Codec choice is a device contract, not a preference.** "Best quality" downloaded AV1+Opus, which
   this 32-bit TV cannot decode at all; after that, 1080p60 High@4.2 played at ~2 fps while 1080p24
   High@4.1 movies play smoothly. Downloads now transcode to the profile the box is proven to handle
   (H.264 High@4.0, 1080p30, AAC, faststart) — measured with ffprobe and confirmed on the device.
3. **An open format selector can fail on real videos.** Requiring mp4a audio failed whole videos because
   YouTube served only opus; require only what the device actually needs (H.264 video) and let ffmpeg
   normalise audio.
4. **A claimed download must be recoverable.** A process that dies leaves rows DOWNLOADING forever;
   stale claims (>30 min) return to PENDING at job start. This was found by running two overlapping
   jobs, i.e. by operating the thing rather than reasoning about it.
5. **Quarantine reuse beat a second delete path.** Retention uses the Adult quarantine engine (pure plan,
   dry-run default, manifest, guarded restore/purge), proven by moving a real 57 MB video and restoring
   it byte-identically.

## 2026-11-08 — Data imports do not require stopping the server

Mediarr's SQLite database runs in WAL mode, so one-off data imports (jellyfin-go watched statuses,
library backfills) can be done with plain `sqlite3` INSERT/UPDATE statements while the daemon keeps
serving the TV and SPA. Stopping `mediarr.service` for the watched import was unnecessary and briefly
interrupted playback; the backup (a file copy) is still the right first step, but the service stays up.


## 2026-11-09 — live-system lessons from the automation/client round

1. **A focus widget must fire selection exactly once.** Long-press support was added for context
   menus and accidentally made `onSelect` run on both key-down and key-up. One remote press pushed
   two playback routes (two `PlaybackScreen`s) and produced a "random" episode-resume failure that
   survived several wrong theories; pin the down/up contract with widget tests.
2. **Media players drop seeks while loading.** Resume retries must be gated on `status == playing`
   and a known duration; spending the retry budget during buffering silently guaranteed a 0:00 start.
   Also: compare the same enum type — a `PlaybackStatus` vs `MediaPlayerStatus` comparison compiled
   and was always true.
3. **Node ABI matters for maintenance tooling.** The repo's native modules are built for Node 24
   (ABI 137); running drizzle-kit or tests under the default shell Node 26 fails with
   `ERR_DLOPEN_FAILED`. Run server tooling with the nvm Node 24 PATH.
4. **Restart hygiene is part of correctness.** Plans/claims (YouTube DOWNLOADING), error watermarks
   and retry budgets all need a boot-time reset or explicit retry policy; otherwise a restart looks
   like data loss or a permanently stuck item.
5. **No hardware encoder here.** VAAPI/QSV both fail on this i5-2540M, so YouTube normalisation is
   CPU-bound (~1.7x realtime with ultrafast); prefer remux when H.264<=1080p<=30fps, and record the
   throughput ceiling rather than promising a backlog date.

## 2026-11-09 — fixing a bug means updating the tests that pinned it

1. **Characterisation tests encode the bug you are about to fix.** `ReleaseParser.golden.test.ts` and
   `LibraryScanner.test.ts` each carried a “known defect” block asserting the *old* behaviour (season
   range → season-1 pack; unreadable directory → throw). The fixes turned the full suite red until those
   blocks were rewritten to describe the cure. When a defect is fixed, flip its characterisation test in
   the same increment — otherwise the suite actively defends the bug.
2. **Tests must not match transient UI state.** A shell test matched the Wanted link as `/^wanted$/`, but
   once the badge count loaded the accessible name became “Wanted 1516”, so it only passed while the
   badge was empty. Match stable prefixes and assert the contract (`aria-current`), not the moment.
3. **One playback-state model should render everywhere.** The same per-item progress drove the TV chips,
   the TV movie detail, the SPA movie list/detail and the SPA episode rows only after each surface was
   taught the vocabulary; missing one (SPA series detail) reads as “the product forgot” even though the
   data was correct. Prefer one shared helper (`watchChip`) over per-screen formatting.
4. **Server-provided artwork beats per-client lookups.** Filling `ContinueWatchingItem.backdropUrl` made
   the TV hero show real backdrop art without a second detail fetch — a dead field was silently forcing
   fallbacks. Watch for fields hardcoded to `null` and wire them at the source.
5. **Report the delivery surface with the same rigor as the code.** The owner-facing report is served
   `no-store` with a 300 s meta refresh; `performance.navigation.type === 'reload'` in Chrome is the proof
   it refreshes, not a reading of the HTML.

## 2026-11-09 — “aligned 5” is not five units of progress

1. **Log lines are not evidence; the ledger is.** The subtitle sync journal said `aligned 5` every cycle
   while the JSON ledger grew by ~1–3. The work was real, but bookkeeping lost it: state was saved only at
   the end of a cycle, and frequent server restarts during repairs discarded completed alignments. Fix:
   persist after each candidate, then re-measure the ledger, not the log.
2. **Hash the output you write, not the input you read.** `alignOne` stored the pre-alignment SRT hash and
   then renamed the aligned file over it, so the next cycle always saw a mismatch and realigned the same
   files — one wasted double ffsubsync pass per alignment. Storing the aligned output's hash made every
   `ok` entry match its file (verified 141/141) and stopped the repeat work.
3. **Check the invariant directly when numbers disagree.** The discrepancy was resolved by hashing files
   against stored hashes (0 mismatches after the fix), not by re-reading the logs more carefully.
4. **A rate needs a window and a source.** "5 per 30 min" was a capacity guess; the measured value came
   from `syncedAt` timestamps inside 24 h (3.6–3.7/h) and is now exposed by the API and rendered in the
   report, so every document quotes the same number.

## 2026-11-10 — the test runtime is part of the build

1. **The default `node` on this box is newer than the project's runtime.** Running the full server suite
   under `node v26.7.0` failed 22 files / 58 tests (native SQLite/`better-sqlite3` and Fastify teardown
   errors: `Cannot read properties of undefined (reading 'close')`), while the same suite under
   `~/.nvm/versions/node/v24.18.0` is 306 files / 2,855 tests green. Always run the server suite with
   `PATH="$HOME/.nvm/versions/node/v24.18.0/bin:$PATH"`; report the runtime alongside the counts.
2. **A focus cue can change measured layout.** `FocusableAction` animates its padding away when focused,
   so the same pill measured 72 px unfocused and 58 px mid-animation focused; giving the hero pill a fixed
   outer height restored the mockup's equal-pill contract and kept the focus ring intact. When a widget
   test measures geometry, fix the geometry, not the test.
3. **Wrapping beats scaling for a row that must not clip.** Three hero pills overflowed a 543 px hero band
   by 15 px; a `Wrap` keeps every action reachable at narrow shell widths instead of scaling or clipping.

## 2026-11-10 — a package replace can take the TV's home away

1. **`adb install -r` clears the app's preferred HOME binding.** With the stock Amlogic launcher
   user-disabled (kiosk setup), the next reboot had no default HOME and Android sat on the blank
   system `FallbackHome`; the app itself was fine (manual launch 667 ms, no crash). A kiosk box must
   keep the stock launcher **enabled as a fallback** and every update path must re-assert
   `cmd package set-home-activity` after the replace.
2. **"The TV is broken" can mean the TV is not on the LAN.** For hours the client could not reach the
   server while the server was healthy and listening on `0.0.0.0:5174`; a `/24` ping sweep plus
   `ip neigh` showed the box was absent from the network. Check LAN presence before touching server
   config, and quote the measurements (ping/ARP/scan) rather than guessing.
3. **Recovery needs a no-ADB path.** The in-app Settings escape hatch opens Android's Home settings,
   and the stock launcher is one `cmd package set-home-activity` away; both are documented so the
   owner is never locked out of a blank screen.

## 2026-11-14 — a status reporter is not an operator

1. **Delivery ≠ execution, and execution ≠ doing the work.** Every scheduled prompt fired, but the
   daily orchestrator was written as an API reconciliation + receipts pass; the Hermes acquisition
   pipeline (wanted list → TPB via bridge → `transmission-remote --add` → fetch-monitor import) was
   paused on 2026-11-10 and never ported. Eight days of receipts, last pick `2026-11-10T03:56`, zero
   new media. Every run must change state or name its blocker — and a standing blocker must be
   escalated to the owner, not journaled again.
2. **The REST API is a client contract; an operator uses the system.** Automating through `/api/*`
   reduced the brain to a dashboard: read state, print a table, exit. The operator path is read-only
   SQLite + the filesystem + Transmission + the browser bridge + maintained CLIs. Delete the
   API-client scaffolding (the zimuku REST/bridge script went) or it becomes the default thinking.
3. **Never schedule a first run in the future.** The backup and adult-discovery tasks were created
   with `DTSTART` a week ahead, so a week passed with zero backups. The daily operator now also takes
   a `.backup` whenever the newest backup is older than 7 days — self-healing beats scheduled hope.
4. **A dead swarm is not a broken pipeline.** After the picks were restored, TPB movie/TV swarms
   delivered 0–25 kB/s while a distro ISO on the same daemon moved 4.6–6.2 MB/s: the throughput path
   was fine, the chosen swarms were not. Prefer seeders over codec when delivery is the goal, verify
   the pick in `transmission-remote -l`, and watch throughput before calling it success.
5. **Wire the harness at the same time as the docs.** Symlinking `automation/skills/*-operator` into
   `~/.claude/skills/` made them appear in the live skill catalog immediately; prose without runtime
   wiring gets forgotten by the next session.

## 2026-11-14 — "seeded" is not "deliverable", and buffered logs look like a hang

1. **Tracker seeder counts are not throughput.** The three requested movies were already YTS 1080p
   releases; their public trackers returned *lists* (47 peers, "33 seeders") yet Transmission
   connected to 0–1 of them and moved 0 bytes, while TPB-swarm and adult releases on the same client
   moved 4–5 MB/s. Queue limits (raised 5 → 12), bandwidth priority, tracker injection and
   re-announce were all correct and still did not help. Before promising a download, verify a
   *connected peer that is sending*, not a seeder count on an index page; YTS 720p fallbacks behaved
   the same, so it is a swarm/peer-reachability issue, not a resolution choice.
2. **A redirected Python job is not stuck — it is buffered.** A translation job with an empty log for
   minutes looked hung; `python3 -u` showed steady progress (12 cues per batch). Always run long
   background jobs unbuffered and log progress per batch, and never `pkill -f` a pattern that also
   matches your own shell command line (it killed the wrapper and the new job with it).

## 2026-11-15 — "alive" means files and rows, and the pipelines proved it

1. **A scheduled pipeline is alive only when its receipt, the files on disk and the DB rows agree.**
   Verified tonight end to end: the weekly music run filed 3 tracks + resolved a stale review →
   `MusicTrack` 222; the weekly adult run queued 3 picks and dropped 8 duplicates with reasons;
   the daily media operator queued an OITNB pick, generated Archer S08E02 subtitles with the new
   translation pipeline, and reported an honest dead-swarm blocker; the 04:30 backup exists with
   `PRAGMA integrity_check = ok`. Check all three artefacts (receipt, disk, DB), never just the receipt.
2. **Concurrent sessions duplicate queue entries; converge instead of stacking.** Two operator
   sessions produced 3 × Turner & Hooch and 4 × OITNB S01 attempts. The daily contract now dedupes by
   infoHash/title before adding and converges duplicates (owner-priority release + best-progressing
   one, stop the rest, never delete data).
3. **ASR+translation removes the "needs an owner decision" class of subtitle blockers.** American Dad
   S01 had no subtitle streams at all and was parked as owner-decision; it is now a background batch.
   Before parking a subtitle gap, check whether the audio alone can produce the English source.
4. **Check whether a pack is already bilingual before merging English into it.** Rick and Morty S08
   arrived as 简英; merging the embedded English duplicated every English line. The merge tool now
   refuses when >50% of cues already carry English (`--force` to override).

## 2026-11-16 — an unmounted drive took the whole operator down, silently

1. **A symlinked library needs a durable mount, or every run after a reboot lies to you.** `/data` and
   `/config` are symlinks into `/run/media/daniel-bo/4TB`, which had **no `/etc/fstab` entry** — it was
   only ever mounted by udisks. After the owner's reboot it did not come back, so `mediarr.service`
   crash-looped **11,139 times** for ~18 h on `Persistent configuration storage '/config' is not
   writable`, and every symptom downstream (no picks, no imports, no backups, transmission at 0 B/s,
   the operator guard reporting "no backup, no run ever recorded") was that one cause. Fix: a
   UUID-based fstab line with `nofail,x-systemd.device-timeout=15s`. **Check `findmnt` on the media
   root, not just `systemctl is-active`, before diagnosing anything else.**
2. **A daemon that survives the outage can still be dead.** After the drive came back, transmission
   was "active" with every torrent `Idle` at 0 B/s: its tracker announces had all timed out while the
   library was gone and the next retry was an hour away. Restarting the daemon fixed it immediately.
   "Service is running" is not "service is working" — verify with a real transfer rate.
3. **The guard's staleness messages are symptoms, and they can be wrong about the cause.** The guard
   read its own state from `/config`, so an unmounted drive made it report "no backup found" and "no
   operator run has ever been recorded" while both existed on disk. Diagnose the substrate before
   believing a status line.

## 2026-11-16 — the TV client's focus model was the defect, not the individual screens

1. **Flutter's directional focus is geometric, and geometry does not know your layout.** Three of the
   owner's seven reported defects were one cause: two-pane screens whose widget tree does not match
   the rendered order, and prompts with no focusable controls. Every hop that matters has to be named
   explicitly (`FocusNode` + a key handler), and `EpisodeList` had an `onExitUp` callback defined but
   never wired by its host, so Up from the season chips fell through to geometry.
2. **A modal must own the remote while it is open.** The end-of-playback prompt let its keys fall
   through to the transport HUD, which seeked instead of traversing; the HUD also *rendered behind*
   the prompt scrim and grabbed focus after its auto-hide timer, so the remote appeared dead on a
   screen that looked interactive. Route keys prompt-first, never render the HUD under a prompt, and
   suppress the auto-hide focus grab while a prompt is up.
3. **Read the pinned tests before overriding a behaviour.** Making Left from the episode rows cross
   into the left pane looked like a focus improvement until `library_dpad_test.dart` failed: Left
   -> rail is a pinned shell contract. The change was reverted and only the genuinely undefined hops
   were made explicit. Same for the 2026-11-07 contract that Down from the CTA enters the episode
   list — new linearisation must not undo an earlier owner-driven fix.
4. **An ellipsed title is a layout bug, not a text bug.** "How I Met Your Mother" was clipped not
   because of `maxLines`/ellipsis but because the hero sat in a 4/9 pane (~300 px) at a fixed 44 px
   font. Measure the available width first; the fix is auto-shrink by measurement
   (`fitTitleFontSize` over `TextPainter`), not a smaller hardcoded size.
5. **Badge truth must come from the same classifier as the audit.** The subtitle badge is folded from
   `VariantSubtitleTrack` with the exact language-code sets `coverageStatus` uses, so a badge and the
   coverage report cannot disagree; and an *unknown* availability hides the badge instead of claiming
   "no subtitles", because several list payloads still do not send the field.

## 2026-11-21 — the weekly music run's "bot wall" was two silent tool-selection defaults

1. **`--cookies-from-browser chrome` picks the keyring backend from the desktop environment.** This
   host is Lubuntu/LXQt, which yt-dlp maps to BASIC_TEXT, so Chrome's v11 cookies are never
   decryptable ("cannot decrypt v11 cookies: no key found" — 233 of 234 cookies dropped) and YouTube
   answers "Sign in to confirm you're not a bot". The owner was signed in the whole time;
   `chrome+gnomekeyring` reads the `Chrome Safe Storage` key from the unlocked Login keyring and
   works. Diagnose by checking cookie decryption, not by blaming the owner's browser session.
2. **yt-dlp ≥2026.10 needs a JS runtime for YouTube signature solving.** Without one it still
   resolves titles but offers only images ("Only images are available for download"), which reads as
   "no audio format" rather than "no runtime". `--js-runtimes node` (node v24 via nvm is on PATH)
   fixes it; the cookie fix alone leaves the run unable to download a byte of audio.
3. **Silent defaults must be pinned in the playbook.** The verified command now lives in
   `automation/skills/music-operator/SKILL.md`, `automation/prompts/music-ingest-weekly.md` and
   `automation/agents/music-pick.md`. A runbook that says "always pass cookies" without the keyring
   suffix will regress the next Sunday, and the failure looks like the owner being signed out.

## A control must own the keys it needs (TV music seek)

The now-playing view shipped with a decorative progress bar, so the music acceptance list's "seek"
had no control at all on the TV. `FocusableAction` only ever handled Select (and the Menu/long-press
context menu), which meant an arrow key was always navigation. The fix is a small, general seam:
optional `onArrowLeft` / `onArrowRight` callbacks that consume the direction only where provided, so
a seek slider can own Left/Right while every other item keeps D-pad navigation. Lesson: when a spec
says a capability must be reachable with the remote, check that *some* focusable owns the key, not
just that the state has a method.

## Stale Measure checkboxes are not open work

Several `[~]` tasks in the migration tracks were already finished (the American Dad S01 batch, the
five "User Manual Verification" checkpoints) and only the checkbox was stale. Before rebuilding
anything, verify the claimed state against the DB, the filesystem and the plan's own evidence; then
close the task with the measurement and move on. Re-running work to satisfy a checkbox wastes hours
and can even undo verified state.

## A tool that returns only non-media formats is a stale tool, not a silent video

Every YouTube podcast download failed with `Requested format is not available`, the message yt-dlp
gives when a selector matches nothing. The tempting reads were "this video is unavailable", "SABR
hides formats again", or "the tunnel timed out". The decisive probe was `yt-dlp -F` on the failing id
**and** on a video that had already downloaded: both listed only storyboards (`sb0`–`sb3`). A public
video that has no audio or video formats at all means the extractor can no longer see the player
response — YouTube changed under the pinned release (2026.10.26). `yt-dlp -U` to 2026.11.23 restored
the full list (137+251) and a real download finished in 2:53. Lesson: when a whole source fails
identically, test the tool against something known-good before triaging the source; for yt-dlp the
release version is the first hypothesis and `-F` is the cheapest evidence. Give the same failure
class one retry policy on every path (scheduled worker and SPA route), or a manual retry can park
rows for longer than the automation would have.

## A rollback you never executed is a hope, not a guarantee

The migration track recorded the Hermes cutover as reversible ("disable, never delete") and kept a
snapshot of `jobs.json`. When the closeout finally tested rollback (2026-11-27), the runtime was gone:
`~/.hermes/hermes-agent/` had been deleted, so the CLI and the systemd unit both pointed at a missing
interpreter, and `hermes-gateway.service` had been running for twelve days as a zombie from deleted
files with no jobs configured. Reversibility has to be *exercised* while the old system is still
installed — one restore attempt, written down with its output — or it is only a claim. Keep the old
runtime on disk until that test passes; a snapshot without an interpreter is data, not a path back.

## A monitor threshold is a cadence claim; make it per task

The substrate watchdog checked every expected scheduler task against one 180-minute staleness limit,
but `subtitle-wanted-priority` runs daily at 06:30 — so it was "stale" for 21 hours of every day and
raised **156 critical alerts in five days**, burying the 11 real ones. The fix is a per-task override
(`maxTaskStalenessMinutesByTask`), and the general rule: whenever a freshness rule is global, ask
which job in the set has the longest legitimate gap, because that job defines the noise floor of the
whole monitor. The same reasoning had already been applied to the heartbeat (90 min → 1560 min) and
to the final scheduler staleness review; it just had not reached the task list.

## A counted file is not verified content: one align workdir wrote S10 dialogue onto S4 and S6

The nightly subtitle pass on 2026-11-28 found TWD S4 (16) and S6 (16) `.zho.srt` sidecars that were
bilingual, >350 cues, and passed both "MKV=16, ZHO=16" receipts — but contained **Season 10
dialogue**. The reproducer is copy-paste: the ad-hoc import scripts `import_twd6.py` and
`import_twd4b.py` each set `WORK=/tmp/zmk_twd10/align` and skipped ffsubsync when
`E##.aligned.srt` already existed (true, from the S10 import), so they copied the S10 aligned SRTs
under the S4/S6 names. The S4 pack itself was a valid RAR v6 that 7-Zip could not decode
("Unsupported Method") and had extracted to sixteen 0-byte files — another reason the script's
`if aligned.exists()` branch mattered.

Detection took one comparison: the S4/S6 first cue `训练日 / Watch your ranks. Watch your files.` is
S10E01's opening, and S04E01's last cue sat at 50:04 on a 43:00 episode. A text-signature grouping of
all 2,703 library sidecars isolated exactly the 32 bad files (16 S4/S6/S10 triples) and found no
other contamination. Rebuilding from the genuine season packs into fresh per-episode work dirs (one
ffsubsync pass each) gave 100% token overlap on 16/16 S6 and on the S4 set.

Rule: **a file count, a parsable SRT, and an `ffprobe ok` are not content verification.** Every
pack-derived sidecar must be checked against *that pack's* dialogue (first cue + token overlap) and
against the video runtime (last cue vs duration). Keep per-item work directories — never reuse
another item's align output — and distrust a "peer-acquired" receipt until a cue is read.

## Old single-episode swarms are dead; a complete pack with one file selected revives them

Repairing TWD S10E16 (the 32:36 GalaxyTV release, 11 minutes of runtime missing) showed the TPB
seeder counts for 2020-era *single-episode* torrents are not trustworthy: the 1080p AMZN WEB-DL
(16 SE), 720p AMZN WEBRip (13 SE) and playWEB (2 SE) releases each resolved metadata and then sat at
**0.00% availability / 0 downloading peers** — the listed seeders were all DHT-unreachable. Two extra
traps cost ~8 minutes and ~13 GB of queued (not downloaded) data: the "S10 COMPLETE" `i_c` pack was
uploaded 2020-04-27, *before* E16 aired, so it contains only E01-E15; the GalaxyTV "COMPLETE REPACK"
in the queue carries the identical truncated 366.7 MB E16.

The working pattern is: search for a **post-airing complete BluRay pack** (BORDURE S10, 55 SE,
uploaded 2021-07) and add it with only the needed file selected —
`transmission-remote -t <id> -G all` (no-get every file) then `-t <id> -g <index>` (get just E16) —
so a 135.8 GB pack costs 6.65 GB of transfer. Verify the wanted size, not the torrent size. Note for
transmission-remote: lowercase `-g` is *get*, uppercase `-G` is *no-get*; reading the `Get` column
after the change is the only safe confirmation, because applying them to the wrong indices silently
downloads the wrong files.

## A negative signal must be the exact complement of the positive one

When the owner asked to track music skips as "an anti-indicator of what I want", the cleanest design
was not a new heuristic threshold but the *inverse* of the rule that already existed: `applyMusicProgress`
counts a play at 90 % of the duration, so leaving before 90 % is precisely a rejection. One constant
shared by both makes the signals mutually exclusive — a listen can be a play or a skip, never both —
and removes the usual "skip detection" guesswork. The second split (early = before 50 %, or 30 s when
the client has not learned the duration yet) distinguishes "didn't give it a chance" from "gave up
near the end", and only the early one is treated as strong evidence. Follow-on lesson for
recommenders: a skipped track and a never-played track look identical in play-count-only data, so any
"what do you like" model built on positives alone keeps proposing what was explicitly rejected.

## A written rule does not fix a habit: the same align-workdir leak recurred the same day

Hours after the S4/S6 contamination lesson above was written, the 12:00 import pass wrote S10 dialogue onto the four TWD S5 episodes it filed, and the 16:00 pass wrote it onto all sixteen S7 episodes. Both used ad-hoc scripts (`/tmp/import_twd7.py`, the S5 variant) with `WORK=/tmp/zmk_twd10/align` and an `if not aligned.exists()` skip, and both receipts passed the placement on a count test ("MKV=16, ZHO=16, no sidecar under 50 cues"). Three seasons in one day is not an anomaly to document again — it is a missing gate. A lesson paragraph is read when someone remembers to read it; the gate has to cost one command.

`automation/scripts/verify-zho-sidecars.py` is that gate. It takes `--season-dir` and optionally `--pack-dir`, and fails on: a title-card season label that disagrees with the folder (`行尸走肉 第十季第五集` in Season 7), a last cue past the ffprobe runtime, fewer than 400 CJK characters, or Chinese-token overlap under 98 % against the matching pack file. The media-operator skill makes it a precondition of the receipt, so "done" now means the verifier passed, not that files exist. Negative controls on the actual 2026-11-28 bad files: the S7E01 S10-dialogue sidecar failed on runtime (50:01 on a 46:04 episode) and the S7E05 one failed on both runtime and the `第十季` card.

Also worth keeping: a library-wide cross-episode text-signature audit (first 80 CJK lines of every `SxxExx.zho.srt`) is cheap (2,497 files, seconds) and isolated the four bad S5 files even though their filenames were correct. The one remaining hit is `Archer S06E06` (its sidecar carries S06E01's dialogue; embedded-English overlap 0.006 vs 0.423 for E01) — pre-existing from 2026-10-01, not from this leak; flagged for the nightly subtitle pass.

## The TV client is the delivery surface

On 2026-11-28 the owner asked for collection/season "request" actions and TMDB "similar" lists. They were
built, tested and reported as delivered — in the React SPA. On 2026-11-29 the owner answered: *"The TV
client is the only interface I use. You gave me 'search subtitles' but you didn't give me any of the other
things I asked for."* Nothing was broken; the delivery target was wrong. For owner-facing features, the
Flutter TV client is the acceptance surface and the SPA is a management/back-office extra. A feature is not
done until it is on the living-room device and installable (APK built, published, installed, launcher
re-asserted). Write feature tracks with the TV screen in the acceptance criteria from the start.

## Subtitles are operator work: diagnose, then acquire — never "configure a provider"

Twice on 2026-11-29 I broke the owner's trust on subtitles: first by telling them to configure a
subtitle provider (the provider APIs were removed **by owner decision** — subtitle acquisition is the
zimuku browser SOP plus hand-built ASR+translate when zimuku has no pack), then by building a client
"Search subtitles" button that called the dead provider automation and returned `200/0`, so pressing it
produced no queue and no signal. The correct shape is: the client appends a durable request to
`/config/subtitle-requests.jsonl`; the operator run reads pending requests first, and for an item that
already has Chinese subtitles it **diagnoses before regenerating** — is the track registered, is the
language code one the player auto-selects (`zho`/`chi`/`zh-hans`/`zh`), is the SRT structurally valid
and inside the video duration, is it aligned? Only a genuinely broken/misaligned/misassigned sidecar is
rebuilt (keeping `.orig.bak`). American Dad S1 looked "not loading" only because its valid sidecars
carried `languageCode: "zh"` while the player accepted everything except plain `zh`.

## Album requests are album work: verify the track list, tag before beets, know which surfaces are dead

Owner request 2026-12-03 (*"the first four albums from metallica, megadeth, iron maiden … first two
from Brad Sucks"*) surfaced three facts worth keeping. **(a) The Pirate Bay music swarms are dead
here** — a 320 kbps *Kill 'Em All* magnet with a listed seeder sat at `Availability: None`, 0 peers,
no metadata after being started; a run that keeps retrying music torrents burns its whole window. The
working surfaces are the artist's own release page (bradsucks.net links per-track MP3s) and
**archive.org full-album audio items** (metadata API lists per-track title/number/size, direct
download needs no peers). **(b) Verify the source against the canonical track list before filing** —
archive.org has live bootlegs, MIDI versions and "Apple Music preview" videos under the album name;
the item's `creator`, `date` and ordered track titles are the check. **(c) Truncation hides**: the
Squarespace CDN resets HTTP/2 streams mid-file and `curl -o` leaves a short MP3 that ffmpeg happily
retags (211 KB "Bad Attraction", 340 KB "Dirtbag"), and archive.org connections reset under parallel
load — compare every file's duration/byte size against the source listing and resume (`Range`) until
it matches. When MusicBrainz is busy, `beet import -A -q` imports the verified tags as-is; the
engine's `music-scan` (every :20/:50, heavy-job gated) registers the files in ≤30 minutes.

## An album that already exists never picks up a folder cover

2026-12-04, owner: *"You fetched the albums I requested correctly, but didn't fetch album cover art."*
The albums were filed and registered, but `artworkPath` was null and stayed null: `MusicScanner` writes
artwork **only when it creates the album** (`createAlbum({ artworkPath: findFolderArtwork(...) })`), so
placing `cover.jpg` into an already-registered album folder is a no-op for the next scan. The API has a
deliberate second road — `/api/music/albums/:id/artwork` falls back to **embedded artwork extracted from
the album's first track** — and that is the durable operator path for existing albums: embed the cover as
ID3 APIC in every track (ffmpeg `-map 0:a -map 1:v -c copy -id3v2_version 3`), keep the tags/duration
intact, and the first request writes `/config/cache/music-artwork/album-<id>.jpg`. Two sourcing rules from
the same run: iTunes' search can return only the artist's hits (the Metallica era albums were reachable
via `lookup?id=<artistId>&entity=album`, not via the album search), and MusicBrainz/Cover Art Archive fills
the gaps — but **look at the images** before filing (search results include tribute/karaoke art).

## YouTube retention now has two rules: watched+7d, and viewed podcasts leave daily

Owner request 2026-12-05: *"remove all viewed youtube podcasts daily. Continue to remove all youtube
videos older than one week."* The daily 05:45 `youtube-retention` job keeps the watched-at+7d rule for
every subscription, and **also** treats a viewed episode from a podcast-shaped source
(`options.podcast === true` or `keepLatest >= 1`, via `isPodcastSource`) as eligible immediately — a
podcast is consumed once, so it should not wait a week (or sit in the keep-newest-N window) after being
watched. Files still leave through the quarantine engine (recoverable); the hourly keep-newest-N pass is
unchanged. The wiring lives in `runRetention` (subscription options → podcast id set →
`planYoutubeRetention`), and `YoutubeAutomation.retention.test.ts` pins the three-way rule: viewed
podcast leaves, viewed plain subscription stays until 7 days, unwatched podcast stays.

## Telemetry and diagnostics must not share a report budget

The TV client's `ErrorReporter` capped *every* report at 60 per app process. The playback screen emits a
`smoke` frame probe every 30 s, so half an hour of viewing spent the whole budget and every real failure
afterwards was dropped silently — on 2026-12-06 the log stops at exactly 60 records (59 smoke + 1 http) at
12:46 while the owner kept watching until 22:04, and the triage loop honestly reported "no new client
errors" the whole time. A monitoring channel whose *diagnostics* can exhaust the *failure* budget goes
blind exactly when the system is busiest. Separate budgets per severity class (now 480 smoke / 60 failures
per session), and sanity-check silence: if playback activity exists in `PlaybackProgress` or the engine
logged an active playback session but the client log has no smoke records, treat it as a telemetry defect
before treating it as a quiet day.

## Retention must implement the owner's rule, not a proxy for it

The owner asked (2026-12-05) to "remove all youtube videos older than one week", and the 2026-12-08 report was blunt: 400+ videos older than seven days were still on disk. The implementation had substituted a proxy — *watched* + watchedAt+7d — so unwatched and imported videos were immortal, and the nightly receipts honestly reported `candidates: 0` while the disk filled. A retention rule is only correct if it can delete the thing the owner named: here, a video's **publish age**. Missing metadata must not make a row immortal either — the owner's directive is to treat a missing `Published at` as past the cutoff. Measure the outcome on the real surface (files on disk) before believing the receipt.

## A fixed download timeout plus deleted partials plus a week-long retry ladder parks long media forever

Long RCP podcast episodes never arrived although short subscription videos downloaded fine: yt-dlp was given a flat 600 s timeout, the failure path deleted `.part` files, and the retry ladder walked 30 min → 6 h → 24 h → **7 days**, so every attempt restarted from zero and the row was then unavailable for days. Rules that made this recoverable: pass `--continue`, keep partials when the failure is *our* timeout (skip cleanup only in that case), classify timeouts and network errors as transient (retry in ~30 min regardless of attempt count), cap the genuine-failure ladder at 24 h, and store a message that names the cause instead of the bare command line. Progress you cannot see (a `.part` size) is the only honest measure of whether a retry is advancing.

## A 43-second "event-loop stall" was the laptop suspending, not the engine

The 2026-12-13 07:58:23 line `[event-loop] stalled 43087 ms (job 'subtitle-sync')` looked like the worst
engine stall of the week and triggered a hunt through sidecar discovery (8,428 synchronous `existsSync`
stats measured at 93–137 ms — three orders of magnitude too small) and the sync ledger (1.3 MB, three
saves per cycle). The kernel log settled it: at 07:57:40 `systemd-resolved` reset its DNS lists, at
07:58:23 `OOM killer disabled` / `ACPI: PM: Saving platform NVS memory` / `usb … reset high-speed USB
device` — the host **suspended for 43 s** and the monitor's clock gap was the sleep, not JavaScript. The
same gap explains the node-cron "missed execution at 07:58". Rule: before treating a huge stall as an
engine defect, check `journalctl -k` around the gap for suspend/resume, and attribute cron misses in the
same window to it.

Also from that triage: running `npx vitest` + `tsc` on the engine host while the owner is watching costs
real playback time (2 s stalls, a 5 s `POST /api/playback/session` client timeout at 14:33). Run heavy
suites when `GET /api/playback/session` reports `playing:false`, or accept the client will log timeouts
that are not product defects.

## Home has no Material Scaffold, so a SnackBar will assert there

The TV reported severity `uncaught` for a 5 s Dio connection timeout that escaped
`_HomeScreenState._openSeriesById` (`home_screen.dart:449`) — the Home "Next up" tap awaited
`getSeriesById` with no error handling, and `_openContinueWatchingDetail`/`_openLibraryItem` had the
same gap. The fix is a `try/catch` that returns and lets the next tap retry. The first version tried
to show a SnackBar; the red-first widget test failed not on the timeout but on
`ScaffoldMessenger.showSnackBar was called, but there are currently no descendant Scaffolds` —
`HomeScreen` builds on `NetflixScaffold`, a focus wrapper, not a Material `Scaffold`. Check which
scaffold a screen actually uses before choosing a message surface; an unhandled timeout is a P1
regardless of whether anything is shown. Shipped as APK 1.4.8 / 166 and verified installed.
