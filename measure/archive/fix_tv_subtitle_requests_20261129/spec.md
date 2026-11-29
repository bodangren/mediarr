# Spec — TV subtitle requests: durable queue + why existing sidecars didn't load

## Owner report (2026-11-29)

> *"I didn't ask you to get anything yet. I just asked you if you got the signal. That means the
> 'Request subtitles' button on the client is not working correctly."*
>
> *"You need to put requested subtitles in some kind of queue. Then if like in American Dad, Season 1,
> there are already chinese subtitles, you need to assume that they are broken, misaligned, or
> incorrectly assigned... For broken etc. subtitles, you should diagnose what is wrong and why they
> aren't loading etc."*

## Root causes found

1. **The button called dead automation.** The subtitle search endpoints ran `onEpisodeImported`/
   `onMovieImported` (provider automation). Provider APIs were removed by owner decision, so every
   press returned `200 {episodesSearched:0, subtitlesDownloaded:0}` — no queue, no signal, nothing for
   the operator to act on.
2. **American Dad S1 sidecars existed but never auto-loaded.** The seven `.zho.srt` files are valid
   bilingual SRTs (227–542 cues, monotonic, inside the video duration, Chinese line above English),
   registered as `VariantSubtitleTrack(source=EXTERNAL)` and present in the playback manifest. But
   they carry `languageCode: "zh"`; the TV player's Chinese auto-selection accepted only `zho`/`chi`/
   `zh-hans`, so the track was never selected and looked broken. The engine's own sidecar scanner
   maps `.zho` to `zho`; an older fetch path wrote the plain `zh`.

## Delivered

- **Durable request queue** `/config/subtitle-requests.jsonl`: every subtitle-search endpoint appends a
  PENDING line with the media target and variant ids (movie, episode, series, season, collection),
  dedupes repeats, and answers `requested`/`deduped`. Resolution is latest-line-per-id
  (`state: DONE|FAILED`), so the operator's SOP can close requests without rewriting history.
- **TV client**: parses `requested` and reports *"Requested N subtitle file(s) — the operator will
  fetch them"* instead of falsely saying "no subtitles found". APK **1.4.1 / 159**.
- **Player**: `isChineseSimplified` now accepts plain `zh` (the engine-registered code for `.zho.srt`
  sidecars), so existing Chinese tracks auto-select again.
- **Server repair**: the library scan reconciles an existing sidecar's language code from its filename
  (`.zho.srt` → `zho`) on the next registration pass, healing older rows.
- **SOP**: `zimuku-acquire` skill and its prompt now (a) read the client queue first, (b) diagnose an
  existing sidecar (registration → language code → SRT validity → alignment) before regenerating,
  (c) only rebuild when genuinely broken/misaligned/misassigned, keeping `.orig.bak`.

## Acceptance

- Route tests (queue per surface, dedupe, bad ids), sidecar reconcile test, player language test all
  green; server tsc and flutter analyze clean.
- Live: the American Dad S1 request is in the queue as PENDING (`SEASON`, seriesId 47); a repeat press
  answers `deduped: true`; APK 159 installed.
