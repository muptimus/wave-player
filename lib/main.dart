import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

const kAccent = Color(0xFF8B3DFF);
const kGold = Color(0xFFFFD166);
const kCard = Color(0xFF0D0D12);
const kMuted = Color(0xFFA7A7C3);

// ---------------- Model & API ----------------

class Song {
  Song({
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

class Api {
  static Future<List<Song>> fetchSongs() async {
    final res = await http
        .get(Uri.parse('https://backend.1music.cc/'))
        .timeout(const Duration(seconds: 20));
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (data['music_list'] as List<dynamic>? ?? []);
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
      try {
        final head = await http
            .head(Uri.parse(url))
            .timeout(const Duration(seconds: 10));
        if (head.statusCode == 200) return url;
      } catch (_) {}
      await Future.delayed(const Duration(milliseconds: 800));
    }
    return url;
  }
}

// ---------------- Audio handler (background + notification) ----------------

class WaveAudioHandler extends BaseAudioHandler {
  WaveAudioHandler() {
    _player.playbackEventStream.listen((event) {
      playbackState.add(playbackState.value.copyWith(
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
      ));
    });
    _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) _onEnded();
    });
  }

  final _player = AudioPlayer();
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
    // Cut the previous song immediately.
    await _player.stop();
    mediaItem.add(MediaItem(
      id: song.key,
      title: song.title,
      artist: song.artist,
      album: song.album,
      artUri: song.thumbnail.isNotEmpty ? Uri.parse(song.thumbnail) : null,
    ));
    _notify();
    try {
      final url = await Api.resolveStream(
        song,
        isCancelled: () => generation != _generation,
      );
      if (generation != _generation) return;
      await _player.setUrl(url);
      if (generation != _generation) return;
      loading = false;
      _notify();
      if (_wantPlay) await _player.play();
    } catch (e) {
      if (generation != _generation) return;
      loading = false;
      lastError = 'پخش این آهنگ ممکن نشد';
      _notify();
    }
  }

  @override
  Future<void> play() async {
    _wantPlay = true;
    await _player.play();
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

  Future<void> step(int dir) async {
    if (queueSongs.isEmpty) return;
    int next;
    if (shuffle && queueSongs.length > 1) {
      next = Random().nextInt(queueSongs.length);
      if (next == currentIndex) next = (next + 1) % queueSongs.length;
    } else if (currentIndex < 0) {
      next = 0;
    } else {
      next = (currentIndex + dir + queueSongs.length) % queueSongs.length;
    }
    await playAt(next);
  }

  void _onEnded() {
    switch (repeatMode) {
      case 2:
        _player.seek(Duration.zero);
        _player.play();
        break;
      case 1:
        step(1);
        break;
      default:
        if (currentIndex < queueSongs.length - 1 || shuffle) {
          step(1);
        } else {
          _notify();
        }
    }
  }

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }
}

late WaveAudioHandler audioHandler;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  audioHandler = await AudioService.init(
    builder: () => WaveAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.muptimus.waveplayer.channel.audio',
      androidNotificationChannelName: 'Wave Player',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
    ),
  );
  runApp(const WaveApp());
}

// ---------------- UI ----------------

class WaveApp extends StatelessWidget {
  const WaveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Wave Player',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: kAccent,
          surface: kCard,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  List<Song> songs = [];
  List<Song> favorites = [];
  List<Song>? searchResults;
  int tab = 0;
  String status = 'در حال گرفتن آهنگ‌ها از 1music.cc…';
  bool searching = false;
  bool showVerify = false;
  String pendingQuery = '';
  Timer? searchTimeout;
  final searchController = TextEditingController();
  late final WebViewController webView;

  @override
  void initState() {
    super.initState();
    webView = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'WaveSearch',
        onMessageReceived: _onSearchMessage,
      )
      ..loadRequest(Uri.parse('https://1music.cc/en'));
    _loadFavorites();
    _load();
  }

  @override
  void dispose() {
    searchTimeout?.cancel();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('favorites') ?? '[]';
    final list = jsonDecode(raw) as List<dynamic>;
    setState(() {
      favorites = list
          .map((e) => Song.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    });
  }

  Future<void> _saveFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'favorites',
      jsonEncode(favorites.map((s) => s.toJson()).toList()),
    );
  }

  bool _isFav(Song s) => favorites.any((f) => f.key == s.key);

  void _toggleFav(Song s) {
    setState(() {
      if (_isFav(s)) {
        favorites = favorites.where((f) => f.key != s.key).toList();
      } else {
        favorites = [s, ...favorites];
      }
    });
    _saveFavorites();
  }

  Future<void> _load() async {
    setState(() => status = 'در حال گرفتن آهنگ‌ها از 1music.cc…');
    try {
      final list = await Api.fetchSongs();
      setState(() {
        songs = list;
        status = '${list.length} آهنگ از 1music.cc';
      });
    } catch (_) {
      setState(() => status = 'خطا در گرفتن آهنگ‌ها؛ اینترنت را چک کن');
    }
  }

  // ---- Search through the hidden WebView (invisible Turnstile) ----

  void _runSearchJs(String q) {
    final safe = q.replaceAll('\\', '\\\\').replaceAll("'", "\\'");
    webView.runJavaScript(
      "(function(){var t=window.turnstile?turnstile.getResponse():'';"
      "if(!t){WaveSearch.postMessage(JSON.stringify({type:'notoken'}));return;}"
      "fetch('https://api.1music.cc/search?songs='+encodeURIComponent('$safe')"
      "+'&token='+encodeURIComponent(t),{credentials:'include'})"
      ".then(function(r){return r.text()})"
      ".then(function(x){WaveSearch.postMessage(JSON.stringify({type:'result',body:x}));"
      "try{turnstile.reset()}catch(e){}})"
      ".catch(function(e){WaveSearch.postMessage(JSON.stringify({type:'error',body:''+e}))})"
      "})()",
    );
  }

  void _doSearch() {
    final q = searchController.text.trim();
    if (q.isEmpty) {
      setState(() => searchResults = null);
      return;
    }
    pendingQuery = q;
    setState(() {
      tab = 0;
      searching = true;
      status = 'در حال جست‌وجو در 1music.cc…';
    });
    searchTimeout?.cancel();
    searchTimeout = Timer(const Duration(seconds: 30), () {
      if (!mounted || !searching) return;
      setState(() {
        searching = false;
        showVerify = false;
        status = 'جست‌وجو جواب نداد؛ دوباره تلاش کن';
      });
    });
    _runSearchJs(q);
  }

  void _onSearchMessage(JavaScriptMessage message) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(message.message) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    switch (data['type']) {
      case 'notoken':
        setState(() => showVerify = true);
        _pollToken();
        break;
      case 'result':
        searchTimeout?.cancel();
        try {
          final body = (data['body'] ?? '').toString().trim();
          List<dynamic> arr;
          if (body.startsWith('[')) {
            arr = jsonDecode(body) as List<dynamic>;
          } else {
            final obj = jsonDecode(body) as Map<String, dynamic>;
            arr = (obj['music_list'] ?? obj['results'] ?? obj['data'] ?? [])
                as List<dynamic>;
          }
          final list = arr
              .map((e) => Song.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
          setState(() {
            searching = false;
            showVerify = false;
            searchResults = list;
            status = list.isEmpty
                ? 'نتیجه‌ای برای «$pendingQuery» پیدا نشد'
                : '${list.length} نتیجه برای «$pendingQuery»';
          });
        } catch (_) {
          setState(() {
            searching = false;
            status = 'خطا در جست‌وجو؛ دوباره تلاش کن';
          });
        }
        break;
      default:
        searchTimeout?.cancel();
        setState(() {
          searching = false;
          status = 'خطا در جست‌وجو؛ اینترنت را چک کن';
        });
    }
  }

  Future<void> _pollToken() async {
    while (mounted && showVerify) {
      await Future.delayed(const Duration(milliseconds: 1200));
      if (!mounted || !showVerify) return;
      try {
        final value = await webView.runJavaScriptReturningResult(
          "(window.turnstile?turnstile.getResponse():'')||''",
        );
        final token = value.toString().replaceAll('"', '');
        if (token.isNotEmpty && token != 'null') {
          setState(() => showVerify = false);
          if (pendingQuery.isNotEmpty) _runSearchJs(pendingQuery);
          return;
        }
      } catch (_) {}
    }
  }

  List<Song> get _visible {
    final base = tab == 1 ? favorites : (searchResults ?? songs);
    if (tab == 1 && searchController.text.trim().isNotEmpty) {
      final q = searchController.text.trim().toLowerCase();
      return base
          .where((s) =>
              s.title.toLowerCase().contains(q) ||
              s.artist.toLowerCase().contains(q))
          .toList();
    }
    return base;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF120826), Colors.black],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                _header(),
                _searchField(),
                _tabs(),
                Expanded(child: _list()),
              ],
            ),
          ),
          // Hidden WebView that solves the site's invisible Turnstile.
          if (showVerify)
            Positioned.fill(
              child: Container(
                color: Colors.black,
                padding: const EdgeInsets.only(top: 110),
                child: WebViewWidget(controller: webView),
              ),
            )
          else
            Positioned(
              width: 1,
              height: 1,
              child: Opacity(
                opacity: 0,
                child: WebViewWidget(controller: webView),
              ),
            ),
          if (showVerify) _verifyHeader(),
          ValueListenableBuilder<int>(
            valueListenable: audioHandler.tick,
            builder: (context, _, __) {
              final current = audioHandler.currentSong;
              if (current == null) return const SizedBox.shrink();
              return Positioned(
                left: 14,
                right: 14,
                bottom: 14,
                child: _MiniPlayer(
                  song: current,
                  onOpen: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => NowPlayingPage(
                        isFav: _isFav,
                        onToggleFav: _toggleFav,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: const LinearGradient(
                colors: [kAccent, Color(0xFF5B2EE5)],
              ),
            ),
            child: const Icon(Icons.music_note, color: Colors.white, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Wave Player',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                Text(status,
                    style: const TextStyle(fontSize: 12, color: kMuted)),
              ],
            ),
          ),
          IconButton(
            onPressed: _load,
            icon: const Icon(Icons.refresh, color: Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
      child: TextField(
        controller: searchController,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => _doSearch(),
        onChanged: (_) => setState(() {}),
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          hintText: 'جست‌وجو در 1music.cc و اینتر…',
          hintStyle: const TextStyle(color: kMuted),
          prefixIcon: const Icon(Icons.search, color: kMuted),
          suffixIcon: searching
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: kAccent),
                  ),
                )
              : (searchController.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, color: kMuted),
                      onPressed: () {
                        searchController.clear();
                        setState(() {
                          searchResults = null;
                          status = '${songs.length} آهنگ از 1music.cc';
                        });
                      },
                    )
                  : null),
          filled: true,
          fillColor: kCard,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: const BorderSide(color: kAccent),
          ),
        ),
      ),
    );
  }

  Widget _tabs() {
    Widget chip(int index, String label, IconData icon) {
      final selected = tab == index;
      return ChoiceChip(
        selected: selected,
        onSelected: (_) => setState(() => tab = index),
        avatar: Icon(icon,
            size: 18, color: selected ? Colors.white : kMuted),
        label: Text(label),
        labelStyle: TextStyle(color: selected ? Colors.white : kMuted),
        selectedColor: kAccent,
        backgroundColor: kCard,
        side: BorderSide.none,
        showCheckmark: false,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
      child: Row(
        children: [
          chip(0, 'همه‌ی آهنگ‌ها', Icons.library_music),
          const SizedBox(width: 10),
          chip(1, 'علاقه‌مندی‌ها', Icons.favorite),
        ],
      ),
    );
  }

  Widget _list() {
    final visible = _visible;
    if (visible.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.music_off, color: kMuted, size: 56),
            const SizedBox(height: 10),
            Text(
              tab == 1
                  ? 'هنوز آهنگی به علاقه‌مندی‌ها اضافه نکردی'
                  : 'آهنگی پیدا نشد',
              style: const TextStyle(color: kMuted, fontSize: 14),
            ),
          ],
        ),
      );
    }
    return ValueListenableBuilder<int>(
      valueListenable: audioHandler.tick,
      builder: (context, _, __) {
        final current = audioHandler.currentSong;
        return ListView.separated(
          padding: EdgeInsets.fromLTRB(18, 0, 18, current != null ? 110 : 20),
          itemCount: visible.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final song = visible[index];
            final isCurrent = current?.key == song.key;
            return _SongRow(
              song: song,
              isCurrent: isCurrent,
              isPlaying: isCurrent && audioHandler.isPlaying,
              isFav: _isFav(song),
              onTap: () => audioHandler.playQueue(visible, index),
              onFav: () => _toggleFav(song),
            );
          },
        );
      },
    );
  }

  Widget _verifyHeader() {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'تأیید امنیتی سایت',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
              const Text(
                'یک لحظه صبر کن تا تأیید کامل شود؛ اگر کپچا آمد همان را حل کن تا جست‌وجو خودکار انجام شود.',
                style: TextStyle(color: kMuted, fontSize: 13),
              ),
              TextButton(
                onPressed: () => setState(() {
                  showVerify = false;
                  searching = false;
                }),
                child: const Text('لغو', style: TextStyle(color: kGold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SongRow extends StatelessWidget {
  const _SongRow({
    required this.song,
    required this.isCurrent,
    required this.isPlaying,
    required this.isFav,
    required this.onTap,
    required this.onFav,
  });

  final Song song;
  final bool isCurrent;
  final bool isPlaying;
  final bool isFav;
  final VoidCallback onTap;
  final VoidCallback onFav;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isCurrent ? const Color(0xFF1C0B3D) : kCard,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Stack(
                children: [
                  _Artwork(url: song.thumbnail, size: 56, radius: 16),
                  if (isCurrent)
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        isPlaying ? Icons.graphic_eq : Icons.pause,
                        color: kGold,
                        size: 28,
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: isCurrent ? kGold : Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onFav,
                icon: Icon(
                  isFav ? Icons.favorite : Icons.favorite_border,
                  color: isFav ? const Color(0xFFFF4D6D) : kMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.url, required this.size, required this.radius});

  final String url;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        color: kAccent,
        child: url.isEmpty
            ? const Icon(Icons.music_note, color: Colors.white)
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.music_note, color: Colors.white),
              ),
      ),
    );
  }
}

class _MiniPlayer extends StatelessWidget {
  const _MiniPlayer({required this.song, required this.onOpen});

  final Song song;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    double dx = 0, dy = 0;
    return GestureDetector(
      onTap: onOpen,
      onPanStart: (_) {
        dx = 0;
        dy = 0;
      },
      onPanUpdate: (d) {
        dx += d.delta.dx;
        dy += d.delta.dy;
      },
      onPanEnd: (_) {
        if (dy < -70) {
          onOpen();
        } else if (dx < -90) {
          audioHandler.step(1);
        } else if (dx > 90) {
          audioHandler.step(-1);
        }
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            colors: [Color(0xFF1E0E42), Color(0xFF0D0D12)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                _Artwork(url: song.thumbnail, size: 54, radius: 14),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        audioHandler.lastError ?? song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => audioHandler.step(-1),
                  icon: const Icon(Icons.skip_previous, color: Colors.white),
                ),
                FilledButton(
                  onPressed: audioHandler.toggle,
                  style: FilledButton.styleFrom(
                    backgroundColor: kAccent,
                    shape: const CircleBorder(),
                    padding: const EdgeInsets.all(12),
                  ),
                  child: Icon(
                    audioHandler.loading
                        ? Icons.hourglass_empty
                        : (audioHandler.isPlaying
                            ? Icons.pause
                            : Icons.play_arrow),
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                IconButton(
                  onPressed: () => audioHandler.step(1),
                  icon: const Icon(Icons.skip_next, color: Colors.white),
                ),
              ],
            ),
            const SizedBox(height: 8),
            StreamBuilder<Duration>(
              stream: audioHandler.positionStream,
              builder: (context, snapshot) {
                final pos = snapshot.data ?? Duration.zero;
                final dur = audioHandler.duration ?? Duration.zero;
                final value = dur.inMilliseconds > 0
                    ? pos.inMilliseconds / dur.inMilliseconds
                    : 0.0;
                return LinearProgressIndicator(
                  value: value.clamp(0.0, 1.0),
                  color: kGold,
                  backgroundColor: Colors.white.withValues(alpha: 0.15),
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(2),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({
    super.key,
    required this.isFav,
    required this.onToggleFav,
  });

  final bool Function(Song) isFav;
  final void Function(Song) onToggleFav;

  String _fmt(Duration d) {
    final s = d.inSeconds < 0 ? 0 : d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ValueListenableBuilder<int>(
        valueListenable: audioHandler.tick,
        builder: (context, _, __) {
          final song = audioHandler.currentSong;
          if (song == null) {
            return const Center(
              child: Text('آهنگی در حال پخش نیست',
                  style: TextStyle(color: kMuted)),
            );
          }
          double dx = 0, dy = 0;
          return GestureDetector(
            onPanStart: (_) {
              dx = 0;
              dy = 0;
            },
            onPanUpdate: (d) {
              dx += d.delta.dx;
              dy += d.delta.dy;
            },
            onPanEnd: (_) {
              if (dy > 110) {
                Navigator.of(context).pop();
              } else if (dx < -110) {
                audioHandler.step(1);
              } else if (dx > 110) {
                audioHandler.step(-1);
              }
            },
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF160A33), Colors.black],
                ),
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.keyboard_arrow_down,
                                color: Colors.white, size: 32),
                          ),
                          const Spacer(),
                          const Text('در حال پخش',
                              style: TextStyle(color: kMuted, fontSize: 13)),
                          const Spacer(),
                          IconButton(
                            onPressed: () => onToggleFav(song),
                            icon: Icon(
                              isFav(song)
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: isFav(song)
                                  ? const Color(0xFFFF4D6D)
                                  : Colors.white,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final size = constraints.maxWidth;
                          return GestureDetector(
                            onTap: audioHandler.toggle,
                            onDoubleTapDown: (details) {
                              final pos = audioHandler.position;
                              if (details.localPosition.dx < size / 2) {
                                final target =
                                    pos - const Duration(seconds: 10);
                                audioHandler.seek(
                                    target.isNegative ? Duration.zero : target);
                              } else {
                                audioHandler
                                    .seek(pos + const Duration(seconds: 10));
                              }
                            },
                            child: _Artwork(
                                url: song.thumbnail, size: size, radius: 32),
                          );
                        },
                      ),
                      const SizedBox(height: 28),
                      Text(
                        song.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        audioHandler.lastError ??
                            '${song.artist} · ${song.album}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kMuted, fontSize: 15),
                      ),
                      const SizedBox(height: 24),
                      StreamBuilder<Duration>(
                        stream: audioHandler.positionStream,
                        builder: (context, snapshot) {
                          final pos = snapshot.data ?? Duration.zero;
                          final dur = audioHandler.duration ?? Duration.zero;
                          final value = dur.inMilliseconds > 0
                              ? pos.inMilliseconds / dur.inMilliseconds
                              : 0.0;
                          return Column(
                            children: [
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  thumbColor: kGold,
                                  activeTrackColor: kGold,
                                  inactiveTrackColor:
                                      Colors.white.withValues(alpha: 0.15),
                                ),
                                child: Slider(
                                  value: value.clamp(0.0, 1.0),
                                  onChanged: (v) {
                                    audioHandler.seek(Duration(
                                      milliseconds:
                                          (dur.inMilliseconds * v).round(),
                                    ));
                                  },
                                ),
                              ),
                              Row(
                                children: [
                                  Text(_fmt(pos),
                                      style: const TextStyle(
                                          color: kMuted, fontSize: 12)),
                                  const Spacer(),
                                  Text(_fmt(dur),
                                      style: const TextStyle(
                                          color: kMuted, fontSize: 12)),
                                ],
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            onPressed: () {
                              audioHandler.shuffle = !audioHandler.shuffle;
                              audioHandler.tick.value++;
                            },
                            icon: Icon(
                              Icons.shuffle,
                              color:
                                  audioHandler.shuffle ? kGold : kMuted,
                              size: 26,
                            ),
                          ),
                          IconButton(
                            onPressed: () => audioHandler.step(-1),
                            icon: const Icon(Icons.skip_previous,
                                color: Colors.white, size: 40),
                          ),
                          FilledButton(
                            onPressed: audioHandler.toggle,
                            style: FilledButton.styleFrom(
                              backgroundColor: kAccent,
                              shape: const CircleBorder(),
                              padding: const EdgeInsets.all(22),
                            ),
                            child: Icon(
                              audioHandler.loading
                                  ? Icons.hourglass_empty
                                  : (audioHandler.isPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow),
                              color: Colors.white,
                              size: 42,
                            ),
                          ),
                          IconButton(
                            onPressed: () => audioHandler.step(1),
                            icon: const Icon(Icons.skip_next,
                                color: Colors.white, size: 40),
                          ),
                          IconButton(
                            onPressed: () {
                              audioHandler.repeatMode =
                                  (audioHandler.repeatMode + 1) % 3;
                              audioHandler.tick.value++;
                            },
                            icon: Icon(
                              audioHandler.repeatMode == 2
                                  ? Icons.repeat_one
                                  : Icons.repeat,
                              color: audioHandler.repeatMode > 0
                                  ? kGold
                                  : kMuted,
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
