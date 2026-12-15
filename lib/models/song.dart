/// A single track from the 1music.cc backend.
///
/// [raw] keeps the untouched JSON object the song came from: the preview
/// endpoint needs fields such as `videoId`, `song_hash` and `exp` that the
/// UI never displays, and favorites persist the raw map as-is.
class Song {
  const Song({
    required this.title,
    required this.artist,
    required this.album,
    required this.thumbnail,
    required this.raw,
  });

  final String title;
  final String artist;
  final String album;
  final String thumbnail;
  final Map<String, dynamic> raw;

  /// Stable identity used for favorites and the media item id.
  String get key => '$title|$artist';

  factory Song.fromJson(Map<String, dynamic> j) => Song(
        title: (j['title'] ?? 'Unknown').toString(),
        artist: (j['artist'] ?? 'Unknown').toString(),
        album: (j['album'] ?? '').toString(),
        thumbnail: (j['thumbnail'] ?? '').toString(),
        raw: j,
      );

  Map<String, dynamic> toJson() => raw;
}
