# TV Client UI Review — Improvements — Spec

Opened 2026-12-17 from the owner request *"Implement all changes"* after eight subagent
screen reviews (Home, Movies + detail, Series + detail, Music, YouTube, Adult, Search + Settings,
Playback HUD) over the 1.4.8/166 TV captures in `device-20261107/screenshots/`.
The owner's only interface is the TV client, so every change must be visible and D-pad usable
on the living-room screen.

## Problems (from the reviews)

1. **Clock badge** — the boxed top-right `HH:mm` plate overlaps the series-detail season chip
   (`S4 22/22`), reads like a focusable button, and competes with titles on every screen.
2. **Focus cues** — custom cards (YouTube, Adult) draw a purple (#A78BFA) ring close to the purple
   NEW badges/progress bars; shared poster grids already use a white ring — unify.
3. **Home** — "Continue Watching" is an orphaned heading at the bottom edge (cards below the fold);
   the hero meta contains an unlabelled `0`; titles truncate mid-name; watched counts are dim.
4. **Series detail** — `22 of 333 watched` + its bar sit at the clipped bottom edge; the clock
   covers the S4 chip; 17 season chips occupy three rows.
5. **Movie detail** — Play/Manage sit at the clipped bottom edge below "More like this"; no Back
   affordance; missing recommendations are not actionable from the row; grid titles mix 1-line
   ellipsis and 2-line wrap; the grid shows letter placeholder tiles while posters load.
6. **Music** — the default-focused CTA claims `Continue listening … at 0:00`; artist tiles are empty
   text rectangles with truncation; header/banner/tabs consume ~330 px.
7. **YouTube** — header exposes operator telemetry (`704 quarantined · downloads run every 20
   minutes`); the Latest row has no row actions while others do; `Resume · 14:06` is ambiguous;
   the 4th card clips mid-title with no scroll cue.
8. **Adult** — `1 need review` is low-contrast/ungrammatical/unfilterable; 9 chips mix
   type/state/quality/action; Search sits in the chip row; only 2 rows visible.
9. **Search** — typing costs 15–40 D-pad presses (no recents/suggestions); `All · 0 / Movies · 0 …`
   chips show meaningless zeros; the query field has no focus ring; Clear sits next to Backspace;
   keyboard rows are centre-ragged.
10. **Settings** — 3 controls in ~85 % blank; two competing `autofocus: true`; "Android home app"
    label ambiguous; no server reachability/status.
11. **Playback HUD** — time labels contradict (`42:26` vs `00:00 --42:26` while duration is 0);
    buffering still shows a Play triangle; the deliberate exit is an unlabelled square while Back
    only toggles the HUD; CC has no on/off visual state.

## Requirements

- Every change is in the Flutter TV client (`clients/mediarr-client/`), testable with
  `flutter test --no-pub` and `flutter analyze --no-pub`, and shipped as an APK installed on the TV.
- Keep owner-requested behaviours: the clock is still shown when not playing (top-right, dimmer and
  borderless); Back in playback keeps toggling the HUD and Stop remains the deliberate exit (now
  labelled); no new rail entry or screen unless required.
- Prefer a shared fix where screens share the widget (clock badge, focus ring, poster fallback).
- No content/behaviour change on the Adult screen beyond layout/chips.
- Do not regress the 1.4.8 navigation guards, playback progress reporting, or launcher recovery.

## Acceptance

- `flutter analyze --no-pub` clean; full `flutter test --no-pub` green; targeted widget tests added
  for the behavioural changes (playback time/buffering/Stop label, series watched progress, search
  chips/recents/clear, music banner threshold, YouTube header, settings autofocus).
- APK 1.4.9 / 167 built, published, installed on the TV, HOME re-asserted; screenshots re-captured
  to confirm the top findings are gone.
