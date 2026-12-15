import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/song.dart';

/// Parses the body returned by the 1music.cc search endpoint.
///
/// The endpoint has been seen answering with a bare JSON array as well as
/// with an object wrapping the list under `music_list`, `results` or `data`
/// (checked in that order, as in the v10 reference). Anything else —
/// invalid JSON, an HTML error page, an unexpected shape — yields an empty
/// list instead of throwing, so the caller can simply show "no results".
List<Song> parseSearchResponse(String body) {
  final Object? decoded;
  try {
    decoded = jsonDecode(body.trim());
  } on FormatException {
    return const <Song>[];
  }

  final List<dynamic> list;
  if (decoded is List<dynamic>) {
    list = decoded;
  } else if (decoded is Map<String, dynamic>) {
    list = _firstList(decoded);
  } else {
    return const <Song>[];
  }

  return list
      .whereType<Map<dynamic, dynamic>>()
      .map((e) => Song.fromJson(Map<String, dynamic>.from(e)))
      .toList();
}

/// The first of `music_list` / `results` / `data` that holds a list,
/// or an empty list when none of them does.
List<dynamic> _firstList(Map<String, dynamic> obj) {
  for (final key in const <String>['music_list', 'results', 'data']) {
    final value = obj[key];
    if (value is List<dynamic>) return value;
  }
  return const <dynamic>[];
}

/// Talks to the 1music.cc backend: the home feed and stream resolution.
// ignore: avoid_classes_with_only_static_members
class Api {
  static Future<List<Song>> fetchSongs() async {
    final res = await http
        .get(Uri.parse('https://backend.1music.cc/'))
        .timeout(const Duration(seconds: 20));
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final list = data['music_list'] as List<dynamic>? ?? <dynamic>[];
    return list
        .map((e) => Song.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// Resolves a playable stream URL. [isCancelled] lets a skipped song's
  /// background work bail out immediately.
  static Future<String> resolveStream(
    Song song, {
    required bool Function() isCancelled,
  }) async {
    final j = song.raw;
    final res = await http
        .post(
          Uri.parse('https://backend.1music.cc/preview/'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'title': j['title'],
            'album': j['album'],
            'artist': j['artist'],
            'videoId': j['videoId'],
            'song_hash': j['song_hash'],
            'exp': j['exp'],
            'thumbnail': j['thumbnail'],
            'request_format': 'webm',
          }),
        )
        .timeout(const Duration(seconds: 20));
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final url = data['download_url']?.toString();
    if (url == null || url.isEmpty) throw Exception('no download_url');
    // The file may need a few seconds to be prepared on the CDN.
    for (var i = 0; i < 40; i++) {
      if (isCancelled()) throw Exception('cancelled');
      var ready = false;
      try {
        final head = await http
            .head(Uri.parse(url))
            .timeout(const Duration(seconds: 10));
        ready = head.statusCode == 200;
      } on Object {
        // Not reachable yet; keep polling until the attempts run out.
        ready = false;
      }
      if (ready) return url;
      await Future<void>.delayed(const Duration(milliseconds: 800));
    }
    return url;
  }
}
