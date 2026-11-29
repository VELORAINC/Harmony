import 'package:flutter/material.dart';

Future<Color> coverBackgroundColor(ImageProvider<Object> provider) async {
  final color = (await ColorScheme.fromImageProvider(provider: provider))
      .primary;
  final hsl = HSLColor.fromColor(color);
  return hsl
      .withLightness(0.18)
      .withSaturation(hsl.saturation.clamp(0.25, 0.85).toDouble())
      .toColor();
}
