/// Pure queue-navigation logic, extracted from the v10 audio handler so
/// it can be unit-tested without Flutter or a real player.
///
/// Repeat modes follow the v10 convention: 0 = off, 1 = repeat all,
/// 2 = repeat one.
///
/// A manual step (the user pressing next/previous, handled by
/// `WaveAudioHandler.step`) always advances, whatever the repeat mode:
/// [nextIndex] and [shuffleIndex] deliberately take no repeat-mode
/// parameter, and only the automatic end-of-track decision
/// ([endAction]) consults it. Pressing next under repeat-one therefore
/// still moves to the next track instead of replaying the current one.
library;

/// The index [dir] steps away from [current] in a queue of [length]
/// tracks, wrapping around both ends ([dir] is 1 for next, -1 for
/// previous). When nothing is playing yet ([current] < 0) playback
/// starts at the first track, whichever direction was pressed.
int nextIndex({required int current, required int length, required int dir}) {
  if (length <= 1 || current < 0) return 0;
  return (current + dir + length) % length;
}

/// A random index in a queue of [length] tracks, guaranteed different
/// from [current] when the queue holds more than one track: if the
/// random pick lands on [current], the next track (wrapping) is used
/// instead, exactly as the v10 handler did.
///
/// [random] is called with [length] as its bound and must return a
/// value in `[0, length)`, like `Random.nextInt`.
int shuffleIndex({
  required int current,
  required int length,
  required int Function(int max) random,
}) {
  if (length <= 1) return 0;
  var next = random(length);
  if (next == current) next = (next + 1) % length;
  return next;
}

/// What to do when the current track finishes playing on its own.
enum EndAction {
  /// Play the current track again from the start (repeat-one).
  replay,

  /// Move on to another track (wrapping or shuffling as configured).
  advance,

  /// Stop at the end of the queue (repeat off, last track).
  stop,
}

/// The end-of-track decision for [repeatMode] (0 off, 1 all, 2 one)
/// when track [current] of [length] finishes.
///
/// Repeat-one always replays and repeat-all always advances.
/// Repeat-off advances while tracks remain, and also on the last
/// track when [shuffle] is on (there is always another random pick);
/// otherwise it stops.
EndAction endAction({
  required int repeatMode,
  required int current,
  required int length,
  required bool shuffle,
}) {
  switch (repeatMode) {
    case 2:
      return EndAction.replay;
    case 1:
      return EndAction.advance;
    default:
      if (current < length - 1 || shuffle) return EndAction.advance;
      return EndAction.stop;
  }
}
