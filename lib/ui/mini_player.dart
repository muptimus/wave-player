import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../player/wave_audio_handler.dart';
import 'artwork.dart';
import 'theme.dart';

/// Full-width dark-teal pill mini player stuck to the bottom of the
/// home screen, with circular hero artwork and prev/play/next/queue
/// controls.
///
/// Gestures: tap or swipe up opens now playing ([onOpen]), swipe left
/// skips to the next song, swipe right goes to the previous one. It
/// slides up and fades in when it first appears. A playback error
/// ([WaveAudioHandler.lastError]) replaces the artist line.
class MiniPlayer extends StatefulWidget {
  const MiniPlayer({
    required this.song,
    required this.handler,
    required this.onOpen,
    super.key,
  });

  final Song song;
  final WaveAudioHandler handler;
  final VoidCallback onOpen;

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  double _dx = 0;
  double _dy = 0;

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final handler = widget.handler;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) => Transform.translate(
        offset: Offset(0, 70 * (1 - value)),
        child: Opacity(opacity: value, child: child),
      ),
      child: GestureDetector(
        onTap: widget.onOpen,
        onPanStart: (_) {
          _dx = 0;
          _dy = 0;
        },
        onPanUpdate: (d) {
          _dx += d.delta.dx;
          _dy += d.delta.dy;
        },
        onPanEnd: (_) {
          if (_dy < -60) {
            widget.onOpen();
          } else if (_dx < -90) {
            unawaited(handler.step(1));
          } else if (_dx > 90) {
            unawaited(handler.step(-1));
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          decoration: const BoxDecoration(
            color: kTeal,
            borderRadius: BorderRadius.vertical(top: Radius.circular(42)),
          ),
          child: Row(
            children: [
              Hero(
                tag: 'artwork',
                child: ClipOval(
                  child: Artwork(url: song.thumbnail, size: 60, radius: 30),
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
                        fontSize: 18,
                      ),
                    ),
                    Text(
                      handler.lastError ?? song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFB9CBD3),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () => unawaited(handler.step(-1)),
                icon: const Icon(
                  Icons.skip_previous,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () => unawaited(handler.toggle()),
                icon: Icon(
                  handler.loading
                      ? Icons.hourglass_empty
                      : handler.isPlaying
                          ? Icons.pause
                          : Icons.play_arrow,
                  color: Colors.white,
                  size: 34,
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: () => unawaited(handler.step(1)),
                icon: const Icon(
                  Icons.skip_next,
                  color: Colors.white,
                  size: 30,
                ),
              ),
              IconButton(
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: widget.onOpen,
                icon: const Icon(
                  Icons.queue_music,
                  color: Colors.white,
                  size: 27,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
