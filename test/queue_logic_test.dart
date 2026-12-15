import 'package:flutter_test/flutter_test.dart';
import 'package:wave_player/player/queue_logic.dart';

void main() {
  group('nextIndex', () {
    test('advances to the next track', () {
      expect(nextIndex(current: 0, length: 3, dir: 1), 1);
      expect(nextIndex(current: 1, length: 3, dir: 1), 2);
    });

    test('wraps from the last track back to the first', () {
      expect(nextIndex(current: 2, length: 3, dir: 1), 0);
    });

    test('goes to the previous track', () {
      expect(nextIndex(current: 2, length: 3, dir: -1), 1);
      expect(nextIndex(current: 1, length: 3, dir: -1), 0);
    });

    test('wraps from the first track back to the last', () {
      expect(nextIndex(current: 0, length: 3, dir: -1), 2);
    });

    test('starts at the first track when nothing is playing yet', () {
      expect(nextIndex(current: -1, length: 3, dir: 1), 0);
      expect(nextIndex(current: -1, length: 3, dir: -1), 0);
    });

    test('stays on the only track of a single-item queue', () {
      expect(nextIndex(current: 0, length: 1, dir: 1), 0);
      expect(nextIndex(current: 0, length: 1, dir: -1), 0);
    });
  });

  group('shuffleIndex', () {
    test('returns the random pick when it differs from current', () {
      expect(
        shuffleIndex(current: 0, length: 5, random: (max) => 3),
        3,
      );
      expect(
        shuffleIndex(current: 4, length: 5, random: (max) => 0),
        0,
      );
    });

    test('moves one past the pick when it lands on the current track', () {
      expect(
        shuffleIndex(current: 2, length: 5, random: (max) => 2),
        3,
      );
    });

    test('wraps past the end when the current track is last', () {
      expect(
        shuffleIndex(current: 4, length: 5, random: (max) => 4),
        0,
      );
    });

    test('never returns the current index for any random outcome', () {
      for (var current = 0; current < 4; current++) {
        for (var pick = 0; pick < 4; pick++) {
          final result = shuffleIndex(
            current: current,
            length: 4,
            random: (max) => pick,
          );
          expect(result, isNot(current));
          expect(result, inInclusiveRange(0, 3));
        }
      }
    });

    test('passes the queue length as the random bound', () {
      int? seenMax;
      shuffleIndex(
        current: 0,
        length: 7,
        random: (max) {
          seenMax = max;
          return 1;
        },
      );
      expect(seenMax, 7);
    });

    test('returns the only track of a single-item queue', () {
      expect(
        shuffleIndex(current: 0, length: 1, random: (max) => 0),
        0,
      );
    });
  });

  group('endAction', () {
    test('repeat-one replays the current track', () {
      expect(
        endAction(repeatMode: 2, current: 0, length: 3, shuffle: false),
        EndAction.replay,
      );
      expect(
        endAction(repeatMode: 2, current: 2, length: 3, shuffle: false),
        EndAction.replay,
      );
      expect(
        endAction(repeatMode: 2, current: 2, length: 3, shuffle: true),
        EndAction.replay,
      );
    });

    test('repeat-all advances, including past the last track', () {
      expect(
        endAction(repeatMode: 1, current: 0, length: 3, shuffle: false),
        EndAction.advance,
      );
      expect(
        endAction(repeatMode: 1, current: 2, length: 3, shuffle: false),
        EndAction.advance,
      );
    });

    test('repeat-off advances while tracks remain', () {
      expect(
        endAction(repeatMode: 0, current: 0, length: 3, shuffle: false),
        EndAction.advance,
      );
      expect(
        endAction(repeatMode: 0, current: 1, length: 3, shuffle: false),
        EndAction.advance,
      );
    });

    test('repeat-off stops after the last track', () {
      expect(
        endAction(repeatMode: 0, current: 2, length: 3, shuffle: false),
        EndAction.stop,
      );
      expect(
        endAction(repeatMode: 0, current: 0, length: 1, shuffle: false),
        EndAction.stop,
      );
    });

    test('repeat-off keeps advancing on the last track when shuffling', () {
      expect(
        endAction(repeatMode: 0, current: 2, length: 3, shuffle: true),
        EndAction.advance,
      );
    });
  });

  group('manual step vs repeat-one', () {
    // The handler's step() (manual next/previous) never consults
    // repeatMode: pressing next under repeat-one still moves to the
    // next track. Only the automatic end-of-track decision replays.
    // That independence is pinned here: endAction says replay while
    // nextIndex — the function step() uses — still advances.
    test('manual next advances even though end-of-track would replay', () {
      expect(
        endAction(repeatMode: 2, current: 1, length: 3, shuffle: false),
        EndAction.replay,
      );
      expect(nextIndex(current: 1, length: 3, dir: 1), 2);
      expect(nextIndex(current: 1, length: 3, dir: -1), 0);
    });
  });
}
