import 'dart:async';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/player_service.dart';

enum _CariPhase { idle, greeting, songs, transition }

class CariPlaybackService extends ChangeNotifier {
  CariPlaybackService._() {
    _voicePlayer.onPlayerComplete.listen((_) => _onVoiceComplete());
  }

  static final instance = CariPlaybackService._();

  static const _greetings = [
    'cari_saludo_01.mp3',
    'cari_saludo_02.mp3',
    'cari_saludo_03.mp3',
    'cari_saludo_04.mp3',
    'cari_saludo_05.mp3',
    'cari_saludo_06.mp3',
    'cari_saludo_07.mp3',
    'cari_saludo_08.mp3',
    'cari_saludo_09.mp3',
    'cari_saludo_10.mp3',
  ];
  static const _transitions = [
    'cari_transicion_01.mp3',
    'cari_transicion_02.mp3',
    'cari_transicion_03.mp3',
    'cari_transicion_04.mp3',
    'cari_transicion_05.mp3',
    'cari_transicion_06.mp3',
    'cari_transicion_07.mp3',
    'cari_transicion_08.mp3',
    'cari_transicion_09.mp3',
    'cari_transicion_10.mp3',
    'cari_transicion_11.mp3',
    'cari_transicion_12.mp3',
    'cari_transicion_13.mp3',
    'cari_transicion_14.mp3',
    'cari_transicion_15.mp3',
    'cari_transicion_16.mp3',
    'cari_transicion_17.mp3',
    'cari_transicion_18.mp3',
    'cari_transicion_19.mp3',
    'cari_transicion_20.mp3',
    'cari_transicion_21.mp3',
    'cari_transicion_22.mp3',
    'cari_transicion_23.mp3',
    'cari_transicion_24.mp3',
    'cari_transicion_25.mp3',
  ];
  final ap.AudioPlayer _voicePlayer = ap.AudioPlayer();
  final Random _random = Random();

  bool _isActive = false;
  bool _isSpeaking = false;
  bool _voicePaused = false;
  final bool _shuffle = true;
  bool _repeatCurrent = false;
  String? _currentVoiceFile;
  _CariPhase _phase = _CariPhase.idle;
  int _voiceGeneration = 0;
  int _cycleGeneration = 0;
  int _songsAdvanced = 0;
  int _cycleIndex = 0;
  bool _advancePending = false;
  List<LocalTrack> _cycleTracks = [];
  int? _lastGreetingIndex;
  int? _lastTransitionIndex;
  Future<Set<String>>? _voiceAssetPathsLoad;

  bool get isActive => _isActive;
  bool get isSpeaking => _isSpeaking;
  bool get isPlayingSongs =>
      _isActive && _phase == _CariPhase.songs && _cycleTracks.isNotEmpty;
  bool get isPlaying => _isSpeaking
      ? !_voicePaused
      : currentTrack == null
      ? false
      : PlayerService.instance.isPlaying;

  String get djName => 'Cari';
  bool get shuffle => _shuffle;
  bool get repeatCurrent => _repeatCurrent;
  LocalTrack? get currentTrack =>
      isPlayingSongs ? PlayerService.instance.currentTrack : null;
  List<LocalTrack> get queue => List.unmodifiable(_cycleTracks);
  int get currentQueueIndex => _cycleIndex;

  Future<void> activate() async {
    if (_isActive) return;
    _isActive = true;
    _phase = _CariPhase.greeting;
    _isSpeaking = false;
    _voicePaused = false;
    _cycleGeneration++;
    _cycleTracks = [];
    _cycleIndex = 0;
    _songsAdvanced = 0;
    _advancePending = false;
    final greetingGeneration = ++_voiceGeneration;
    notifyListeners();

    await PlayerService.instance.pauseForCariVoice();
    if (!_isActive || greetingGeneration != _voiceGeneration) return;
    unawaited(
      LocalMusicService.instance.scan().catchError((_) => <LocalTrack>[]),
    );
    final availableGreetings = await _availableVoiceIndexes(_greetings);
    if (!_isActive || greetingGeneration != _voiceGeneration) return;
    if (availableGreetings.isEmpty) {
      await _continueAfterVoice(_CariPhase.greeting);
      return;
    }
    final greetingIndex = _randomIndexFrom(
      availableGreetings,
      _lastGreetingIndex,
    );
    _lastGreetingIndex = greetingIndex;
    await _playVoice(_greetings[greetingIndex], _CariPhase.greeting);
  }

  Future<void> togglePlayback() async {
    if (!_isActive) {
      await activate();
      return;
    }
    if (_isSpeaking) {
      _voicePaused = true;
      _isSpeaking = false;
      await _voicePlayer.pause();
    } else if (_voicePaused) {
      _voicePaused = false;
      _isSpeaking = true;
      await _voicePlayer.resume();
    } else if (currentTrack != null) {
      PlayerService.instance.togglePlayPause();
    }
    notifyListeners();
  }

  Future<void> next() async {
    if (!_isActive) return;
    if (_isSpeaking ||
        _voicePaused ||
        _phase == _CariPhase.greeting ||
        _phase == _CariPhase.transition) {
      final phase = _phase;
      _voiceGeneration++;
      _isSpeaking = false;
      _voicePaused = false;
      await _voicePlayer.stop();
      await _continueAfterVoice(phase);
      return;
    }
    final player = PlayerService.instance;
    if (_cycleTracks.isNotEmpty && player.queue.isNotEmpty) {
      player.next(fromCari: true);
      return;
    }
    await _startNewCycle();
  }

  Future<void> previous() async {
    if (!_isActive) return;
    if (_phase == _CariPhase.greeting || _phase == _CariPhase.transition) {
      if ((_isSpeaking || _voicePaused) && _currentVoiceFile != null) {
        await _playVoice(_currentVoiceFile!, _phase);
      }
      return;
    }
    if (_cycleTracks.isEmpty) return;
    _cycleIndex = (_cycleIndex - 1 + _cycleTracks.length) % _cycleTracks.length;
    PlayerService.instance.playCariTrack(
      _cycleTracks,
      _cycleTracks[_cycleIndex],
      cycleIndex: _cycleIndex,
    );
    notifyListeners();
  }

  void toggleRepeat() {
    _repeatCurrent = !_repeatCurrent;
    notifyListeners();
  }

  Future<void> deactivate() async {
    if (!_isActive) return;
    _voiceGeneration++;
    _cycleGeneration++;
    _isActive = false;
    _phase = _CariPhase.idle;
    _isSpeaking = false;
    _voicePaused = false;
    _cycleTracks = [];
    _cycleIndex = 0;
    _songsAdvanced = 0;
    _advancePending = false;
    try {
      await _voicePlayer.stop();
    } catch (_) {}
    notifyListeners();
  }

  void handleSongCompleted(LocalTrack? track) {
    _reportTrackAdvance(track);
  }

  void handleManualSkip(LocalTrack? track) {
    _reportTrackAdvance(track);
  }

  void _reportTrackAdvance(LocalTrack? track) {
    if (!_isActive || track == null || !isPlayingSongs) return;
    _advancePending = true;
  }

  Future<void> advanceAfterTrack(LocalTrack? referenceTrack) async {
    if (!_isActive || !_advancePending) return;
    _advancePending = false;
    if (_isSpeaking || _voicePaused) return;
    if (_cycleTracks.isEmpty) {
      await _startNewCycle();
      return;
    }
    if (referenceTrack != null &&
        trackPathKey(referenceTrack.path) !=
            trackPathKey(_cycleTracks[_cycleIndex].path)) {
      return;
    }
    _songsAdvanced++;
    if (_songsAdvanced >= 5) {
      await _playRandomTransition();
      return;
    }
    _cycleIndex = (_cycleIndex + 1) % _cycleTracks.length;
    PlayerService.instance.playCariTrack(
      _cycleTracks,
      _cycleTracks[_cycleIndex],
      cycleIndex: _cycleIndex,
    );
    notifyListeners();
  }

  Future<void> _playVoice(String file, _CariPhase phase) async {
    final generation = ++_voiceGeneration;
    _phase = phase;
    _currentVoiceFile = file;
    _isSpeaking = true;
    _voicePaused = false;
    notifyListeners();
    if (!_isActive || generation != _voiceGeneration) return;
    try {
      await PlayerService.instance.pauseForCariVoice();
      if (!_isActive || generation != _voiceGeneration) return;
      await _voicePlayer.stop();
      if (!_isActive || generation != _voiceGeneration) return;
      await _voicePlayer.play(
        ap.AssetSource('cari_voice/$file'),
        ctx: ap.AudioContextConfig(
          focus: ap.AudioContextConfigFocus.mixWithOthers,
        ).build(),
      );
    } catch (_) {
      if (generation == _voiceGeneration) {
        _isSpeaking = false;
        _voicePaused = false;
        unawaited(_continueAfterVoice(phase));
      }
    }
    if (generation == _voiceGeneration) notifyListeners();
  }

  void _onVoiceComplete() {
    if (!_isActive || _voicePaused || !_isSpeaking) return;
    final phase = _phase;
    _isSpeaking = false;
    notifyListeners();
    if (_repeatCurrent && _currentVoiceFile != null) {
      unawaited(_playVoice(_currentVoiceFile!, phase));
    } else {
      unawaited(_continueAfterVoice(phase));
    }
  }

  Future<void> _continueAfterVoice(_CariPhase phase) async {
    if (!_isActive) return;
    if (phase != _CariPhase.greeting && phase != _CariPhase.transition) return;
    _cycleTracks = [];
    _cycleIndex = 0;
    _songsAdvanced = 0;
    _advancePending = false;
    _phase = _CariPhase.songs;
    notifyListeners();
    await _startNewCycle();
  }

  Future<void> _startNewCycle() async {
    if (!_isActive || _isSpeaking || _voicePaused) return;
    final generation = ++_cycleGeneration;
    final tracks = await _libraryTracks();
    if (!_isActive || generation != _cycleGeneration) return;
    _cycleTracks = _createCycle(tracks);
    _cycleIndex = 0;
    _songsAdvanced = 0;
    _advancePending = false;
    if (_cycleTracks.isEmpty) {
      notifyListeners();
      return;
    }
    _phase = _CariPhase.songs;
    notifyListeners();
    PlayerService.instance.playCariTrack(
      _cycleTracks,
      _cycleTracks.first,
      cycleIndex: 0,
    );
  }

  List<LocalTrack> _createCycle(List<LocalTrack> tracks) {
    final available = uniqueTracksByPath(
      tracks.where((track) => isLocalTrackPath(track.path)).toList(),
    );
    if (available.isEmpty) return [];
    available.shuffle(_random);
    final cycle = available.take(5).toList();
    while (cycle.length < 5) {
      cycle.add(available[_random.nextInt(available.length)]);
    }
    return cycle;
  }

  Future<List<LocalTrack>> _libraryTracks() async {
    var tracks = uniqueTracksByPath(
      LocalMusicService.instance.libraryTracks.value
          .where((track) => isLocalTrackPath(track.path))
          .toList(),
    );
    if (tracks.isEmpty) {
      try {
        tracks = uniqueTracksByPath(
          (await LocalMusicService.instance.scan())
              .where((track) => isLocalTrackPath(track.path))
              .toList(),
        );
      } catch (_) {}
    }
    return tracks;
  }

  Future<List<int>> _availableVoiceIndexes(List<String> files) async {
    final assetPaths = await (_voiceAssetPathsLoad ??= _loadVoiceAssetPaths());
    return [
      for (var index = 0; index < files.length; index++)
        if (assetPaths.contains('assets/cari_voice/${files[index]}')) index,
    ];
  }

  Future<Set<String>> _loadVoiceAssetPaths() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      return manifest.listAssets().toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _playRandomTransition() async {
    final generation = ++_voiceGeneration;
    _phase = _CariPhase.transition;
    notifyListeners();
    final availableTransitions = await _availableVoiceIndexes(_transitions);
    if (!_isActive || generation != _voiceGeneration) return;
    if (availableTransitions.isEmpty) {
      await _continueAfterVoice(_CariPhase.transition);
      return;
    }
    final transitionIndex = _randomIndexFrom(
      availableTransitions,
      _lastTransitionIndex,
    );
    _lastTransitionIndex = transitionIndex;
    await _playVoice(_transitions[transitionIndex], _CariPhase.transition);
  }

  int _randomIndexFrom(List<int> indexes, int? previous) {
    final candidates = indexes.length > 1
        ? indexes.where((index) => index != previous).toList()
        : indexes;
    return candidates[_random.nextInt(candidates.length)];
  }
}
