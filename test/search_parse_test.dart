import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:wave_player/services/api.dart';

Map<String, dynamic> songJson(String title, String artist) =>
    <String, dynamic>{
      'title': title,
      'artist': artist,
      'album': 'Some Album',
      'thumbnail': 'https://example.com/cover.jpg',
      'videoId': 'vid-$title',
      'song_hash': 'hash-$title',
      'exp': 1893456000,
    };

void main() {
  group('parseSearchResponse', () {
    test('parses a top-level JSON array', () {
      final body = jsonEncode(<Map<String, dynamic>>[
        songJson('One', 'Artist A'),
        songJson('Two', 'Artist B'),
      ]);

      final songs = parseSearchResponse(body);

      expect(songs, hasLength(2));
      expect(songs[0].title, 'One');
      expect(songs[0].artist, 'Artist A');
      expect(songs[1].key, 'Two|Artist B');
      expect(songs[0].raw['videoId'], 'vid-One');
      expect(songs[0].raw['song_hash'], 'hash-One');
      expect(songs[0].raw['exp'], 1893456000);
    });

    test('parses an object with a music_list', () {
      final body = jsonEncode(<String, dynamic>{
        'music_list': <Map<String, dynamic>>[songJson('One', 'Artist A')],
      });

      final songs = parseSearchResponse(body);

      expect(songs, hasLength(1));
      expect(songs.single.title, 'One');
    });

    test('parses an object with results', () {
      final body = jsonEncode(<String, dynamic>{
        'results': <Map<String, dynamic>>[songJson('Two', 'Artist B')],
      });

      final songs = parseSearchResponse(body);

      expect(songs, hasLength(1));
      expect(songs.single.title, 'Two');
    });

    test('parses an object with data', () {
      final body = jsonEncode(<String, dynamic>{
        'data': <Map<String, dynamic>>[songJson('Three', 'Artist C')],
      });

      final songs = parseSearchResponse(body);

      expect(songs, hasLength(1));
      expect(songs.single.title, 'Three');
    });

    test('prefers music_list over results and data', () {
      final body = jsonEncode(<String, dynamic>{
        'music_list': <Map<String, dynamic>>[songJson('One', 'Artist A')],
        'results': <Map<String, dynamic>>[songJson('Two', 'Artist B')],
        'data': <Map<String, dynamic>>[songJson('Three', 'Artist C')],
      });

      final songs = parseSearchResponse(body);

      expect(songs, hasLength(1));
      expect(songs.single.title, 'One');
    });

    test('returns empty for an empty array', () {
      expect(parseSearchResponse('[]'), isEmpty);
    });

    test('returns empty for empty object list forms', () {
      expect(parseSearchResponse('{"music_list": []}'), isEmpty);
      expect(parseSearchResponse('{"results": []}'), isEmpty);
      expect(parseSearchResponse('{"data": []}'), isEmpty);
    });

    test('returns empty for an object without a known list key', () {
      expect(parseSearchResponse('{"error": "nope"}'), isEmpty);
      expect(parseSearchResponse('{}'), isEmpty);
    });

    test('returns empty for garbage input instead of throwing', () {
      expect(parseSearchResponse('not json at all'), isEmpty);
      expect(parseSearchResponse('<html>403 Forbidden</html>'), isEmpty);
      expect(parseSearchResponse(''), isEmpty);
      expect(parseSearchResponse('   '), isEmpty);
      expect(parseSearchResponse('[{"title": "broken"'), isEmpty);
      expect(parseSearchResponse('{"music_list": [}'), isEmpty);
    });

    test('returns empty for JSON that is neither array nor object', () {
      expect(parseSearchResponse('42'), isEmpty);
      expect(parseSearchResponse('"just a string"'), isEmpty);
      expect(parseSearchResponse('null'), isEmpty);
      expect(parseSearchResponse('true'), isEmpty);
    });

    test('returns empty when the list key is not a list', () {
      expect(parseSearchResponse('{"music_list": "nope"}'), isEmpty);
      expect(parseSearchResponse('{"results": 42}'), isEmpty);
      expect(parseSearchResponse('{"data": null}'), isEmpty);
    });

    test('skips non-object entries inside the list', () {
      final body = jsonEncode(<dynamic>[
        songJson('One', 'Artist A'),
        'garbage',
        42,
        null,
        songJson('Two', 'Artist B'),
      ]);

      final songs = parseSearchResponse(body);

      expect(songs, hasLength(2));
      expect(songs[0].title, 'One');
      expect(songs[1].title, 'Two');
    });

    test('tolerates surrounding whitespace', () {
      final body = '  ${jsonEncode(<Map<String, dynamic>>[
            songJson('One', 'Artist A'),
          ])}  ';

      final songs = parseSearchResponse(body);

      expect(songs, hasLength(1));
      expect(songs.single.title, 'One');
    });
  });
}
