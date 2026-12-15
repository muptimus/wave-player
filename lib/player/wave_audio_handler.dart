import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../models/song.dart';
import '../services/api.dart';
import 'queue_logic.dart';

/// Background playback + media notification, ported from the v10
/// handler with identical behavior; queue decisions delegate to the
/// pure functions in `queue_logic.dart`.
///
/// UI listens to [tick]: every state change worth repainting for
/// (new track, loading, error, play/pause, shuffle/repeat flips)
/// increments it.
class WaveAudioHandler extends BaseAudioHandler {
  WaveAudioHandler() {
    _player.playbackEventStream.listen((_) {
      playbackState.add(
        playbackState.value.copyWith(
          controls: [
            MediaControl.skipToPrevious,
            if (_player.playing) MediaControl.pause else MediaControl.play,
            MediaControl.skipToNext,
          ],
          systemActions: const {
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
          },
          androidCompactActionIndices: const [0, 1, 2],
          processingState: const {
            ProcessingState.idle: AudioProcessingState.idle,
            ProcessingState.loading: AudioProcessingState.loading,
            ProcessingState.buffering: AudioProcessingState.buffering,
            ProcessingState.ready: AudioProcessingState.ready,
            ProcessingState.completed: AudioProcessingState.completed,
          }[_player.processingState]!,
          playing: _player.playing,
          updatePosition: _player.position,
          bufferedPosition: _player.bufferedPosition,
          speed: _player.speed,
        ),
      );
    });
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) _onEnded();
    });
  }

  final _player = AudioPlayer();
  final _random = Random();
  final tick = ValueNotifier<int>(0);

  List<Song> queueSongs = [];
  int currentIndex = -1;
  bool shuffle = false;
  int repeatMode = 0; // 0 off, 1 all, 2 one
  bool loading = false;
  String? lastError;
  bool _wantPlay = true;
  int _generation = 0;

  Song? get currentSong =>
      (currentIndex >= 0 && currentIndex < queueSongs.length)
          ? queueSongs[currentIndex]
          : null;
  bool get isPlaying => _player.playing;
  Stream<Duration> get positionStream => _player.positionStream;
  Duration get position => _player.position;
  Duration? get duration => _player.duration;

  void _notify() => tick.value++;

  /// Flips [shuffle] and notifies listeners via [tick].
  void toggleShuffle() {
    shuffle = !shuffle;
    _notify();
  }

  /// Cycles [repeatMode] off -> all -> one -> off and notifies
  /// listeners via [tick].
  void cycleRepeat() {
    repeatMode = (repeatMode + 1) % 3;
    _notify();
  }

  Future<void> playQueue(List<Song> songs, int index) async {
    queueSongs = songs;
    await playAt(index);
  }

  Future<void> playAt(int index) async {
    if (index < 0 || index >= queueSongs.length) return;
    final song = queueSongs[index];
    currentIndex = index;
    final generation = ++_generation;
    _wantPlay = true;
    loading = true;
    lastError = null;
    _notify();
    try {
      // Cut the previous song immediately.
      await _player.stop();
      if (generation != _generation) return;
      mediaItem.add(
        MediaItem(
          id: song.key,
          title: song.title,
          artist: song.artist,
          album: song.album,
          artUri: song.thumbnail.isNotEmpty ? Uri.parse(song.thumbnail) : null,
        ),
      );
      _notify();
      final url = await Api.resolveStream(
        song,
        isCancelled: () => generation != _generation,
      );
      if (generation != _generation) return;
      await _player.setUrl(url);
      if (generation != _generation) return;
      loading = false;
      _notify();
      // A pause pressed while loading is preserved: only start
      // playing if the user still wants playback. just_audio's play()
      // future completes on pause/stop/complete, not on start, so it
      // must not be awaited before notifying the UI.
      if (_wantPlay) {
        unawaited(
          _player.play().catchError((Object _) {
            if (generation != _generation) return;
            lastError = 'پخش این آهنگ ممکن نشد';
            _notify();
          }),
        );
        _notify();
      }
    } on Object {
      if (generation != _generation) return;
      loading = false;
      lastError = 'پخش این آهنگ ممکن نشد';
      _notify();
    }
  }

  @override
  Future<void> play() async {
    _wantPlay = true;
    // Do not await: just_audio's play() future completes when playback
    // pauses/stops/completes, so awaiting it would leave the UI icon
    // stuck on "play" for the whole song.
    unawaited(
      _player.play().catchError((Object _) {
        lastError = 'پخش این آهنگ ممکن نشد';
        _notify();
      }),
    );
    _notify();
  }

  @override
  Future<void> pause() async {
    _wantPlay = false;
    await _player.pause();
    _notify();
  }

  Future<void> toggle() async {
    if (currentSong == null) return;
    if (_player.playing || (loading && _wantPlay)) {
      await pause();
    } else if (lastError != null ||
        _player.processingState == ProcessingState.completed) {
      // Nothing playable is loaded (failed or finished): resolve the
      // stream again instead of calling play() on a dead player.
      await playAt(currentIndex);
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => step(1);

  @override
  Future<void> skipToPrevious() => step(-1);

  /// Manual next/previous. Always advances, whatever [repeatMode]
  /// says — repeat-one only affects the automatic end-of-track
  /// decision in [_onEnded].
  Future<void> step(int dir) async {
    if (queueSongs.isEmpty) return;
    final next = (shuffle && queueSongs.length > 1)
        ? shuffleIndex(
            current: currentIndex,
            length: queueSongs.length,
            random: _random.nextInt,
          )
        : nextIndex(
            current: currentIndex,
            length: queueSongs.length,
            dir: dir,
          );
    await playAt(next);
  }

  void _onEnded() {
    switch (endAction(
      repeatMode: repeatMode,
      current: currentIndex,
      length: queueSongs.length,
      shuffle: shuffle,
    )) {
      case EndAction.replay:
        unawaited(_player.seek(Duration.zero));
        unawaited(_player.play());
      case EndAction.advance:
        unawaited(step(1));
      case EndAction.stop:
        // Rewind and pause so the play button can restart the queue
        // from the last track instead of sitting on a completed player.
        _wantPlay = false;
        unawaited(_player.pause());
        unawaited(_player.seek(Duration.zero));
        _notify();
    }
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }
}
