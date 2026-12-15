# Wave Player Full Rewrite Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rewrite Wave Player from scratch with layered architecture and tests, at full feature/UI parity with v9/v10, shipped as v10.0.0+10 via GitHub Release.

**Architecture:** Flutter app split into models, services (API, search, favorites), a pure queue-logic unit, an audio handler wrapping just_audio/audio_service, and UI widgets. Existing v9/v10 code in this repo is the authoritative reference for API schemas and behavior; it is replaced file by file, not copied wholesale.

**Tech Stack:** Flutter/Dart, just_audio, audio_service, webview_flutter, shared_preferences, http. GitHub Actions: Java 17, Gradle 9.3.1, AGP 9.1.1, Kotlin 2.2.20.

**Spec:** docs/superpowers/specs/2026-12-15-wave-player-rewrite-design.md

## Global Constraints

- Package id `com.muptimus.waveplayer`, minSdk 26, arm64-v8a only.
- Version 10.0.0+10.
- Favorites compatibility: shared_preferences key `favorites`, JSON list of raw song maps.
- Search timeout 30s with error state; searching from Favorites switches to Tracks.
- Previous song stops immediately on skip; stale resolutions cancelled; pause during loading preserved.
- Samsung Music UI per reference screenshot; pure black AMOLED; smooth animations; no repeating row entrance animation.
- CI runs `flutter analyze` and `flutter test` before building the APK.
- Delivery: GitHub Release with direct APK download link.

## Review Focus

- Search response in object form (`music_list`/`results`/`data`) vs array form — parser must handle both (Task 2 test).
- Favorites JSON from v9 must load unchanged in v10 (Task 3 test).
- Skip during stream resolution must not play the skipped song or lose pause intent (Task 4 tests on generation logic).
- Empty favorites / empty search results show empty states, not crashes (Task 6 widget check).
- Turnstile token never arrives: verify sheet shows, 30s timeout frees the spinner (Task 5).

---

### Task 1: Project skeleton and theme

**Files:**
- Modify: `pubspec.yaml` (version 10.0.0+10)
- Create: `lib/ui/theme.dart`
- Modify: `.github/workflows/build.yml` (analyze + test steps before build)

**Interfaces:**
- Produces: color constants `kAccent`, `kBlue`, `kTeal`, `kSheet`, `kMuted` used by all UI tasks.

- [ ] Step 1: Bump version, extract theme constants from current main.dart values.
- [ ] Step 2: Add `flutter analyze` and `flutter test` steps to CI before build.
- [ ] Step 3: Commit.

### Task 2: Song model, API, search parsing (TDD)

**Files:**
- Create: `lib/models/song.dart`, `lib/services/api.dart`
- Test: `test/song_model_test.dart`, `test/search_parse_test.dart`

**Interfaces:**
- Produces: `Song.fromJson(Map)`, `Song.toJson()`, `Song.key`;
  `Api.fetchSongs() -> Future<List<Song>>`;
  `Api.resolveStream(Song, {required bool Function() isCancelled}) -> Future<String>`;
  `parseSearchResponse(String body) -> List<Song>` handling array and object forms.

- [ ] Step 1: Write failing tests: model round-trip preserves raw fields; parser handles array, `music_list`, `results`, `data`, and garbage input returns empty.
- [ ] Step 2: Implement model + API using schemas from spec builder-check answers.
- [ ] Step 3: Tests pass in CI. Commit.

### Task 3: Favorites store (TDD)

**Files:**
- Create: `lib/services/favorites_store.dart`
- Test: `test/favorites_store_test.dart`

**Interfaces:**
- Produces: `FavoritesStore.load() -> Future<List<Song>>`, `save(List<Song>)`, toggle helper; same key/format as v9.

- [ ] Step 1: Failing test: v9-format JSON loads; toggle add/remove round-trips.
- [ ] Step 2: Implement. Tests pass. Commit.

### Task 4: Queue logic + audio handler (TDD)

**Files:**
- Create: `lib/player/queue_logic.dart`, `lib/player/wave_audio_handler.dart`
- Test: `test/queue_logic_test.dart`

**Interfaces:**
- Produces: pure functions for next/previous index (wrap), shuffle pick (different index), end-of-track decision by repeat mode;
  `WaveAudioHandler` with `playQueue`, `playAt`, `toggle`, `step`, `shuffle`, `repeatMode`, `loading`, `lastError`, `tick` notifier, generation cancellation, immediate stop on skip, pause-during-loading preserved, notification metadata.

- [ ] Step 1: Failing tests for wrap, shuffle-different, repeat-one/all/off end behavior, manual next overrides repeat-one.
- [ ] Step 2: Implement queue logic, then handler on just_audio/audio_service.
- [ ] Step 3: Tests pass. Commit.

### Task 5: Search service (hidden WebView Turnstile)

**Files:**
- Create: `lib/services/search_service.dart`

**Interfaces:**
- Produces: widget + controller exposing `search(String query)` with callbacks for results / needs-verification / error; 30s timeout; token polling while verify sheet visible; reset after each search.

- [ ] Step 1: Implement using the exact JS flow from v9/v10 (token via `turnstile.getResponse()`, fetch in page context, JS channel messages).
- [ ] Step 2: Commit.

### Task 6: UI — home, rows, mini player, now playing

**Files:**
- Create: `lib/ui/home_page.dart`, `lib/ui/song_row.dart`, `lib/ui/mini_player.dart`, `lib/ui/now_playing_page.dart`, `lib/ui/artwork.dart`
- Modify: `lib/main.dart` (entry only: AudioService init + MaterialApp)

**Interfaces:**
- Consumes: Tasks 2–5 interfaces exactly as named there.
- Produces: Samsung Music UI per spec: header, animated tabs, rounded sheet, status row with circular shuffle/play, rows with divider/overflow/blue current, full-width teal pill mini player, slide-up now playing with hero artwork, all gestures from spec.

- [ ] Step 1: Implement widgets; delete old single-file UI from main.dart.
- [ ] Step 2: `flutter analyze` clean in CI. Commit.

### Task 7: Review, build, release

**Files:**
- Modify: `README.md` (architecture + release note)

- [ ] Step 1: Whole-diff code review; fix findings.
- [ ] Step 2: Push; CI analyze + test + build green.
- [ ] Step 3: Create GitHub Release v10.0, upload APK, send user the direct download link with honest device-test request (search, notification, skip, UI vs screenshot).
