# Wave Player — Full Rewrite Design

Date: 2026-12-15
Status: awaiting user approval

## Intent

Rewrite Wave Player from scratch with a clean, layered architecture using
the Superpowers workflow (design → plan → TDD → review), instead of the
previous cycle of building first and discovering defects one by one in
user testing. The user chose this approach explicitly over refactoring
the existing code or only shipping pending fixes.

## What the app is

An Android music player (arm64 APK, built by GitHub Actions, delivered
as a GitHub Release download link) that streams songs online from
1music.cc. Single user: the owner. UI language: Persian labels where
the current app has them; tab labels in English (Favorites / Tracks /
Playlists) to match the Samsung Music reference screenshot.

## Goals (feature parity with v9/v10, nothing dropped)

- Song list from `https://backend.1music.cc/` (30 songs, `music_list`).
- Real search of the whole site via `https://api.1music.cc/search`,
  which requires an invisible Cloudflare Turnstile token. A hidden
  WebView loads https://1music.cc/en, obtains the token in the
  background, and runs the search fetch in page context. If manual
  verification is needed, the WebView is shown and search completes
  automatically once a token appears. Search must time out after 30s
  with an error state instead of spinning forever. Searching from the
  Favorites tab switches to Tracks so results are visible.
- Stream resolution via POST `https://backend.1music.cc/preview/`
  with `request_format: "webm"`, then poll HEAD on the returned
  `download_url` until it is ready (CDN preparation delay).
- Background playback with media notification and lock-screen
  controls (just_audio + audio_service), artwork/title/artist in the
  notification.
- Queue behavior: tapping a song plays the visible list from that
  index; previous song stops immediately when skipping; stale stream
  resolutions for skipped songs are cancelled; pause during loading
  is preserved; shuffle; repeat off/all/one; auto-advance on track
  end; playback errors surface a message instead of silent pause.
- Favorites persisted locally (shared_preferences), heart toggle from
  row menu and now-playing screen.
- Samsung Music style UI, matching the reference screenshot:
  pure black background, "Wave Player" header with search and overflow
  icons, centered Favorites/Tracks/Playlists tabs with the selected
  tab enlarged, dark rounded-top sheet, sort/status row with circular
  shuffle and play buttons, song rows with rounded artwork, title,
  artist, divider and overflow menu, currently playing row in blue,
  full-width dark-teal pill mini player stuck to the bottom with
  circular artwork and prev/play/next/queue controls.
- Smooth animations: tab size animation, tab content fade/slide,
  mini player slide-up, now-playing slide-up page transition with
  hero artwork flight. No repeating row entrance animation on scroll.
- Gestures: mini player swipe up opens now playing, swipe left/right
  next/previous; now playing swipe down closes, swipe left/right
  next/previous, tap cover toggles play, double-tap cover sides seek
  ±10s.
- Pure black AMOLED theme.

## Non-goals

- No local-file playback, no accounts, no playlists beyond the
  Favorites-backed Playlists tab placeholder, no iOS build, no
  Play Store release. No new features beyond parity in this rewrite.

## Anti-goals (failure even if it technically works)

- Shipping a build whose search, notification, or skip behavior is
  broken and only discovered by the user.
- A single-file codebase again.
- Losing any v9/v10 behavior listed above.

## Constraints

- Flutter (Dart), Android only, arm64-v8a, minSdk 26.
- Build: GitHub Actions (Java 17 pinned, Gradle 9.3.1, AGP 9.1.1,
  Kotlin 2.2.20 — required by current Flutter stable), release APK
  signed with debug key as before, published as a GitHub Release;
  the user receives the GitHub download link.
- Same repository `muptimus/wave-player`, same package id
  `com.muptimus.waveplayer`, version bumped to 10.0.0+10 (the pending
  unbuilt v10 fixes are absorbed into this rewrite).
- The 1music.cc search token flow and preview flow are reverse
  engineered and may break if the site changes; error states must be
  honest and recoverable.

## Approaches considered

1. **Full rewrite, clean architecture (chosen by user).** Layered
   code, tests for queue/search logic, reviewed before delivery.
   Slowest, cleanest.
2. Refactor existing single-file code and add tests. Faster, less
   risk, but keeps accumulated structure.
3. Ship pending v10 fixes only. Fastest, no structural improvement.

## Architecture (builder's call, stated for approval)

```
lib/
  main.dart                 app entry, AudioService init
  models/song.dart          Song model + JSON
  services/api.dart         1music.cc list + stream resolution
  services/search_service.dart  hidden WebView Turnstile search
  services/favorites_store.dart persistence
  player/wave_audio_handler.dart  queue, shuffle/repeat, generation
                                  cancellation, notification state
  ui/home_page.dart         header, tabs, sheet, list
  ui/song_row.dart
  ui/mini_player.dart
  ui/now_playing_page.dart
  ui/theme.dart             colors/constants
test/
  queue_logic_test.dart     next/previous/shuffle/repeat/end behavior
  song_model_test.dart
  search_parse_test.dart    search response parsing (array/object forms)
```

Queue index logic is extracted into a pure, testable unit so skip,
shuffle, repeat and end-of-queue behavior are verified by tests
before any APK is built. CI runs `flutter test` before building.

## Verification before delivery

- `flutter analyze` clean, `flutter test` green in CI.
- Code review pass over the diff before release.
- Release APK published to GitHub Releases; user gets the direct
  download link and is asked to test search, notification, skip and
  UI against the screenshot.

## Left to the builder

Exact widget decomposition inside the files above, animation curves
and durations within the "smooth" requirement, and test case wording.

## Builder-check answers (2026-12-15)

- API schemas: the existing v9/v10 implementation in this repo is the
  authoritative source. Preview POST fields: title, album, artist,
  videoId, song_hash, exp, thumbnail, request_format="webm". Search:
  GET api.1music.cc/search?songs=<q>&token=<turnstile>. Song retains
  the full raw JSON map so stream resolution keeps every field.
- Favorites compatibility: required. Same shared_preferences key
  `favorites`, same JSON list of raw song maps. Installing v10 over
  v9 must keep favorites.
- Queue edge cases (builder's call, matching current behavior):
  Previous/Next wrap around; shuffle picks a random different index;
  manual Next overrides repeat-one; tapping the current song restarts
  it from the tapped list; queue is the visible list at tap time and
  does not change when tabs/search change afterwards.
- Verification: no physical device or emulator is available to the
  builder. Unit tests + analyze + code review happen before release;
  search/notification/lock-screen acceptance is the user's device
  test after release, stated honestly in the delivery message.
- Playlists tab: shows favorites count and a "play favorites" action;
  empty state message when there are none.
- Sort/status row: shows the status text (song count / search state);
  shuffle button toggles shuffle mode; play button plays the visible
  list from the first item. No functional sorting.
- Samsung reference: the screenshot the user sent on 2026-12-15
  (workspace/user/files/3266_0_ruc7.jpg in the assistant workspace);
  match layout, colors and proportions as closely as Flutter allows;
  Persian labels as in v9, tab labels in English, LTR layout like the
  screenshot.
- API failure recovery: list fetch and stream resolution show an
  error message with manual retry (refresh / tap again); no automatic
  retry loops beyond the CDN readiness polling already specified.
- Notification permission: requested by the system flow of
  audio_service on first playback; if denied, playback continues
  without visible notification. Playback continues when the task is
  swiped away while playing (foreground service).
