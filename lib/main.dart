import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:webview_flutter/webview_flutter.dart';

const kAccent = Color(0xFF5B8DEF);
const kGold = Color(0xFF5B8DEF);
const kCard = Color(0xFF17171A);
const kSheet = Color(0xFF17171A);
const kBlue = Color(0xFF5B8DEF);
const kTeal = Color(0xFF12333F);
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
  int tab = 1;
  String status = 'در حال گرفتن آهنگ‌ها از 1music.cc…';
  bool searching = false;
  bool showVerify = false;
  bool showSearch = false;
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
      tab = 1;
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
    final base = tab == 0 ? favorites : (searchResults ?? songs);
    if (tab == 0 && searchController.text.trim().isNotEmpty) {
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
          Container(color: Colors.black),
          SafeArea(
            child: Column(
              children: [
                _header(),
                _tabs(),
                if (showSearch) _searchField(),
                Expanded(child: _sheet()),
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
                left: 6,
                right: 6,
                bottom: 8,
                child: _MiniPlayer(
                  song: current,
                  onOpen: () => Navigator.of(context).push(
                    PageRouteBuilder(
                      transitionDuration: const Duration(milliseconds: 420),
                      reverseTransitionDuration:
                          const Duration(milliseconds: 340),
                      pageBuilder: (_, __, ___) => NowPlayingPage(
                        isFav: _isFav,
                        onToggleFav: _toggleFav,
                      ),
                      transitionsBuilder: (_, animation, __, child) {
                        final curved = CurvedAnimation(
                          parent: animation,
                          curve: Curves.easeOutCubic,
                          reverseCurve: Curves.easeInCubic,
                        );
                        return SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 1),
                            end: Offset.zero,
                          ).animate(curved),
                          child: child,
                        );
                      },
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
      padding: const EdgeInsets.fromLTRB(24, 18, 12, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Wave Player',
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                letterSpacing: -0.5,
              ),
            ),
          ),
          IconButton(
            onPressed: () => setState(() => showSearch = !showSearch),
            icon: const Icon(Icons.search, color: Colors.white, size: 27),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white, size: 27),
            color: const Color(0xFF232328),
            onSelected: (v) {
              if (v == 'refresh') _load();
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'refresh',
                child: Text('تازه‌سازی لیست', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _searchField() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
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
    const labels = ['Favorites', 'Tracks', 'Playlists'];
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 18),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          for (var i = 0; i < labels.length; i++)
            GestureDetector(
              onTap: () => setState(() => tab = i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  style: TextStyle(
                    fontSize: tab == i ? 30 : 17,
                    fontWeight: tab == i ? FontWeight.w500 : FontWeight.w400,
                    color: tab == i ? Colors.white : const Color(0xFF8E8E96),
                  ),
                  child: Text(labels[i]),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sheet() {
    return Container(
      decoration: const BoxDecoration(
        color: kSheet,
        borderRadius: BorderRadius.vertical(top: Radius.circular(34)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 18, 6),
            child: Row(
              children: [
                const Icon(Icons.sort, color: Color(0xFFB9B9C0), size: 24),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFB9B9C0),
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                _circleButton(
                  icon: Icons.shuffle,
                  active: audioHandler.shuffle,
                  onTap: () {
                    audioHandler.shuffle = !audioHandler.shuffle;
                    audioHandler.tick.value++;
                    setState(() {});
                  },
                ),
                const SizedBox(width: 12),
                _circleButton(
                  icon: Icons.play_arrow,
                  onTap: () {
                    final v = _visible;
                    if (v.isNotEmpty) audioHandler.playQueue(v, 0);
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0.04, 0),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: KeyedSubtree(
                key: ValueKey('tab-$tab-${searchResults != null}'),
                child: _list(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circleButton({
    required IconData icon,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Material(
      color: active ? kBlue : const Color(0xFF2B2B30),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Icon(icon, color: Colors.white, size: 26),
        ),
      ),
    );
  }

  Widget _list() {
    if (tab == 2) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.queue_music, color: kMuted, size: 56),
            const SizedBox(height: 10),
            Text(
              favorites.isEmpty
                  ? 'پلی‌لیستی نداری؛ آهنگ‌ها رو قلب بزن تا اینجا بیان'
                  : 'علاقه‌مندی‌ها: ${favorites.length} آهنگ',
              style: const TextStyle(color: kMuted, fontSize: 14),
            ),
            if (favorites.isNotEmpty) ...[
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => audioHandler.playQueue(favorites, 0),
                style: FilledButton.styleFrom(backgroundColor: kBlue),
                child: const Text('پخش علاقه‌مندی‌ها'),
              ),
            ],
          ],
        ),
      );
    }
    final visible = _visible;
    if (visible.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.music_off, color: kMuted, size: 56),
            const SizedBox(height: 10),
            Text(
              tab == 0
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
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(20, 4, 8, current != null ? 104 : 20),
          itemCount: visible.length,
          itemBuilder: (context, index) {
            final song = visible[index];
            final isCurrent = current?.key == song.key;
            return TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: 260 + (index % 8) * 35),
              curve: Curves.easeOutCubic,
              builder: (context, value, child) => Opacity(
                opacity: value,
                child: Transform.translate(
                  offset: Offset(0, 14 * (1 - value)),
                  child: child,
                ),
              ),
              child: _SongRow(
                song: song,
                isCurrent: isCurrent,
                isPlaying: isCurrent && audioHandler.isPlaying,
                isFav: _isFav(song),
                onTap: () => audioHandler.playQueue(visible, index),
                onFav: () => _toggleFav(song),
              ),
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
    final titleColor = isCurrent ? kBlue : Colors.white;
    final artistColor = isCurrent ? kBlue : const Color(0xFF9A9AA2);
    return Column(
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 13),
              child: Row(
                children: [
                  _Artwork(url: song.thumbnail, size: 62, radius: 13),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: titleColor,
                            fontWeight: FontWeight.w400,
                            fontSize: 20,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: artistColor, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert,
                        color: Color(0xFFC9C9D1), size: 24),
                    color: const Color(0xFF232328),
                    onSelected: (v) {
                      if (v == 'fav') onFav();
                      if (v == 'play') onTap();
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                        value: 'play',
                        child: Text('پخش',
                            style: TextStyle(color: Colors.white)),
                      ),
                      PopupMenuItem(
                        value: 'fav',
                        child: Text(
                          isFav ? 'حذف از علاقه‌مندی‌ها' : 'افزودن به علاقه‌مندی‌ها',
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(left: 80, right: 12),
          child: Divider(height: 1, color: Color(0xFF2E2E34)),
        ),
      ],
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
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Transform.translate(
        offset: Offset(0, 70 * (1 - value)),
        child: Opacity(opacity: value, child: child),
      ),
      child: GestureDetector(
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
          if (dy < -60) {
            onOpen();
          } else if (dx < -90) {
            audioHandler.step(1);
          } else if (dx > 90) {
            audioHandler.step(-1);
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: kTeal,
            borderRadius: BorderRadius.circular(40),
          ),
          child: Row(
            children: [
              Hero(
                tag: 'artwork',
                child: ClipOval(
                  child: _Artwork(url: song.thumbnail, size: 54, radius: 27),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      audioHandler.lastError ?? song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Color(0xFFB9CBD3), fontSize: 13),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => audioHandler.step(-1),
                icon: const Icon(Icons.skip_previous,
                    color: Colors.white, size: 30),
              ),
              IconButton(
                onPressed: audioHandler.toggle,
                icon: Icon(
                  audioHandler.loading
                      ? Icons.hourglass_empty
                      : (audioHandler.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow),
                  color: Colors.white,
                  size: 34,
                ),
              ),
              IconButton(
                onPressed: () => audioHandler.step(1),
                icon:
                    const Icon(Icons.skip_next, color: Colors.white, size: 30),
              ),
              IconButton(
                onPressed: onOpen,
                icon: const Icon(Icons.queue_music,
                    color: Colors.white, size: 27),
              ),
            ],
          ),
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
              decoration: const BoxDecoration(color: Colors.black),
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
                            child: Hero(
                              tag: 'artwork',
                              child: _Artwork(
                                  url: song.thumbnail, size: size, radius: 24),
                            ),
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
