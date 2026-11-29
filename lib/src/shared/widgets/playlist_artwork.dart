import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:xora/xora.dart';

class PlaylistArtwork extends StatelessWidget {
  const PlaylistArtwork({
    super.key,
    this.path,
    this.data,
    required this.backgroundColor,
    this.iconSize = 40,
  });

  final String? path;
  final String? data;
  final Color backgroundColor;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: backgroundColor,
      child: Center(
        child: XoraIcon(
          XoraIcons.queueMusic,
          size: iconSize,
          color: Colors.white,
        ),
      ),
    );

    if (data != null && data!.isNotEmpty) {
      try {
        return Image.memory(
          base64Decode(data!),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        );
      } on FormatException {
        return fallback;
      }
    }
    if (path != null && path!.isNotEmpty) {
      return XoraArtwork(
        path: path,
        width: double.infinity,
        height: double.infinity,
        fallback: fallback,
      );
    }
    return fallback;
  }
}
