# Wave Player

Online music player for 1music.cc, rewritten from scratch with Flutter (Dart).

- Song list and real search on 1music.cc (hidden WebView solves the site's invisible Turnstile)
- Background playback with media notification (just_audio + audio_service)
- Favorites, shuffle, repeat, queue
- Gestures: swipe down to close now playing, swipe left/right for next/previous, tap cover to play/pause, double-tap cover sides to seek ±10s
- Pure black AMOLED theme

APK (arm64) is built with GitHub Actions and published in Releases.

## Architecture

The app is split into layers under `lib/`:

- `models/` — plain data types. `song.dart`: the `Song` model (title,
  artist, album, thumbnail, page URL) shared by every layer.
- `services/` — talking to 1music.cc and local storage.
  `api.dart` fetches the song feed, parses search responses and resolves
  a song page to a playable stream URL; `search_service.dart` runs real
  site search through a hidden WebView that solves the invisible
  Turnstile (revealing itself only when verification is needed);
  `favorites_store.dart` persists favorites with shared_preferences.
- `player/` — playback. `wave_audio_handler.dart` is the audio_service
  handler (just_audio player, media notification, queue/shuffle/repeat
  state, a `tick` notifier the UI rebuilds on); `queue_logic.dart`
  holds the pure, unit-tested next/shuffle/end-of-track decisions.
- `ui/` — screens and widgets. `home_page.dart` (Samsung Music style
  home: Favorites/Tracks/Playlists tabs, search, status sheet),
  `now_playing_page.dart` (full-screen player with swipe/tap gestures),
  `mini_player.dart`, `song_row.dart`, `artwork.dart` (cover image with
  fallback) and `theme.dart` (pure black AMOLED palette).
- `main.dart` — entry point: initializes audio_service, then runs the
  app with the handler passed down to the home page.

## Release notes

### v10.0 (version 10.0.0+10, arm64)

Complete rewrite of Wave Player from the old single-file app into the
layered architecture above, keeping the same behavior: online song list
and real search on 1music.cc (hidden WebView solves the invisible
Turnstile), background playback with media notification, favorites,
shuffle/repeat/queue, now-playing gestures (swipe down to close, swipe
left/right for next/previous, tap cover to play/pause, double-tap cover
sides to seek ±10s) and the pure black AMOLED theme. The arm64 APK is
built with GitHub Actions and published on the repository's Releases
page.
