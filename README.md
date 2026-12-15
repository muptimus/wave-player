# Wave Player

Online music player for 1music.cc, rewritten from scratch with Flutter (Dart).

- Song list and real search on 1music.cc (hidden WebView solves the site's invisible Turnstile)
- Background playback with media notification (just_audio + audio_service)
- Favorites, shuffle, repeat, queue
- Gestures: swipe down to close now playing, swipe left/right for next/previous, tap cover to play/pause, double-tap cover sides to seek ±10s
- Pure black AMOLED theme

APK (arm64) is built with GitHub Actions and published in Releases.
