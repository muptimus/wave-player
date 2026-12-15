import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/song.dart';

/// Persists favorite songs in shared_preferences.
///
/// Storage format is unchanged from v9 so existing installs keep their
/// favorites: key `favorites`, value `jsonEncode` of the list of each
/// song's raw JSON map ([Song.toJson]).
class FavoritesStore {
  const FavoritesStore();

  static const String _key = 'favorites';

  /// Loads the stored favorites, defaulting to an empty list when nothing
  /// is stored or the stored value is unreadable.
  Future<List<Song>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return decode(prefs.getString(_key) ?? '[]');
  }

  /// Stores [favorites] in the v9 format, most recent first.
  Future<void> save(List<Song> favorites) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, encode(favorites));
  }

  /// Parses the v9 stored format. Garbage input (invalid JSON, a JSON
  /// value that is not a list) yields an empty list instead of throwing;
  /// non-object entries inside the list are skipped.
  static List<Song> decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return <Song>[];
    }
    if (decoded is! List) return <Song>[];
    return <Song>[
      for (final entry in decoded)
        if (entry is Map)
          Song.fromJson(Map<String, dynamic>.from(entry)),
    ];
  }

  /// Serializes [favorites] exactly as v9 did: a JSON list of raw maps.
  static String encode(List<Song> favorites) =>
      jsonEncode(favorites.map((s) => s.toJson()).toList());

  /// Returns a new list with [song] removed if a favorite with the same
  /// [Song.key] is present, otherwise with [song] prepended. The input
  /// list is not mutated.
  static List<Song> toggle(List<Song> favorites, Song song) {
    if (isFavorite(favorites, song)) {
      return favorites.where((s) => s.key != song.key).toList();
    }
    return <Song>[song, ...favorites];
  }

  /// Whether a favorite with the same [Song.key] as [song] is present.
  static bool isFavorite(List<Song> favorites, Song song) =>
      favorites.any((s) => s.key == song.key);
}
