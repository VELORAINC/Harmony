import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/cari_playback_service.dart';
import 'package:harmony/src/services/harmony_audio_handler.dart';
import 'package:harmony/src/services/playback_engine.dart';
import 'package:harmony/src/services/playback_queue.dart';
import 'package:harmony/src/services/recent_tracks_service.dart';

class PlayerService extends ChangeNotifier {
  PlayerService._() {
    unawaited(_loadPreferences());
  }

  void handleComplete() {
    if (_isCrossfading) return;
    final cari = CariPlaybackService.instance;
    final completedTrack = currentTrack;
    if (cari.isActive) {
      _isPlaying = false;
      _position = Duration.zero;
      cari.handleSongCompleted(completedTrack);
      _publishMediaSession();
      notifyListeners();
      unawaited(cari.advanceAfterTrack(completedTrack));
      return;
    }
    if (_queue.isEmpty) {
      _isPlaying = false;
      _publishMediaSession();
      notifyListeners();
      return;
    }
    if (_repeatRemaining > 0) {
      _repeatRemaining--;
      _playCurrent(resetRepeat: false, fromCari: cari.isActive);
      return;
    }
    if (_queue.length <= 1) {
      _isPlaying = false;
      _position = Duration.zero;
      _publishMediaSession();
      notifyListeners();
      return;
    }
    _index = _nextTrackIndex();
    _playCurrent(fromCari: cari.isActive);
  }

  static final instance = PlayerService._();

  late PlaybackEngine _primary = PlaybackEngine(
    onComplete: _handleEngineComplete,
  );
  late PlaybackEngine _secondary = PlaybackEngine(
    onComplete: _handleEngineComplete,
  );
  Timer? _pollTimer;
  Timer? _crossfadeTimer;
  Future<void>? _crossfadeTick;
  Timer? _sleepTimer;
  Timer? _equalizerSaveTimer;
  Duration? _pollingInterval;

  List<LocalTrack> _queue = [];
  int _index = 0;
  String? _forcedNextTrackPath;
  bool _isPlaying = false;
  int _shuffleMode = 0; // 0 off, 1 shuffle
  int _repeatCount = 0; // 0 off, 1, 2
  int _repeatRemaining = 0;
  int _crossfadeSeconds = 0;
  double _playbackSpeed = 1;
  String _equalizerPreset = 'off';
  List<double>? _equalizerGains;
  List<EqualizerBandInfo> _equalizerBands = EqualizerBandInfo.defaultBands;
  DateTime? _sleepTimerEndsAt;
  bool _isCrossfading = false;
  bool _isPreparingNext = false;
  bool _isPolling = false;
  int? _preparedNextIndex;
  int? _plannedNextIndex;
  int? _crossfadeTargetIndex;
  int _playGeneration = 0;
  int _preparationGeneration = 0;
  static const _crossfadePreference = 'crossfade_seconds';
  static const _speedPreference = 'playback_speed';
  static const _equalizerPreference = 'equalizer_preset';
  static const _equalizerGainsPreference = 'equalizer_gains';
  String _currentPlaylistName = 'Harmony';
  Color? _currentPlaylistColor;
  HarmonyAudioHandler? _audioHandler;
  int get shuffleMode => _shuffleMode;
  bool get shuffle => _shuffleMode != 0;
  int get repeatCount => _repeatCount;
  int get crossfadeSeconds => _crossfadeSeconds;
  double get playbackSpeed => _playbackSpeed;
  String get equalizerPreset => _equalizerPreset;
  bool get supportsEqualizer => _primary.supportsEqualizer;
  List<EqualizerBandInfo> get equalizerBands =>
      List.unmodifiable(_equalizerBands);
  Duration? get sleepTimerRemaining {
    final endsAt = _sleepTimerEndsAt;
    if (endsAt == null) return null;
    final remaining = endsAt.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  List<LocalTrack> get queue => List.unmodifiable(_queue);
  int get currentIndex => _index;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  Duration get position => _position;
  Duration get duration => _duration;

  LocalTrack? get currentTrack =>
      _queue.isEmpty ? null : _queue[_index.clamp(0, _queue.length - 1)];
  double get contentBottomPadding => currentTrack == null ? 110 : 150;
  bool get isPlaying => _isPlaying;
  String get currentPlaylistName => _currentPlaylistName;
  Color? get currentPlaylistColor => _currentPlaylistColor;

  void replaceTrackPaths(Map<String, LocalTrack> replacements) {
    if (replacements.isEmpty) return;
    var changed = false;
    _queue = _queue.map((track) {
      final replacement = replacements[trackPathKey(track.path)];
      if (replacement == null) return track;
      changed = true;
      return replacement;
    }).toList();
    final forcedNextTrack = _forcedNextTrackPath;
    if (forcedNextTrack != null) {
      _forcedNextTrackPath =
          replacements[trackPathKey(forcedNextTrack)]?.path ?? forcedNextTrack;
    }
    if (!changed) return;
    _invalidatePreparedTrack();
    RecentTracksService.instance.replaceTrackPaths(replacements);
    _publishMediaSession(updateMedia: true);
    notifyListeners();
  }

  Future<void> _loadPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    _crossfadeSeconds = preferences.getInt(_crossfadePreference) ?? 0;
    _playbackSpeed = preferences.getDouble(_speedPreference) ?? 1;
    _equalizerPreset = preferences.getString(_equalizerPreference) ?? 'off';
    _equalizerGains = preferences
        .getStringList(_equalizerGainsPreference)
        ?.map(double.tryParse)
        .whereType<double>()
        .toList();
    await Future.wait([
      _primary.setSpeed(_playbackSpeed),
      _secondary.setSpeed(_playbackSpeed),
      _primary.setEqualizer(_equalizerPreset, gains: _equalizerGains),
      _secondary.setEqualizer(_equalizerPreset, gains: _equalizerGains),
    ]);
    _equalizerBands = await _primary.getEqualizerBands();
    notifyListeners();
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    final previousSeconds = _crossfadeSeconds;
    _crossfadeSeconds = seconds.clamp(0, 12).toInt();
    if (_crossfadeSeconds != previousSeconds &&
        (_isCrossfading ||
            (_crossfadeSeconds == 0 &&
                (_crossfadeTimer != null ||
                    _preparedNextIndex != null ||
                    _isPreparingNext)))) {
      await _cancelCrossfade();
    }
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt(_crossfadePreference, _crossfadeSeconds);
    notifyListeners();
    if (_isPlaying) _startPolling();
    if (_crossfadeSeconds > 0 && _isPlaying) {
      unawaited(_maybeCrossfade());
    }
  }

  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed.clamp(0.5, 2.0).toDouble();
    await Future.wait([
      _primary.setSpeed(_playbackSpeed),
      _secondary.setSpeed(_playbackSpeed),
    ]);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setDouble(_speedPreference, _playbackSpeed);
    notifyListeners();
  }

  Future<void> setEqualizerPreset(String preset) async {
    if (!supportsEqualizer) return;
    if (preset == 'custom' && _equalizerGains == null) {
      _equalizerGains = _equalizerBands.map((band) => band.gain).toList();
    }
    _equalizerPreset = preset;
    await Future.wait([
      _primary.setEqualizer(preset, gains: _equalizerGains),
      _secondary.setEqualizer(preset, gains: _equalizerGains),
    ]);
    _equalizerBands = await _primary.getEqualizerBands();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_equalizerPreference, preset);
    notifyListeners();
  }

  Future<void> setEqualizerBandGain(int bandIndex, double gain) async {
    if (!supportsEqualizer ||
        bandIndex < 0 ||
        bandIndex >= _equalizerBands.length) {
      return;
    }
    final bands = _equalizerBands;
    final band = bands[bandIndex];
    final gains = bands.map((item) => item.gain).toList();
    gains[bandIndex] = gain
        .clamp(band.minDecibels, band.maxDecibels)
        .toDouble();
    _equalizerGains = gains;
    _equalizerPreset = 'custom';
    _equalizerBands = [
      for (var index = 0; index < bands.length; index++)
        bands[index].copyWith(gain: gains[index]),
    ];
    notifyListeners();
    await Future.wait([
      _primary.setEqualizer('custom', gains: gains),
      _secondary.setEqualizer('custom', gains: gains),
    ]);
    _equalizerSaveTimer?.cancel();
    _equalizerSaveTimer = Timer(
      const Duration(milliseconds: 250),
      _saveEqualizerPreferences,
    );
  }

  Future<void> _saveEqualizerPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_equalizerPreference, _equalizerPreset);
    await preferences.setStringList(
      _equalizerGainsPreference,
      (_equalizerGains ?? []).map((gain) => gain.toString()).toList(),
    );
  }

  void setSleepTimer(Duration? duration) {
    _sleepTimer?.cancel();
    _sleepTimerEndsAt = duration == null ? null : DateTime.now().add(duration);
    if (duration != null) {
      _sleepTimer = Timer(duration, () {
        _sleepTimerEndsAt = null;
        if (_isPlaying) togglePlay();
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void _handleEngineComplete() {
    if (!_isCrossfading) handleComplete();
  }

  void attachAudioHandler(HarmonyAudioHandler handler) {
    _audioHandler = handler;
    handler.onPlayRequested = _playFromSystem;
    handler.onPauseRequested = _pauseFromSystem;
    handler.onNextRequested = () async {
      if (CariPlaybackService.instance.isActive) {
        await CariPlaybackService.instance.next();
      } else {
        next();
      }
    };
    handler.onPreviousRequested = () async {
      if (CariPlaybackService.instance.isActive) {
        await CariPlaybackService.instance.previous();
      } else {
        previous();
      }
    };
    handler.onSeekRequested = seek;
    _publishMediaSession(updateMedia: true);
  }

  Future<void> _playFromSystem() async {
    if (CariPlaybackService.instance.isActive) {
      await CariPlaybackService.instance.togglePlayback();
      return;
    }
    if (currentTrack != null && !_isPlaying) togglePlay();
  }

  Future<void> _pauseFromSystem() async {
    if (CariPlaybackService.instance.isActive) {
      await CariPlaybackService.instance.togglePlayback();
      return;
    }
    if (_isPlaying) togglePlay();
  }

  void _publishMediaSession({bool updateMedia = false}) {
    final handler = _audioHandler;
    if (handler == null) return;
    if (_queue.isEmpty) {
      handler.mediaItem.add(null);
      return;
    }
    if (updateMedia) handler.updateMedia(_queue, _index);
    handler.updatePlaybackState(
      playing: _isPlaying,
      position: _position,
      queueIndex: _index,
    );
  }

  Future<void> _playCurrent({
    bool resetRepeat = true,
    bool fromCari = false,
    bool fastStart = false,
    Duration startPosition = Duration.zero,
    bool startPlaying = true,
  }) async {
    final generation = ++_playGeneration;
    if (!fromCari && CariPlaybackService.instance.isActive) {
      await CariPlaybackService.instance.deactivate();
    }
    if (generation != _playGeneration) return;
    if (resetRepeat) _repeatRemaining = _repeatCount;
    final track = currentTrack;
    if (track == null || !isLocalTrackPath(track.path)) return;
    if (_forcedNextTrackPath != null &&
        trackPathKey(_forcedNextTrackPath!) == trackPathKey(track.path)) {
      _forcedNextTrackPath = null;
    }
    _isPlaying = false;
    _position = startPosition;
    _duration = fastStart && track.durationMs > 0
        ? Duration(milliseconds: track.durationMs)
        : Duration.zero;
    _publishMediaSession();
    if (_isCrossfading ||
        _crossfadeTimer != null ||
        _plannedNextIndex != null ||
        _preparedNextIndex != null ||
        _isPreparingNext) {
      await _cancelCrossfade();
    }
    if (generation != _playGeneration) return;
    await _primary.prepare(track.path, volume: 1);
    if (generation != _playGeneration) return;
    if (fastStart) {
      await _primary.setSpeed(_playbackSpeed);
      if (generation != _playGeneration) return;
    } else {
      await _primary.setSpeed(_playbackSpeed);
      await _primary.setEqualizer(_equalizerPreset, gains: _equalizerGains);
      _equalizerBands = await _primary.getEqualizerBands();
      if (generation != _playGeneration) return;
    }
    if (!fastStart) {
      _duration = await _primary.getDuration() ?? Duration.zero;
      _position = startPosition > _duration ? _duration : startPosition;
    }
    if (_position > Duration.zero) await _primary.seek(_position);
    if (generation != _playGeneration) return;
    if (startPlaying) {
      await _primary.play();
      if (generation != _playGeneration) {
        final cari = CariPlaybackService.instance;
        if (cari.isActive && !cari.isPlayingSongs) await _primary.pause();
        return;
      }
      _isPlaying = true;
      _startPolling();
      RecentTracksService.instance.record(track);
    } else {
      _isPlaying = false;
      _pollTimer?.cancel();
    }
    _publishMediaSession(updateMedia: true);
    notifyListeners();
    if (fastStart) unawaited(_refreshDuration(generation));
  }

  Future<void> _refreshDuration(int generation) async {
    try {
      final duration = await _primary.getDuration();
      if (generation != _playGeneration || duration == null) return;
      _duration = duration;
      _publishMediaSession();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _cancelCrossfade() async {
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    _isCrossfading = false;
    _crossfadeTargetIndex = null;
    _preparedNextIndex = null;
    _plannedNextIndex = null;
    _preparationGeneration++;
    _isPreparingNext = false;
    final pendingTick = _crossfadeTick;
    if (pendingTick != null) await pendingTick;
    await _primary.setVolume(1);
    await _secondary.stop();
  }

  Future<void> _prepareNextTrack(int nextIndex) async {
    if (_isPreparingNext || _queue.length < 2) return;
    final generation = _preparationGeneration;
    final nextTrack = _queue[nextIndex];
    if (!isLocalTrackPath(nextTrack.path)) return;
    _isPreparingNext = true;
    try {
      await _secondary.prepare(nextTrack.path, volume: 0);
      if (generation != _preparationGeneration) {
        await _secondary.stop();
        return;
      }
      await _secondary.setSpeed(_playbackSpeed);
      await _secondary.setEqualizer(_equalizerPreset, gains: _equalizerGains);
      _preparedNextIndex = nextIndex;
    } catch (_) {
      _preparedNextIndex = null;
    } finally {
      if (generation == _preparationGeneration) _isPreparingNext = false;
    }
  }

  void _startCrossfade(int nextIndex) {
    if (!_canCrossfade || _preparedNextIndex != nextIndex) return;
    _isCrossfading = true;
    _crossfadeTargetIndex = nextIndex;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (CariPlaybackService.instance.isActive || _crossfadeSeconds == 0) {
        unawaited(_cancelCrossfade());
        return;
      }
      if (!_isPlaying || _crossfadeTick != null) return;
      _crossfadeTick = _updateCrossfadeVolumes().whenComplete(() {
        _crossfadeTick = null;
      });
    });
    unawaited(_secondary.play().catchError((Object _) => _cancelCrossfade()));
  }

  Future<void> _updateCrossfadeVolumes() async {
    if (!_isCrossfading || !_isPlaying) return;
    final nextPosition = await _secondary.getPosition();
    if (!_isCrossfading || !_isPlaying || nextPosition == null) return;
    final totalMs = max(1, _crossfadeSeconds * 1000);
    final progress = (nextPosition.inMilliseconds / totalMs)
        .clamp(0.0, 1.0)
        .toDouble();
    if (nextPosition <= Duration.zero) return;
    await Future.wait([
      _primary.setVolume(cos(progress * pi / 2)),
      _secondary.setVolume(sin(progress * pi / 2)),
    ]);
    if (_isCrossfading && progress >= 1) await _finishCrossfade();
  }

  Future<void> _finishCrossfade() async {
    if (!_isCrossfading) return;
    _crossfadeTimer?.cancel();
    _crossfadeTimer = null;
    final previous = _primary;
    final next = _secondary;
    await previous.stop();
    _primary = next;
    _secondary = previous;
    _index = _crossfadeTargetIndex ?? _index;
    _crossfadeTargetIndex = null;
    final currentTrack = this.currentTrack;
    if (currentTrack != null &&
        _forcedNextTrackPath != null &&
        trackPathKey(_forcedNextTrackPath!) ==
            trackPathKey(currentTrack.path)) {
      _forcedNextTrackPath = null;
    }
    _preparedNextIndex = null;
    _plannedNextIndex = null;
    _isCrossfading = false;
    await _primary.setVolume(1);
    _position = await _primary.getPosition() ?? Duration.zero;
    _duration = await _primary.getDuration() ?? Duration.zero;
    _repeatRemaining = _repeatCount;
    final track = currentTrack;
    if (track != null) RecentTracksService.instance.record(track);
    _publishMediaSession(updateMedia: true);
    notifyListeners();
    _ensurePollingInterval();
  }

  Future<void> _updatePlayback() async {
    if (_isPolling) return;
    _isPolling = true;
    try {
      final position = await _primary.getPosition();
      final duration = await _primary.getDuration();
      if (position != null) _position = position;
      if (duration != null) _duration = duration;
      await _maybeCrossfade();
      _ensurePollingInterval();
      _publishMediaSession();
      notifyListeners();
    } finally {
      _isPolling = false;
    }
  }

  Future<void> _maybeCrossfade() async {
    if (CariPlaybackService.instance.isActive) {
      if (_isCrossfading ||
          _crossfadeTimer != null ||
          _plannedNextIndex != null ||
          _preparedNextIndex != null ||
          _isPreparingNext) {
        await _cancelCrossfade();
      }
      return;
    }
    if (!_canCrossfade) {
      return;
    }
    final nextIndex = _plannedNextIndex ?? _nextTrackIndex();
    final remaining = _duration - _position;
    final fadeDuration = Duration(seconds: _crossfadeSeconds);
    if (_preparedNextIndex != nextIndex &&
        !_isPreparingNext &&
        remaining <= fadeDuration + const Duration(seconds: 2)) {
      _plannedNextIndex = nextIndex;
      unawaited(_prepareNextTrack(nextIndex));
    }
    if (_preparedNextIndex == nextIndex && remaining <= fadeDuration) {
      _startCrossfade(nextIndex);
    }
  }

  bool get _canCrossfade =>
      _isPlaying &&
      !_isCrossfading &&
      !CariPlaybackService.instance.isActive &&
      _crossfadeSeconds > 0 &&
      _repeatRemaining == 0 &&
      _queue.length >= 2 &&
      _duration > Duration.zero;

  int _nextTrackIndex() {
    return nextPlaybackIndex(
      _queue,
      _index,
      shuffle: _shuffleMode != 0,
      forcedNextTrackPath: _forcedNextTrackPath,
      random: Random(),
    );
  }

  void addToQueue(List<LocalTrack> tracks) {
    for (final t in tracks.where((track) => isLocalTrackPath(track.path))) {
      final exists = _queue.any(
        (q) => q.path == t.path || (q.title == t.title && q.artist == t.artist),
      );
      if (!exists) {
        _queue.add(t);
      }
    }
    notifyListeners();
  }

  Future<bool> addNext(LocalTrack track) async {
    if (!isLocalTrackPath(track.path)) return false;
    final cari = CariPlaybackService.instance;
    if (cari.isActive) await cari.deactivate();

    final queueWasEmpty = _queue.isEmpty;
    final selection = insertTrackNext(_queue, _index, track);
    _queue = selection.tracks;
    _index = selection.startIndex;
    if (queueWasEmpty) {
      _forcedNextTrackPath = null;
    } else if (selection.nextTrackPath != null) {
      _forcedNextTrackPath = selection.nextTrackPath;
    }
    _invalidatePreparedTrack();
    _publishMediaSession(updateMedia: true);
    notifyListeners();
    return true;
  }

  void moveQueueItem(int from, int to) {
    if (from < 0 || to < 0 || from >= _queue.length || to >= _queue.length) {
      return;
    }
    final item = _queue.removeAt(from);
    _queue.insert(to, item);
    if (_index == from) {
      _index = to;
    } else if (from < _index && to >= _index) {
      _index -= 1;
    } else if (from > _index && to <= _index) {
      _index += 1;
    }
    _invalidatePreparedTrack();
    notifyListeners();
  }

  void moveQueueUp(int index) {
    if (index > 0) moveQueueItem(index, index - 1);
  }

  void moveQueueDown(int index) {
    if (index < _queue.length - 1) moveQueueItem(index, index + 1);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) newIndex -= 1;
    moveQueueItem(oldIndex, newIndex);
  }

  void play(
    LocalTrack track, {
    List<LocalTrack>? queue,
    String? playlistName,
    Color? playlistColor,
  }) {
    if (!isLocalTrackPath(track.path)) return;
    if (playlistName != null) _currentPlaylistName = playlistName;
    if (playlistColor != null) _currentPlaylistColor = playlistColor;
    if (queue != null && queue.isNotEmpty) {
      final selection = createPlaybackQueue(
        queue,
        shuffle: _shuffleMode != 0,
        selectedTrack: track,
      );
      if (selection.tracks.isEmpty) return;
      _queue = selection.tracks;
      _index = selection.startIndex;
    } else {
      _queue = [track];
      _index = 0;
    }
    _forcedNextTrackPath = null;
    _playCurrent();
  }

  void playPlaylist(
    List<LocalTrack> tracks, {
    String? playlistName,
    Color? playlistColor,
    bool fromCari = false,
  }) {
    if (playlistName != null) _currentPlaylistName = playlistName;
    if (playlistColor != null) _currentPlaylistColor = playlistColor;
    final selection = createPlaybackQueue(tracks, shuffle: _shuffleMode != 0);
    if (selection.tracks.isEmpty) return;
    _queue = selection.tracks;
    _index = selection.startIndex;
    _forcedNextTrackPath = null;
    _playCurrent(fromCari: fromCari);
  }

  void playCariTrack(
    List<LocalTrack> tracks,
    LocalTrack track, {
    int? cycleIndex,
  }) {
    final queue = tracks.where((item) => isLocalTrackPath(item.path)).toList();
    if (queue.isEmpty) return;
    final index =
        cycleIndex ??
        queue.indexWhere(
          (item) => trackPathKey(item.path) == trackPathKey(track.path),
        );
    if (index < 0 ||
        index >= queue.length ||
        trackPathKey(queue[index].path) != trackPathKey(track.path)) {
      return;
    }
    _queue = queue;
    _index = index;
    _forcedNextTrackPath = null;
    _currentPlaylistName = 'Cari';
    _currentPlaylistColor = const Color(0xFF4A0018);
    _playCurrent(fromCari: true, fastStart: true);
  }

  Future<void> pauseForCariVoice() async {
    ++_playGeneration;
    if (_isCrossfading || _crossfadeTimer != null) {
      await _cancelCrossfade();
    }
    if (_isPlaying) {
      await _primary.pause();
      _isPlaying = false;
      _publishMediaSession();
      notifyListeners();
    }
  }

  void playQueue(
    List<LocalTrack> queue,
    int startIndex, {
    String? playlistName,
    Color? playlistColor,
  }) {
    if (playlistName != null) _currentPlaylistName = playlistName;
    if (playlistColor != null) _currentPlaylistColor = playlistColor;
    if (queue.isEmpty || startIndex < 0 || startIndex >= queue.length) return;
    if (!isLocalTrackPath(queue[startIndex].path)) return;
    _queue = queue.where((track) => isLocalTrackPath(track.path)).toList();
    if (_queue.isEmpty) return;
    _index = _queue.indexWhere((track) => track.path == queue[startIndex].path);
    _forcedNextTrackPath = null;
    _playCurrent();
  }

  Future<void> seek(Duration d) async {
    if (_isCrossfading) await _cancelCrossfade();
    await _primary.seek(d);
    _position = d;
    _publishMediaSession();
    notifyListeners();
  }

  void togglePlayPause() => togglePlay();
  void toggleShuffle() {
    _shuffleMode = (_shuffleMode + 1) % 2;
    if (_queue.isNotEmpty && !CariPlaybackService.instance.isActive) {
      final current = currentTrack;
      final rest = List<LocalTrack>.from(_queue);
      if (current != null && rest.isNotEmpty) {
        rest.removeAt(_index.clamp(0, rest.length - 1));
      }
      final newRest = createPlaybackQueue(
        rest,
        shuffle: _shuffleMode != 0,
      ).tracks;
      if (current != null) {
        _queue = [current, ...newRest];
        _index = 0;
      } else {
        _queue = newRest;
        _index = 0;
      }
      _invalidatePreparedTrack();
    }
    notifyListeners();
  }

  void toggleRepeat() {
    _repeatCount = (_repeatCount + 1) % 3;
    _repeatRemaining = _repeatCount;
    notifyListeners();
  }

  void _startPolling() {
    _pollingInterval = null;
    _ensurePollingInterval();
  }

  void _ensurePollingInterval() {
    final remaining = _duration - _position;
    final nearCrossfade =
        _crossfadeSeconds > 0 &&
        _queue.length >= 2 &&
        _duration > Duration.zero &&
        remaining <= Duration(seconds: _crossfadeSeconds + 2);
    final interval = Duration(milliseconds: nearCrossfade ? 100 : 500);
    if (_pollTimer != null && _pollingInterval == interval) return;
    _pollTimer?.cancel();
    _pollingInterval = interval;
    _pollTimer = Timer.periodic(interval, (_) => unawaited(_updatePlayback()));
  }

  void togglePlay() {
    if (_isPlaying) {
      unawaited(_primary.pause());
      if (_isCrossfading) unawaited(_secondary.pause());
      _isPlaying = false;
    } else {
      unawaited(_primary.play());
      if (_isCrossfading) unawaited(_secondary.play());
      _isPlaying = true;
    }
    _publishMediaSession();
    notifyListeners();
  }

  void next({bool fromCari = false}) {
    final cari = CariPlaybackService.instance;
    if (cari.isActive) {
      if (!cari.isPlayingSongs) {
        unawaited(cari.next());
        return;
      }
      final skippedTrack = currentTrack;
      cari.handleManualSkip(skippedTrack);
      unawaited(cari.advanceAfterTrack(skippedTrack));
      return;
    }
    if (_queue.isEmpty) return;
    _index = _nextTrackIndex();
    _playCurrent(fromCari: fromCari);
  }

  void previous({bool fromCari = false}) {
    final cari = CariPlaybackService.instance;
    if (cari.isActive) {
      unawaited(cari.previous());
      return;
    }
    if (_queue.isEmpty) return;
    if (_shuffleMode == 0) {
      _index = (_index - 1 + _queue.length) % _queue.length;
    } else {
      _index = _nextTrackIndex();
    }
    _playCurrent(fromCari: fromCari);
  }

  void _invalidatePreparedTrack() {
    if (_isCrossfading || _crossfadeTimer != null) {
      unawaited(_cancelCrossfade());
      return;
    }
    _preparedNextIndex = null;
    _plannedNextIndex = null;
    _preparationGeneration++;
    _isPreparingNext = false;
    unawaited(_secondary.stop());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _crossfadeTimer?.cancel();
    _sleepTimer?.cancel();
    unawaited(_primary.dispose());
    unawaited(_secondary.dispose());
    super.dispose();
  }
}
