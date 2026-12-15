import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../player/wave_audio_handler.dart';
import '../services/api.dart';
import '../services/favorites_store.dart';
import '../services/search_service.dart';
import 'mini_player.dart';
import 'now_playing_page.dart';
import 'song_row.dart';
import 'theme.dart';

/// Samsung Music style home screen: "Wave Player" header with search
/// and overflow (refresh), centered Favorites/Tracks/Playlists tabs
/// with the selected tab enlarged, and a dark rounded-top sheet with
/// the status row (circular shuffle/play buttons) and the song list.
///
/// Wires the song feed ([Api.fetchSongs]), favorites
/// ([FavoritesStore]), site search ([SearchService] with its hidden
/// WebView kept in the tree) and playback ([WaveAudioHandler], via its
/// tick notifier for the list highlight and the mini player overlay).
class HomePage extends StatefulWidget {
  const HomePage({required this.handler, super.key});

  final WaveAudioHandler handler;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _favoritesStore = FavoritesStore();

  List<Song> songs = [];
  List<Song> favorites = [];
  List<Song>? searchResults;
  int tab = 1;
  String status = 'در حال گرفتن آهنگ‌ها از 1music.cc…';
  bool showSearch = false;
  final searchController = TextEditingController();
  late final SearchService searchService;

  bool get searching => searchService.searching;

  @override
  void initState() {
    super.initState();
    searchService = SearchService()
      ..onResults = _onSearchResults
      ..onError = _onSearchError
      ..onCancel = _onSearchCancelled
      ..addListener(_onSearchChanged);
    unawaited(_loadFavorites());
    unawaited(_load());
  }

  @override
  void dispose() {
    searchService
      ..removeListener(_onSearchChanged)
      ..dispose();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    final list = await _favoritesStore.load();
    if (!mounted) return;
    setState(() => favorites = list);
  }

  bool _isFav(Song s) => FavoritesStore.isFavorite(favorites, s);

  void _toggleFav(Song s) {
    setState(() => favorites = FavoritesStore.toggle(favorites, s));
    // Repaint tick listeners (now playing heart) too: the home
    // setState alone does not rebuild the pushed route.
    widget.handler.tick.value++;
    unawaited(_favoritesStore.save(favorites));
  }

  Future<void> _load() async {
    setState(() {
      status = 'در حال گرفتن آهنگ‌ها از 1music.cc…';
      // A refresh returns to the plain feed; stale search results
      // would disagree with the status line.
      searchResults = null;
    });
    try {
      final list = await Api.fetchSongs();
      if (!mounted) return;
      setState(() {
        songs = list;
        status = '${list.length} آهنگ از 1music.cc';
      });
    } on Object {
      if (!mounted) return;
      setState(() => status = 'خطا در گرفتن آهنگ‌ها؛ اینترنت را چک کن');
    }
  }

  // ---- Search through the hidden WebView (invisible Turnstile) ----

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _onSearchResults(List<Song> list, String query) {
    if (!mounted) return;
    setState(() {
      searchResults = list;
      status = list.isEmpty
          ? 'نتیجه‌ای برای «$query» پیدا نشد'
          : '${list.length} نتیجه برای «$query»';
    });
  }

  void _onSearchCancelled() {
    if (!mounted) return;
    setState(() => status = '${songs.length} آهنگ از 1music.cc');
  }

  void _onSearchError(String message) {
    if (!mounted) return;
    setState(() => status = message);
  }

  void _doSearch() {
    final q = searchController.text.trim();
    if (q.isEmpty) {
      setState(() => searchResults = null);
      return;
    }
    // Searching from Favorites switches to Tracks so results show.
    setState(() {
      tab = 1;
      status = 'در حال جست‌وجو در 1music.cc…';
    });
    searchService.search(q);
  }

  /// Songs backing the visible tab content; the status-row play button
  /// plays this list, so on Playlists (favorites-backed) it plays the
  /// favorites, not the feed.
  List<Song> get _visible {
    final base = tab == 1 ? searchResults ?? songs : favorites;
    if (tab == 0 && searchController.text.trim().isNotEmpty) {
      final q = searchController.text.trim().toLowerCase();
      return base
          .where(
            (s) =>
                s.title.toLowerCase().contains(q) ||
                s.artist.toLowerCase().contains(q),
          )
          .toList();
    }
    return base;
  }

  void _openNowPlaying(BuildContext context) {
    unawaited(
      Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 420),
          reverseTransitionDuration: const Duration(milliseconds: 340),
          pageBuilder: (_, __, ___) => NowPlayingPage(
            handler: widget.handler,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          const ColoredBox(color: Colors.black),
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
          // Hidden WebView that solves the site's invisible Turnstile;
          // it must stay in the tree and reveals itself for verify.
          Positioned.fill(child: SearchWebView(service: searchService)),
          if (searchService.showVerify)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: VerifyHeader(service: searchService),
            ),
          ValueListenableBuilder<int>(
            valueListenable: widget.handler.tick,
            builder: (context, _, __) {
              final current = widget.handler.currentSong;
              if (current == null) return const SizedBox.shrink();
              return Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: MiniPlayer(
                  song: current,
                  handler: widget.handler,
                  onOpen: () => _openNowPlaying(context),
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
      padding: const EdgeInsets.fromLTRB(24, 22, 12, 4),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Wave Player',
              style: TextStyle(
                fontSize: 30,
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
              if (v == 'refresh') unawaited(_load());
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'refresh',
                child: Text(
                  'تازه‌سازی لیست',
                  style: TextStyle(color: Colors.white),
                ),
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
                      strokeWidth: 2,
                      color: kAccent,
                    ),
                  ),
                )
              : searchController.text.isNotEmpty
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
                  : null,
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
      padding: const EdgeInsets.only(top: 20, bottom: 22),
      // scaleDown keeps the three tabs on one line on narrow screens
      // (~360dp) without changing their size when they already fit.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            for (var i = 0; i < labels.length; i++)
              GestureDetector(
                onTap: () => setState(() => tab = i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutCubic,
                    style: TextStyle(
                      fontSize: tab == i ? 34 : 19,
                      fontWeight:
                          tab == i ? FontWeight.w500 : FontWeight.w400,
                      color: tab == i
                          ? Colors.white
                          : const Color(0xFF8E8E96),
                    ),
                    child: Text(labels[i]),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _sheet() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: kSheet,
        borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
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
                    // 'Date added' only for the plain loaded state;
                    // loading, search and error statuses (e.g. a failed
                    // manual refresh) must stay visible.
                    tab == 1 &&
                            searchResults == null &&
                            !searching &&
                            songs.isNotEmpty &&
                            status == '${songs.length} آهنگ از 1music.cc'
                        ? 'Date added'
                        : status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFB9B9C0),
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                // Rebuild on handler ticks too: shuffle can also flip
                // from the now playing page while home sits underneath.
                ValueListenableBuilder<int>(
                  valueListenable: widget.handler.tick,
                  builder: (context, _, __) => _CircleButton(
                    icon: Icons.shuffle,
                    active: widget.handler.shuffle,
                    onTap: widget.handler.toggleShuffle,
                  ),
                ),
                const SizedBox(width: 12),
                _CircleButton(
                  icon: Icons.play_arrow,
                  onTap: () {
                    final v = _visible;
                    if (v.isNotEmpty) {
                      unawaited(widget.handler.playQueue(v, 0));
                    }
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
                key: ValueKey<String>('tab-$tab-${searchResults != null}'),
                child: _list(),
              ),
            ),
          ),
        ],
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
                onPressed: () =>
                    unawaited(widget.handler.playQueue(favorites, 0)),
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
      valueListenable: widget.handler.tick,
      builder: (context, _, __) {
        final current = widget.handler.currentSong;
        return ListView.builder(
          padding: EdgeInsets.fromLTRB(20, 4, 8, current != null ? 104 : 20),
          itemCount: visible.length,
          itemBuilder: (context, index) {
            final song = visible[index];
            return SongRow(
              song: song,
              isCurrent: current?.key == song.key,
              isFav: _isFav(song),
              onTap: () =>
                  unawaited(widget.handler.playQueue(visible, index)),
              onFav: () => _toggleFav(song),
            );
          },
        );
      },
    );
  }
}

/// Circular shuffle/play button in the sheet status row; blue when
/// [active] (shuffle on), dark gray otherwise.
class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? kBlue : const Color(0xFF2B2B30),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 58,
          height: 58,
          child: Icon(icon, color: Colors.white, size: 28),
        ),
      ),
    );
  }
}
