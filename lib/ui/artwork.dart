import 'package:flutter/material.dart';

import 'theme.dart';

/// Square song artwork with rounded corners, as in the v10 UI.
///
/// Falls back to a music-note icon on the accent color when [url] is
/// empty or the image fails to load.
class Artwork extends StatelessWidget {
  const Artwork({
    required this.url,
    required this.size,
    required this.radius,
    super.key,
  });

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
                // Decode at display size, not full resolution (rows
                // show this at 60-68dp).
                cacheWidth:
                    (size * MediaQuery.devicePixelRatioOf(context)).round(),
                errorBuilder: (_, __, ___) =>
                    const Icon(Icons.music_note, color: Colors.white),
              ),
      ),
    );
  }
}
