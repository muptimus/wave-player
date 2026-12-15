import 'package:flutter_test/flutter_test.dart';
import 'package:wave_player/models/song.dart';

void main() {
  group('Song.fromJson', () {
    test('reads title, artist, album and thumbnail', () {
      final song = Song.fromJson(<String, dynamic>{
        'title': 'Midnight City',
        'artist': 'M83',
        'album': "Hurry Up, We're Dreaming",
        'thumbnail': 'https://example.com/cover.jpg',
      });

      expect(song.title, 'Midnight City');
      expect(song.artist, 'M83');
      expect(song.album, "Hurry Up, We're Dreaming");
      expect(song.thumbnail, 'https://example.com/cover.jpg');
    });

    test('defaults missing fields like the v10 reference', () {
      final song = Song.fromJson(<String, dynamic>{});

      expect(song.title, 'Unknown');
      expect(song.artist, 'Unknown');
      expect(song.album, '');
      expect(song.thumbnail, '');
    });

    test('defaults null fields like the v10 reference', () {
      final song = Song.fromJson(<String, dynamic>{
        'title': null,
        'artist': null,
        'album': null,
        'thumbnail': null,
      });

      expect(song.title, 'Unknown');
      expect(song.artist, 'Unknown');
      expect(song.album, '');
      expect(song.thumbnail, '');
    });

    test('stringifies non-string field values', () {
      final song = Song.fromJson(<String, dynamic>{
        'title': 42,
        'artist': true,
      });

      expect(song.title, '42');
      expect(song.artist, 'true');
    });
  });

  group('Song.key', () {
    test('is title and artist joined by a pipe', () {
      final song = Song.fromJson(<String, dynamic>{
        'title': 'Midnight City',
        'artist': 'M83',
      });

      expect(song.key, 'Midnight City|M83');
    });
  });

  group('Song round-trip', () {
    test('toJson returns the raw map with every field preserved', () {
      final raw = <String, dynamic>{
        'title': 'Midnight City',
        'artist': 'M83',
        'album': "Hurry Up, We're Dreaming",
        'thumbnail': 'https://example.com/cover.jpg',
        'videoId': 'dX3k_QDnzHE',
        'song_hash': 'abc123hash',
        'exp': 1893456000,
      };

      final song = Song.fromJson(raw);

      expect(song.raw, same(raw));
      expect(song.toJson(), same(raw));
      expect(song.toJson()['videoId'], 'dX3k_QDnzHE');
      expect(song.toJson()['song_hash'], 'abc123hash');
      expect(song.toJson()['exp'], 1893456000);
    });

    test('fromJson(toJson()) keeps fields and raw values', () {
      final original = Song.fromJson(<String, dynamic>{
        'title': 'Midnight City',
        'artist': 'M83',
        'album': "Hurry Up, We're Dreaming",
        'thumbnail': 'https://example.com/cover.jpg',
        'videoId': 'dX3k_QDnzHE',
        'song_hash': 'abc123hash',
        'exp': '1893456000',
      });

      final restored = Song.fromJson(original.toJson());

      expect(restored.title, original.title);
      expect(restored.artist, original.artist);
      expect(restored.album, original.album);
      expect(restored.thumbnail, original.thumbnail);
      expect(restored.key, original.key);
      expect(restored.toJson(), original.toJson());
    });
  });
}
