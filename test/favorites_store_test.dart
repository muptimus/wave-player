import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wave_player/models/song.dart';
import 'package:wave_player/services/favorites_store.dart';

Song makeSong(String title, String artist) => Song.fromJson(<String, dynamic>{
      'title': title,
      'artist': artist,
      'album': 'Album of $title',
      'thumbnail': 'https://example.com/$title.jpg',
      'videoId': 'vid-$title',
      'song_hash': 'hash-$title',
      'exp': 1893456000,
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FavoritesStore.decode', () {
    test('loads v9-format JSON with raw fields preserved', () {
      // Exactly what v9 wrote: jsonEncode of the list of raw song maps.
      const raw = '[{"title":"Midnight City","artist":"M83",'
          '"album":"Hurry Up, We\'re Dreaming",'
          '"thumbnail":"https://example.com/cover.jpg",'
          '"videoId":"dX3k_QDnzHE","song_hash":"abc123hash",'
          '"exp":1893456000},'
          '{"title":"Blinding Lights","artist":"The Weeknd",'
          '"album":"After Hours","thumbnail":"https://example.com/bl.jpg",'
          '"videoId":"4NRXx6U8ABQ","song_hash":"def456hash",'
          '"exp":"1893456000"}]';

      final favorites = FavoritesStore.decode(raw);

      expect(favorites, hasLength(2));
      expect(favorites[0].title, 'Midnight City');
      expect(favorites[0].artist, 'M83');
      expect(favorites[0].key, 'Midnight City|M83');
      expect(favorites[0].toJson()['videoId'], 'dX3k_QDnzHE');
      expect(favorites[0].toJson()['song_hash'], 'abc123hash');
      expect(favorites[0].toJson()['exp'], 1893456000);
      expect(favorites[1].title, 'Blinding Lights');
      expect(favorites[1].toJson()['videoId'], '4NRXx6U8ABQ');
      expect(favorites[1].toJson()['song_hash'], 'def456hash');
      expect(favorites[1].toJson()['exp'], '1893456000');
    });

    test('decodes the empty-list default to an empty list', () {
      expect(FavoritesStore.decode('[]'), isEmpty);
    });

    test('returns an empty list for garbage instead of throwing', () {
      expect(FavoritesStore.decode(''), isEmpty);
      expect(FavoritesStore.decode('not json'), isEmpty);
      expect(FavoritesStore.decode('{"title":"x"}'), isEmpty);
      expect(FavoritesStore.decode('42'), isEmpty);
      expect(FavoritesStore.decode('null'), isEmpty);
    });

    test('skips non-object entries but keeps valid songs', () {
      const raw = '[42,"junk",null,'
          '{"title":"Midnight City","artist":"M83"}]';

      final favorites = FavoritesStore.decode(raw);

      expect(favorites, hasLength(1));
      expect(favorites.single.key, 'Midnight City|M83');
    });
  });

  group('FavoritesStore encode/decode round-trip', () {
    test('encode writes the v9 format: JSON list of raw maps', () {
      final favorites = <Song>[
        makeSong('Midnight City', 'M83'),
        makeSong('Blinding Lights', 'The Weeknd'),
      ];

      final encoded = FavoritesStore.encode(favorites);

      expect(
        encoded,
        jsonEncode(favorites.map((s) => s.toJson()).toList()),
      );
    });

    test('decode(encode(favorites)) preserves order and raw fields', () {
      final favorites = <Song>[
        makeSong('Midnight City', 'M83'),
        makeSong('Blinding Lights', 'The Weeknd'),
      ];

      final restored = FavoritesStore.decode(FavoritesStore.encode(favorites));

      expect(
        restored.map((s) => s.key).toList(),
        <String>['Midnight City|M83', 'Blinding Lights|The Weeknd'],
      );
      expect(restored[0].toJson(), favorites[0].toJson());
      expect(restored[1].toJson(), favorites[1].toJson());
    });

    test('encoding an empty list gives the v9 default', () {
      expect(FavoritesStore.encode(<Song>[]), '[]');
    });
  });

  group('FavoritesStore.toggle', () {
    test('adding a new song prepends it', () {
      final existing = makeSong('Midnight City', 'M83');
      final added = makeSong('Blinding Lights', 'The Weeknd');

      final result = FavoritesStore.toggle(<Song>[existing], added);

      expect(
        result.map((s) => s.key).toList(),
        <String>['Blinding Lights|The Weeknd', 'Midnight City|M83'],
      );
    });

    test('adding to an empty list gives a single-item list', () {
      final song = makeSong('Midnight City', 'M83');

      final result = FavoritesStore.toggle(<Song>[], song);

      expect(result, hasLength(1));
      expect(result.single.key, song.key);
    });

    test('toggling an existing song removes it by key', () {
      final first = makeSong('Midnight City', 'M83');
      final second = makeSong('Blinding Lights', 'The Weeknd');
      // Same title|artist as `first`, different raw fields: still a match.
      final sameKey = Song.fromJson(<String, dynamic>{
        'title': 'Midnight City',
        'artist': 'M83',
        'videoId': 'something-else',
      });

      final result =
          FavoritesStore.toggle(<Song>[first, second], sameKey);

      expect(
        result.map((s) => s.key).toList(),
        <String>['Blinding Lights|The Weeknd'],
      );
    });

    test('does not mutate the input list', () {
      final existing = makeSong('Midnight City', 'M83');
      final added = makeSong('Blinding Lights', 'The Weeknd');
      final input = <Song>[existing];

      final addedResult = FavoritesStore.toggle(input, added);
      final removedResult = FavoritesStore.toggle(input, existing);

      expect(input, hasLength(1));
      expect(input.single.key, existing.key);
      expect(addedResult, isNot(same(input)));
      expect(removedResult, isNot(same(input)));
      expect(removedResult, isEmpty);
    });
  });

  group('FavoritesStore.isFavorite', () {
    test('is true only when a song with the same key is present', () {
      final song = makeSong('Midnight City', 'M83');
      final other = makeSong('Blinding Lights', 'The Weeknd');
      final sameKey = Song.fromJson(<String, dynamic>{
        'title': 'Midnight City',
        'artist': 'M83',
      });

      expect(FavoritesStore.isFavorite(<Song>[song, other], sameKey), isTrue);
      expect(FavoritesStore.isFavorite(<Song>[other], song), isFalse);
      expect(FavoritesStore.isFavorite(<Song>[], song), isFalse);
    });
  });

  group('FavoritesStore load/save', () {
    test('load defaults to empty when nothing is stored', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      expect(await const FavoritesStore().load(), isEmpty);
    });

    test('save then load round-trips through the favorites key', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      const store = FavoritesStore();
      final favorites = <Song>[
        makeSong('Midnight City', 'M83'),
        makeSong('Blinding Lights', 'The Weeknd'),
      ];

      await store.save(favorites);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('favorites'), FavoritesStore.encode(favorites));

      final loaded = await store.load();
      expect(
        loaded.map((s) => s.key).toList(),
        favorites.map((s) => s.key).toList(),
      );
      expect(loaded[0].toJson(), favorites[0].toJson());
    });

    test('load reads a v9-written value from the favorites key', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'favorites': '[{"title":"Midnight City","artist":"M83",'
            '"videoId":"dX3k_QDnzHE","song_hash":"abc123hash"}]',
      });

      final loaded = await const FavoritesStore().load();

      expect(loaded, hasLength(1));
      expect(loaded.single.key, 'Midnight City|M83');
      expect(loaded.single.toJson()['song_hash'], 'abc123hash');
    });
  });
}
