import 'package:flutter/material.dart';

import '../models/song.dart';
import 'artwork.dart';
import 'theme.dart';

/// One song row in the home list: rounded artwork, title, artist,
/// overflow menu (play / favorite toggle) and a divider under the text.
///
/// The currently playing row ([isCurrent]) is tinted blue, Samsung
/// Music style. No entrance animation: rows must not re-animate while
/// scrolling.
class SongRow extends StatelessWidget {
  const SongRow({
    required this.song,
    required this.isCurrent,
    required this.isFav,
    required this.onTap,
    required this.onFav,
    super.key,
  });

  final Song song;
  final bool isCurrent;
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
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Artwork(url: song.thumbnail, size: 68, radius: 15),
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
                            fontSize: 21,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: artistColor, fontSize: 16),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(
                      Icons.more_vert,
                      color: Color(0xFFC9C9D1),
                      size: 24,
                    ),
                    color: const Color(0xFF232328),
                    onSelected: (v) {
                      if (v == 'fav') onFav();
                      if (v == 'play') onTap();
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem<String>(
                        value: 'play',
                        child: Text(
                          'پخش',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'fav',
                        child: Text(
                          isFav
                              ? 'حذف از علاقه‌مندی‌ها'
                              : 'افزودن به علاقه‌مندی‌ها',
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
          padding: EdgeInsets.only(left: 86, right: 12),
          child: Divider(height: 1, color: Color(0xFF2E2E34)),
        ),
      ],
    );
  }
}
