import 'package:flutter/material.dart';
import 'package:xora/xora.dart';

class HarmonyAssetCover extends StatelessWidget {
  const HarmonyAssetCover({
    super.key,
    required this.path,
    required this.backgroundColor,
  });

  final String path;
  final Color backgroundColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Image.asset(
        path,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => ColoredBox(
          color: backgroundColor,
          child: const Center(
            child: XoraIcon(
              XoraIcons.queueMusic,
              size: 40,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}
