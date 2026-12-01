import 'package:flutter/material.dart';
import 'package:xora/xora.dart';

import 'package:harmony/src/services/harmony_settings_store.dart';

class ContentSettingsScreen extends StatelessWidget {
  const ContentSettingsScreen({super.key});

  Widget _section(BuildContext context, String title, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.only(bottom: XoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: XoraSpacing.sm),
            child: Text(
              title,
              style: XoraTypography.subtitle.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          XoraCard(child: Column(children: tiles)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = HarmonySettingsStore.instance;
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => Scaffold(
        body: Column(
          children: [
            const XoraBackTopBar(title: 'Contenido'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(XoraSpacing.lg),
                children: [
                  _section(context, 'Barra de navegación', [
                    SwitchListTile(
                      secondary: const Icon(Icons.add_circle_outline),
                      title: const Text('Botón Crear'),
                      value: settings.showCreateButton,
                      onChanged: (value) {
                        settings.setShowCreateButton(value);
                      },
                    ),
                  ]),
                  _section(context, 'Canvas', [
                    SwitchListTile(
                      secondary: const Icon(Icons.motion_photos_on_outlined),
                      title: const Text('Carátulas con movimiento'),
                      value: settings.movingArtwork,
                      onChanged: (value) {
                        settings.setMovingArtwork(value);
                      },
                    ),
                  ]),
                  _section(context, 'Reproducción', [
                    SwitchListTile(
                      secondary: const Icon(Icons.graphic_eq),
                      title: const Text('Reproducción sin pausa'),
                      value: settings.gaplessPlayback,
                      onChanged: (value) {
                        settings.setGaplessPlayback(value);
                      },
                    ),
                    SwitchListTile(
                      secondary: const Icon(Icons.play_circle_outline),
                      title: const Text('Autoplay'),
                      value: settings.autoplay,
                      onChanged: (value) {
                        settings.setAutoplay(value);
                      },
                    ),
                    SwitchListTile(
                      secondary: const Icon(Icons.volume_up_outlined),
                      title: const Text('Normalizar volumen'),
                      value: settings.normalizeVolume,
                      onChanged: (value) {
                        settings.setNormalizeVolume(value);
                      },
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
