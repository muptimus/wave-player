import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../player/wave_audio_handler.dart';
import 'artwork.dart';
import 'theme.dart';

/// Full-screen now playing page, pushed with a slide-up transition
/// from the mini player; the cover flies over via the shared
/// `'artwork'` hero tag.
///
/// Gestures: swipe down closes, swipe left/right skips next/previous,
/// tapping the cover toggles play, double-tapping its left/right half
/// seeks -/+10 seconds. Rebuilds on [WaveAudioHandler.tick]; a
/// playback error replaces the artist/album line.
class NowPlayingPage extends StatefulWidget {
  const NowPlayingPage({
    required this.handler,
    required this.isFav,
    required this.onToggleFav,
    super.key,
  });

  final WaveAudioHandler handler;
  final bool Function(Song) isFav;
  final void Function(Song) onToggleFav;

  @override
  State<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends State<NowPlayingPage> {
  double _dx = 0;
  double _dy = 0;

  String _fmt(Duration d) {
    final s = d.inSeconds < 0 ? 0 : d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final handler = widget.handler;
    return Scaffold(
      body: ValueListenableBuilder<int>(
        valueListenable: handler.tick,
        builder: (context, _, __) {
          final song = handler.currentSong;
          if (song == null) {
            return const Center(
              child: Text(
                'آهنگی در حال پخش نیست',
                style: TextStyle(color: kMuted),
              ),
            );
          }
          return GestureDetector(
            onPanStart: (_) {
              _dx = 0;
              _dy = 0;
            },
            onPanUpdate: (d) {
              _dx += d.delta.dx;
              _dy += d.delta.dy;
            },
            onPanEnd: (_) {
              if (_dy > 110) {
                Navigator.of(context).pop();
              } else if (_dx < -110) {
                unawaited(handler.step(1));
              } else if (_dx > 110) {
                unawaited(handler.step(-1));
              }
            },
            child: ColoredBox(
              color: Colors.black,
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
                            icon: const Icon(
                              Icons.keyboard_arrow_down,
                              color: Colors.white,
                              size: 32,
                            ),
                          ),
                          const Spacer(),
                          const Text(
                            'در حال پخش',
                            style: TextStyle(color: kMuted, fontSize: 13),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: () => widget.onToggleFav(song),
                            icon: Icon(
                              widget.isFav(song)
                                  ? Icons.favorite
                                  : Icons.favorite_border,
                              color: widget.isFav(song)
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
                            onTap: () => unawaited(handler.toggle()),
                            onDoubleTapDown: (details) {
                              final pos = handler.position;
                              if (details.localPosition.dx < size / 2) {
                                final target =
                                    pos - const Duration(seconds: 10);
                                unawaited(
                                  handler.seek(
                                    target.isNegative
                                        ? Duration.zero
                                        : target,
                                  ),
                                );
                              } else {
                                unawaited(
                                  handler.seek(
                                    pos + const Duration(seconds: 10),
                                  ),
                                );
                              }
                            },
                            child: Hero(
                              tag: 'artwork',
                              child: Artwork(
                                url: song.thumbnail,
                                size: size,
                                radius: 24,
                              ),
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
                        handler.lastError ??
                            '${song.artist} · ${song.album}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: kMuted, fontSize: 15),
                      ),
                      const SizedBox(height: 24),
                      StreamBuilder<Duration>(
                        stream: handler.positionStream,
                        builder: (context, snapshot) {
                          final pos = snapshot.data ?? Duration.zero;
                          final dur = handler.duration ?? Duration.zero;
                          final value = dur.inMilliseconds > 0
                              ? pos.inMilliseconds / dur.inMilliseconds
                              : 0.0;
                          return Column(
                            children: [
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  thumbColor: kAccent,
                                  activeTrackColor: kAccent,
                                  inactiveTrackColor:
                                      Colors.white.withValues(alpha: 0.15),
                                ),
                                child: Slider(
                                  value: value.clamp(0.0, 1.0),
                                  onChanged: (v) {
                                    unawaited(
                                      handler.seek(
                                        Duration(
                                          milliseconds:
                                              (dur.inMilliseconds * v).round(),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              Row(
                                children: [
                                  Text(
                                    _fmt(pos),
                                    style: const TextStyle(
                                      color: kMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                  const Spacer(),
                                  Text(
                                    _fmt(dur),
                                    style: const TextStyle(
                                      color: kMuted,
                                      fontSize: 12,
                                    ),
                                  ),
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
                            onPressed: handler.toggleShuffle,
                            icon: Icon(
                              Icons.shuffle,
                              color: handler.shuffle ? kAccent : kMuted,
                              size: 26,
                            ),
                          ),
                          IconButton(
                            onPressed: () => unawaited(handler.step(-1)),
                            icon: const Icon(
                              Icons.skip_previous,
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                          FilledButton(
                            onPressed: () => unawaited(handler.toggle()),
                            style: FilledButton.styleFrom(
                              backgroundColor: kAccent,
                              shape: const CircleBorder(),
                              padding: const EdgeInsets.all(22),
                            ),
                            child: Icon(
                              handler.loading
                                  ? Icons.hourglass_empty
                                  : handler.isPlaying
                                      ? Icons.pause
                                      : Icons.play_arrow,
                              color: Colors.white,
                              size: 42,
                            ),
                          ),
                          IconButton(
                            onPressed: () => unawaited(handler.step(1)),
                            icon: const Icon(
                              Icons.skip_next,
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                          IconButton(
                            onPressed: handler.cycleRepeat,
                            icon: Icon(
                              handler.repeatMode == 2
                                  ? Icons.repeat_one
                                  : Icons.repeat,
                              color: handler.repeatMode > 0
                                  ? kAccent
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
