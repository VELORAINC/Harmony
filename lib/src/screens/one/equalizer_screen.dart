import 'package:flutter/material.dart';

import 'package:harmony/src/services/playback_engine.dart';
import 'package:harmony/src/services/player_service.dart';

class EqualizerScreen extends StatelessWidget {
  const EqualizerScreen({super.key});

  static const _presets = <_EqualizerPreset>[
    _EqualizerPreset(
      'off',
      'Desactivado',
      'Sin ajustes de sonido',
      Icons.power_settings_new_rounded,
    ),
    _EqualizerPreset(
      'flat',
      'Plano',
      'Sonido equilibrado y natural',
      Icons.graphic_eq_rounded,
    ),
    _EqualizerPreset(
      'bass',
      'Graves',
      'Potencia las frecuencias bajas',
      Icons.speaker_rounded,
    ),
    _EqualizerPreset(
      'pop',
      'Pop',
      'Un perfil claro y enérgico',
      Icons.album_rounded,
    ),
    _EqualizerPreset(
      'rock',
      'Rock',
      'Más presencia y fuerza',
      Icons.equalizer_rounded,
    ),
    _EqualizerPreset(
      'vocal',
      'Voces',
      'Resalta voces y diálogos',
      Icons.mic_rounded,
    ),
    _EqualizerPreset(
      'classical',
      'Clásica',
      'Más amplitud y detalle',
      Icons.piano_rounded,
    ),
    _EqualizerPreset(
      'custom',
      'Personalizado',
      'Ajuste manual de las bandas',
      Icons.tune_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final player = PlayerService.instance;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Ecualizador')),
      body: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final selected = player.equalizerPreset;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.equalizer_rounded,
                      size: 38,
                      color: colors.onPrimaryContainer,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Tu sonido, a tu manera',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  color: colors.onPrimaryContainer,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Mueve las bandas y escucha el cambio al instante.',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onPrimaryContainer),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'BANDAS',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              if (player.supportsEqualizer && player.equalizerBands.isNotEmpty)
                _EqualizerBands(bands: player.equalizerBands)
              else
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded, color: colors.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            player.supportsEqualizer
                                ? 'Reproduce una canción para ajustar sus bandas en tiempo real.'
                                : 'Los controles de bandas están disponibles en Android.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              Text(
                'PERFILES',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: colors.primary,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              for (final preset in _presets)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _PresetTile(
                    preset: preset,
                    selected: preset.id == selected,
                    enabled: player.supportsEqualizer,
                    onTap: () => player.setEqualizerPreset(preset.id),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.preset,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final _EqualizerPreset preset;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      color: selected ? colors.secondaryContainer : null,
      child: ListTile(
        enabled: enabled,
        onTap: enabled ? onTap : null,
        leading: Icon(preset.icon, color: selected ? colors.primary : null),
        title: Text(preset.name),
        subtitle: Text(preset.description),
        trailing: selected
            ? Icon(Icons.check_circle_rounded, color: colors.primary)
            : null,
      ),
    );
  }
}

class _EqualizerBands extends StatelessWidget {
  const _EqualizerBands({required this.bands});

  final List<EqualizerBandInfo> bands;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: bands.length * 64.0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final band in bands)
                Expanded(child: _EqualizerBandSlider(band: band)),
            ],
          ),
        ),
      ),
    );
  }
}

class _EqualizerBandSlider extends StatelessWidget {
  const _EqualizerBandSlider({required this.band});

  final EqualizerBandInfo band;

  @override
  Widget build(BuildContext context) {
    final player = PlayerService.instance;
    final divisions = (band.maxDecibels - band.minDecibels)
        .round()
        .clamp(1, 60)
        .toInt();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${band.gain >= 0 ? '+' : ''}${band.gain.toStringAsFixed(1)} dB',
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 176,
            child: RotatedBox(
              quarterTurns: 3,
              child: SizedBox(
                width: 176,
                child: Slider(
                  min: band.minDecibels,
                  max: band.maxDecibels,
                  divisions: divisions,
                  value: band.gain
                      .clamp(band.minDecibels, band.maxDecibels)
                      .toDouble(),
                  onChanged: (gain) =>
                      player.setEqualizerBandGain(band.index, gain),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _frequencyLabel(band.centerFrequency),
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  String _frequencyLabel(double frequency) => frequency >= 1000
      ? '${(frequency / 1000).toStringAsFixed(frequency >= 10000 ? 0 : 1)} kHz'
      : '${frequency.round()} Hz';
}

class _EqualizerPreset {
  const _EqualizerPreset(this.id, this.name, this.description, this.icon);

  final String id;
  final String name;
  final String description;
  final IconData icon;
}
