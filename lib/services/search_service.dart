import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../models/song.dart';
import '../ui/theme.dart';
import 'api.dart';

/// Song search through a hidden WebView that solves 1music.cc's invisible
/// Turnstile, extracted unchanged from the v10 single-file `main.dart`.
///
/// The WebView loads https://1music.cc/en on construction and stays alive
/// (rendered 1x1 by [SearchWebView]) so the page's Turnstile widget can
/// mint tokens. [search] runs JS in the page context: it reads the token
/// via `turnstile.getResponse()`, fetches the search API with the page's
/// credentials, and posts the outcome back over the `WaveSearch` JS
/// channel. When no token is available yet, [showVerify] flips to true so
/// the UI can reveal the WebView (plus [VerifyHeader]) and the token is
/// polled until the user passes the challenge, then the pending search
/// re-runs automatically.
///
/// The UI sets [onResults] / [onError] and listens to this notifier for
/// [searching] / [showVerify] changes.
class SearchService extends ChangeNotifier {
  SearchService() {
    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'WaveSearch',
        onMessageReceived: _onSearchMessage,
      )
      ..loadRequest(Uri.parse('https://1music.cc/en'));
  }

  /// The WebView that hosts the Turnstile widget; render it with
  /// [SearchWebView] somewhere in the widget tree (hidden is fine).
  late final WebViewController controller;

  /// True while a search is in flight (including waiting on verification).
  bool searching = false;

  /// True when the WebView must be shown so the user can pass the
  /// Turnstile challenge.
  bool showVerify = false;

  /// The query of the most recent [search] call, re-run automatically
  /// once verification produces a token.
  String pendingQuery = '';

  /// Called with the parsed results and the query they belong to.
  void Function(List<Song> results, String query)? onResults;

  /// Called with a Persian, user-facing error message.
  void Function(String message)? onError;

  /// Called when the user cancels verification, so the UI can reset
  /// its "searching" status line.
  void Function()? onCancel;

  Timer? _searchTimeout;
  bool _disposed = false;
  bool _polling = false;

  /// Incremented per [search] (and on cancel); JS messages carry the
  /// generation they belong to so a late reply from an older search
  /// cannot clobber the current one.
  int _generation = 0;

  /// Starts a search for [query] (trimmed; empty queries are ignored).
  ///
  /// Arms the 30s timeout, then runs the search JS in the page. Outcomes
  /// arrive asynchronously via [onResults] / [onError]; watch [searching]
  /// and [showVerify] through this notifier meanwhile.
  void search(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    pendingQuery = q;
    searching = true;
    final generation = ++_generation;
    notifyListeners();
    _searchTimeout?.cancel();
    _searchTimeout = Timer(const Duration(seconds: 30), () {
      if (_disposed || !searching || generation != _generation) return;
      searching = false;
      showVerify = false;
      notifyListeners();
      onError?.call('جست‌وجو جواب نداد؛ دوباره تلاش کن');
    });
    _runSearchJs(q, generation);
  }

  /// Hides the verification WebView and abandons the pending search.
  void cancelVerify() {
    _searchTimeout?.cancel();
    _generation++; // invalidate any in-flight search reply
    showVerify = false;
    searching = false;
    notifyListeners();
    onCancel?.call();
  }

  @override
  void dispose() {
    _disposed = true;
    _searchTimeout?.cancel();
    super.dispose();
  }

  void _runSearchJs(String q, int generation) {
    final safe = q.replaceAll('\\', '\\\\').replaceAll("'", "\\'");
    unawaited(
      controller
          .runJavaScript(
            "(function(){var t=window.turnstile?turnstile.getResponse():'';"
            "if(!t){WaveSearch.postMessage(JSON.stringify({type:'notoken',gen:$generation}));return;}"
            "fetch('https://api.1music.cc/search?songs='+encodeURIComponent('$safe')"
            "+'&token='+encodeURIComponent(t),{credentials:'include'})"
            ".then(function(r){return r.text()})"
            ".then(function(x){WaveSearch.postMessage(JSON.stringify({type:'result',gen:$generation,body:x}));"
            "try{turnstile.reset()}catch(e){}})"
            ".catch(function(e){WaveSearch.postMessage(JSON.stringify({type:'error',gen:$generation,body:''+e}));"
            "try{turnstile.reset()}catch(e2){}})"
            "})()",
          )
          .catchError((Object _) {
            // The page could not run the script at all; surface the
            // same error as a failed fetch instead of hanging.
            if (_disposed || generation != _generation || !searching) return;
            _searchTimeout?.cancel();
            searching = false;
            showVerify = false;
            notifyListeners();
            onError?.call('خطا در جست‌وجو؛ اینترنت را چک کن');
          }),
    );
  }

  void _onSearchMessage(JavaScriptMessage message) {
    if (_disposed) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(message.message);
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    // Drop replies from an older search, or after timeout/cancel:
    // only the current in-flight search may change state.
    if (decoded['gen'] != _generation || !searching) return;
    switch (decoded['type']) {
      case 'notoken':
        showVerify = true;
        notifyListeners();
        unawaited(_pollToken());
      case 'result':
        _searchTimeout?.cancel();
        searching = false;
        showVerify = false;
        notifyListeners();
        onResults?.call(
          parseSearchResponse((decoded['body'] ?? '').toString()),
          pendingQuery,
        );
      default:
        _searchTimeout?.cancel();
        searching = false;
        showVerify = false;
        notifyListeners();
        onError?.call('خطا در جست‌وجو؛ اینترنت را چک کن');
    }
  }

  /// While the verify WebView is visible, checks every 1200ms whether
  /// Turnstile has produced a token; once it has, hides the WebView and
  /// re-runs the pending search.
  Future<void> _pollToken() async {
    if (_polling) return;
    _polling = true;
    try {
      while (!_disposed && showVerify) {
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (_disposed || !showVerify) return;
        final Object value;
        try {
          value = await controller.runJavaScriptReturningResult(
            "(window.turnstile?turnstile.getResponse():'')||''",
          );
        } on Object {
          // Page not ready to answer yet; keep polling.
          continue;
        }
        // The eval awaited: bail if cancelled/disposed meanwhile instead
        // of acting on a stale token.
        if (_disposed || !showVerify) return;
        final token = value.toString().replaceAll('"', '');
        if (token.isNotEmpty && token != 'null') {
          showVerify = false;
          notifyListeners();
          if (searching && pendingQuery.isNotEmpty) {
            _runSearchJs(pendingQuery, _generation);
          }
          return;
        }
      }
    } finally {
      _polling = false;
    }
  }
}

/// Renders [SearchService.controller] full-size while verification is
/// needed, and as an invisible 1x1 box otherwise (the WebView must stay
/// in the tree so Turnstile keeps working).
///
/// Listens to [service] itself, so it flips between the two states
/// without the parent rebuilding. The parent only positions it: wrap it
/// in `Positioned.fill` inside a `Stack`. That is safe for both states —
/// while verifying it fills the screen, and while hidden it collapses
/// to a 1x1 box pinned top-left inside an [IgnorePointer], so it never
/// blocks touches to the UI underneath.
class SearchWebView extends StatelessWidget {
  const SearchWebView({required this.service, super.key});

  final SearchService service;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        if (service.showVerify) {
          return Container(
            color: Colors.black,
            padding: const EdgeInsets.only(top: 110),
            child: WebViewWidget(controller: service.controller),
          );
        }
        // Align + IgnorePointer: under Positioned.fill a bare 1x1
        // SizedBox would be stretched full-screen by the tight
        // constraints and swallow every touch invisibly.
        return Align(
          alignment: Alignment.topLeft,
          child: IgnorePointer(
            child: SizedBox(
              width: 1,
              height: 1,
              child: Opacity(
                opacity: 0,
                child: WebViewWidget(controller: service.controller),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Persian header shown above the verification WebView, with a cancel
/// button wired to [SearchService.cancelVerify].
///
/// The parent positions it (reference: `Positioned(top: 0, left: 0,
/// right: 0)`) and only includes it while `service.showVerify` is true.
class VerifyHeader extends StatelessWidget {
  const VerifyHeader({required this.service, super.key});

  final SearchService service;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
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
              onPressed: service.cancelVerify,
              // Reference used kGold, which theme.dart dropped; it held
              // the same value as kAccent.
              child: const Text('لغو', style: TextStyle(color: kAccent)),
            ),
          ],
        ),
      ),
    );
  }
}
