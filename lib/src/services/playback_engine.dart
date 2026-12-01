import 'dart:async';

import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;

abstract class PlaybackEngine {
  factory PlaybackEngine({required VoidCallback onComplete}) => _isAndroid
      ? _JustAudioEngine(onComplete: onComplete)
      : _AudioPlayersEngine(onComplete: onComplete);

  Future<void> prepare(String path, {required double volume});
  Future<void> play();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> setSpeed(double speed);
  Future<Duration?> getPosition();
  Future<Duration?> getDuration();
  Future<void> setEqualizer(String preset, {List<double>? gains});
  Future<List<EqualizerBandInfo>> getEqualizerBands();
  Future<void> dispose();
  bool get supportsEqualizer;
}

typedef VoidCallback = void Function();

const _equalizerBandFrequencies = [60.0, 250.0, 500.0, 1000.0, 4000.0, 14000.0];

class EqualizerBandInfo {
  const EqualizerBandInfo({
    required this.index,
    required this.centerFrequency,
    required this.minDecibels,
    required this.maxDecibels,
    required this.gain,
  });

  static const defaultBands = [
    EqualizerBandInfo(
      index: 0,
      centerFrequency: 60,
      minDecibels: -15,
      maxDecibels: 15,
      gain: 0,
    ),
    EqualizerBandInfo(
      index: 1,
      centerFrequency: 250,
      minDecibels: -15,
      maxDecibels: 15,
      gain: 0,
    ),
    EqualizerBandInfo(
      index: 2,
      centerFrequency: 500,
      minDecibels: -15,
      maxDecibels: 15,
      gain: 0,
    ),
    EqualizerBandInfo(
      index: 3,
      centerFrequency: 1000,
      minDecibels: -15,
      maxDecibels: 15,
      gain: 0,
    ),
    EqualizerBandInfo(
      index: 4,
      centerFrequency: 4000,
      minDecibels: -15,
      maxDecibels: 15,
      gain: 0,
    ),
    EqualizerBandInfo(
      index: 5,
      centerFrequency: 14000,
      minDecibels: -15,
      maxDecibels: 15,
      gain: 0,
    ),
  ];

  final int index;
  final double centerFrequency;
  final double minDecibels;
  final double maxDecibels;
  final double gain;

  EqualizerBandInfo copyWith({double? gain}) => EqualizerBandInfo(
    index: index,
    centerFrequency: centerFrequency,
    minDecibels: minDecibels,
    maxDecibels: maxDecibels,
    gain: gain ?? this.gain,
  );
}

bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

class _AudioPlayersEngine implements PlaybackEngine {
  _AudioPlayersEngine({required VoidCallback onComplete})
    : _player = ap.AudioPlayer() {
    _player.onPlayerComplete.listen((_) => onComplete());
  }

  final ap.AudioPlayer _player;

  @override
  bool get supportsEqualizer => false;

  @override
  Future<void> prepare(String path, {required double volume}) async {
    await _player.stop();
    await _player.setSource(ap.DeviceFileSource(path));
    await _player.setVolume(volume);
  }

  @override
  Future<void> play() => _player.resume();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setSpeed(double speed) => _player.setPlaybackRate(speed);

  @override
  Future<Duration?> getPosition() => _player.getCurrentPosition();

  @override
  Future<Duration?> getDuration() => _player.getDuration();

  @override
  Future<void> setEqualizer(String preset, {List<double>? gains}) async {}

  @override
  Future<List<EqualizerBandInfo>> getEqualizerBands() async => const [];

  @override
  Future<void> dispose() => _player.dispose();
}

class _JustAudioEngine implements PlaybackEngine {
  _JustAudioEngine({required VoidCallback onComplete}) {
    _equalizer = ja.AndroidEqualizer();
    _player = ja.AudioPlayer(
      audioPipeline: ja.AudioPipeline(androidAudioEffects: [_equalizer]),
    );
    _player.processingStateStream.listen((state) {
      if (state == ja.ProcessingState.completed) onComplete();
    });
  }

  late final ja.AndroidEqualizer _equalizer;
  late final ja.AudioPlayer _player;
  String _preset = 'off';
  List<double> _customGains = List.filled(_equalizerBandFrequencies.length, 0);
  ja.AndroidEqualizerParameters? _parameters;

  @override
  bool get supportsEqualizer => true;

  @override
  Future<void> prepare(String path, {required double volume}) async {
    await _player.stop();
    await _player.setAudioSource(ja.AudioSource.uri(Uri.file(path)));
    await _player.setVolume(volume);
    await _applyEqualizer();
  }

  @override
  Future<void> play() async {
    unawaited(_player.play());
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<Duration?> getPosition() async => _player.position;

  @override
  Future<Duration?> getDuration() async => _player.duration;

  @override
  Future<void> setEqualizer(String preset, {List<double>? gains}) async {
    _preset = preset;
    if (gains != null) _customGains = _normalizeCustomGains(gains);
    await _applyEqualizer();
  }

  @override
  Future<List<EqualizerBandInfo>> getEqualizerBands() async {
    if (_parameters == null && _player.audioSource != null) {
      _parameters = await _equalizer.parameters;
    }
    final parameters = _parameters;
    return List.generate(_equalizerBandFrequencies.length, (index) {
      final frequency = _equalizerBandFrequencies[index];
      return EqualizerBandInfo(
        index: index,
        centerFrequency: frequency,
        minDecibels: parameters?.minDecibels ?? -15,
        maxDecibels: parameters?.maxDecibels ?? 15,
        gain: _preset == 'custom'
            ? _customGains[index]
            : _gainForFrequency(_preset, frequency),
      );
    }, growable: false);
  }

  List<double> _normalizeCustomGains(List<double> gains) {
    if (gains.length == _equalizerBandFrequencies.length) {
      return List.unmodifiable(gains);
    }
    if (gains.isEmpty) {
      return List.filled(_equalizerBandFrequencies.length, 0);
    }
    return List.unmodifiable(
      List.generate(_equalizerBandFrequencies.length, (index) {
        final position =
            index * (gains.length - 1) / (_equalizerBandFrequencies.length - 1);
        final lowerIndex = position.floor();
        final upperIndex = position.ceil();
        final progress = position - lowerIndex;
        return gains[lowerIndex] +
            (gains[upperIndex] - gains[lowerIndex]) * progress;
      }),
    );
  }

  Future<void> _applyEqualizer() async {
    if (_player.audioSource == null) return;
    final parameters = _parameters ??= await _equalizer.parameters;
    if (_preset == 'off') {
      await _equalizer.setEnabled(false);
      return;
    }
    for (var index = 0; index < parameters.bands.length; index++) {
      final band = parameters.bands[index];
      final gain = _gainForFrequency(_preset, band.centerFrequency);
      await band.setGain(
        gain.clamp(parameters.minDecibels, parameters.maxDecibels).toDouble(),
      );
    }
    await _equalizer.setEnabled(true);
  }

  double _gainForFrequency(String preset, double frequency) {
    final points = switch (preset) {
      'bass' => const [
        (60.0, 5.0),
        (250.0, 3.0),
        (500.0, 2.0),
        (1000.0, 0.0),
        (4000.0, -1.0),
        (14000.0, 0.0),
      ],
      'pop' => const [
        (60.0, -1.0),
        (250.0, 2.0),
        (500.0, 3.0),
        (1000.0, 3.0),
        (4000.0, 2.0),
        (14000.0, -1.0),
      ],
      'rock' => const [
        (60.0, 4.0),
        (250.0, 2.0),
        (500.0, 1.0),
        (1000.0, -1.0),
        (4000.0, 3.0),
        (14000.0, 4.0),
      ],
      'vocal' => const [
        (60.0, -3.0),
        (250.0, -1.0),
        (500.0, 0.0),
        (1000.0, 2.0),
        (4000.0, 4.0),
        (14000.0, 2.0),
      ],
      'classical' => const [
        (60.0, 3.0),
        (250.0, 1.0),
        (500.0, 1.0),
        (1000.0, 0.0),
        (4000.0, 2.0),
        (14000.0, 3.0),
      ],
      'custom' => [
        for (var index = 0; index < _equalizerBandFrequencies.length; index++)
          (_equalizerBandFrequencies[index], _customGains[index]),
      ],
      _ => const [
        (60.0, 0.0),
        (250.0, 0.0),
        (500.0, 0.0),
        (1000.0, 0.0),
        (4000.0, 0.0),
        (14000.0, 0.0),
      ],
    };
    for (var index = 0; index < points.length - 1; index++) {
      final start = points[index];
      final end = points[index + 1];
      if (frequency <= end.$1) {
        final progress = ((frequency - start.$1) / (end.$1 - start.$1))
            .clamp(0.0, 1.0)
            .toDouble();
        return start.$2 + (end.$2 - start.$2) * progress;
      }
    }
    return points.last.$2;
  }

  @override
  Future<void> dispose() => _player.dispose();
}
