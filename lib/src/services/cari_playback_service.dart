import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:ui' show Color;

import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/player_service.dart';

enum _CariPhase { idle, greeting, songs, transition }

class CariPlaybackService extends ChangeNotifier {
  CariPlaybackService._() {
    _voicePlayer.onPlayerComplete.listen((_) => _onVoiceComplete());
    unawaited(_loadRatings());
  }

  static final instance = CariPlaybackService._();

  static const _greetings = [
    'cari_saludo_01.mp3',
    'cari_saludo_02.mp3',
    'cari_saludo_03.mp3',
    'cari_saludo_04.mp3',
    'cari_saludo_05.mp3',
  ];
  static const _transitions = [
    'cari_transicion_01.mp3',
    'cari_transicion_02.mp3',
    'cari_transicion_03.mp3',
    'cari_transicion_04.mp3',
    'cari_transicion_05.mp3',
  ];
  static const _ratingPreference = 'cari_track_ratings_v1';
  static const _likedAfter = Duration(seconds: 30);

  final ap.AudioPlayer _voicePlayer = ap.AudioPlayer();
  final Random _random = Random();
  final Map<String, int> _ratings = {};
  final Set<String> _ratedThisSession = {};
  final List<String> _recentTrackKeys = [];

  bool _isActive = false;
  bool _isSpeaking = false;
  bool _voicePaused = false;
  bool _isPlayingSongs = false;
  bool _isStartingSongBatch = false;
  bool _skipUpcomingSong = false;
  bool _hasStartedCariSongs = false;
  bool _shuffle = false;
  bool _repeatCurrent = false;
  String? _currentVoiceFile;
  _CariPhase _phase = _CariPhase.idle;
  int _voiceGeneration = 0;
  int _songBatchGeneration = 0;
  int _songsPlayed = 0;
  int _songsListenedMoreThan30Seconds = 0;
  int _songsListenedLessThan30Seconds = 0;
  int _songIndex = 0;
  Duration _currentSongListenPosition = Duration.zero;
  bool _isFinishingSong = false;
  int? _lastGreetingIndex;
  int? _lastTransitionIndex;
  List<LocalTrack> _songBatch = [];
  Future<void>? _ratingsLoad;
  _CariPlaybackSnapshot? _previousPlayback;

  bool get isActive => _isActive;
  bool get isSpeaking => _isSpeaking;
  bool get isPlayingSongs => _isPlayingSongs;
  bool get isPlaying =>
      _isSpeaking || (_isPlayingSongs && PlayerService.instance.isPlaying);
  String get djName => 'Cari';
  bool get shuffle => _shuffle;
  bool get repeatCurrent => _repeatCurrent;
  LocalTrack? get currentTrack =>
      _isPlayingSongs && _songBatch.isNotEmpty ? _songBatch[_songIndex] : null;

  Future<void> activate() async {
    if (_isActive) return;
    final player = PlayerService.instance;
    final currentTrack = player.currentTrack;
    _previousPlayback = currentTrack == null
        ? null
        : _CariPlaybackSnapshot(
            queue: player.queue,
            index: player.currentIndex,
            position: player.position,
            wasPlaying: player.isPlaying,
            playlistName: player.currentPlaylistName,
            playlistColor: player.currentPlaylistColor,
          );
    _isActive = true;
    _phase = _CariPhase.greeting;
    _isSpeaking = false;
    _voicePaused = false;
    _isPlayingSongs = false;
    _isStartingSongBatch = false;
    _skipUpcomingSong = false;
    _hasStartedCariSongs = false;
    _songsPlayed = 0;
    _songsListenedMoreThan30Seconds = 0;
    _songsListenedLessThan30Seconds = 0;
    _currentSongListenPosition = Duration.zero;
    _isFinishingSong = false;
    _ratedThisSession.clear();
    notifyListeners();

    unawaited(_loadRatings());
    unawaited(
      LocalMusicService.instance.scan().catchError((_) => <LocalTrack>[]),
    );
    final greetingIndex = _randomIndex(_greetings.length, _lastGreetingIndex);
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
    } else if (_isPlayingSongs) {
      PlayerService.instance.togglePlayPause();
    }
    notifyListeners();
  }

  Future<void> next() async {
    if (!_isActive || _isFinishingSong) return;
    if (_isStartingSongBatch && !_isPlayingSongs) {
      _skipUpcomingSong = true;
      return;
    }
    if (_isPlayingSongs) {
      _rateCurrentTrackAsSkipped();
      await _finishSong();
      return;
    }
    _voiceGeneration++;
    await _voicePlayer.stop();
    _isSpeaking = false;
    _voicePaused = false;
    await _startSongBatch();
  }

  Future<void> previous() async {
    if (!_isActive) return;
    if (_isPlayingSongs) {
      await PlayerService.instance.seek(Duration.zero);
      return;
    }
    final voiceFile = _currentVoiceFile;
    if (voiceFile != null) await _playVoice(voiceFile, _phase);
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    notifyListeners();
  }

  void toggleRepeat() {
    _repeatCurrent = !_repeatCurrent;
    notifyListeners();
  }

  Future<void> deactivate({bool restorePlayback = true}) async {
    if (!_isActive) return;
    _voiceGeneration++;
    _isActive = false;
    _phase = _CariPhase.idle;
    _isSpeaking = false;
    _voicePaused = false;
    _isPlayingSongs = false;
    _isStartingSongBatch = false;
    _skipUpcomingSong = false;
    _songBatchGeneration++;
    try {
      await _voicePlayer.stop();
    } catch (_) {}
    final snapshot = _previousPlayback;
    _previousPlayback = null;
    if (restorePlayback && _hasStartedCariSongs) {
      await PlayerService.instance.restoreAfterCari(
        queue: snapshot?.queue ?? const [],
        index: snapshot?.index ?? 0,
        position: snapshot?.position ?? Duration.zero,
        wasPlaying: snapshot?.wasPlaying ?? false,
        playlistName: snapshot?.playlistName,
        playlistColor: snapshot?.playlistColor,
      );
    }
    _hasStartedCariSongs = false;
    _songBatch = [];
    notifyListeners();
  }

  Future<void> handleSongCompleted() => _finishSong();

  void observeSongPosition(LocalTrack? track, Duration position) {
    if (!_isActive || !_isPlayingSongs || track == null) return;
    _syncSongIndex(track);
    final currentTrack = this.currentTrack;
    if (currentTrack == null ||
        trackPathKey(track.path) != trackPathKey(currentTrack.path)) {
      return;
    }
    if (position > _currentSongListenPosition) {
      _currentSongListenPosition = position;
    }
    if (_currentSongListenPosition > _likedAfter) {
      _recordRating(track, liked: true);
    }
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
      await _voicePlayer.stop();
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
    if (phase == _CariPhase.greeting) {
      await _startSongBatch();
    }
  }

  Future<void> _startSongBatch() async {
    if (!_isActive || _isStartingSongBatch) return;
    _isStartingSongBatch = true;
    final generation = ++_songBatchGeneration;
    try {
      await _loadRatings();
      if (!_isActive || generation != _songBatchGeneration) return;
      var tracks = LocalMusicService.instance.libraryTracks.value
          .where((track) => isLocalTrackPath(track.path))
          .toList();
      if (tracks.isEmpty) {
        try {
          tracks = (await LocalMusicService.instance.scan())
              .where((track) => isLocalTrackPath(track.path))
              .toList();
        } catch (_) {}
      }
      if (!_isActive || generation != _songBatchGeneration) return;
      if (tracks.isEmpty) {
        _skipUpcomingSong = false;
        _isPlayingSongs = false;
        _isSpeaking = false;
        _phase = _CariPhase.songs;
        notifyListeners();
        return;
      }
      _songBatch = _chooseSongBatch(tracks);
      _songIndex = 0;
      _songsPlayed = 0;
      _songsListenedMoreThan30Seconds = 0;
      _songsListenedLessThan30Seconds = 0;
      _isPlayingSongs = true;
      _phase = _CariPhase.songs;
      notifyListeners();
      if (_skipUpcomingSong) {
        _skipUpcomingSong = false;
        await _finishSong();
      } else {
        await _playSongAtCurrentIndex();
      }
    } finally {
      if (generation == _songBatchGeneration) _isStartingSongBatch = false;
    }
  }

  Future<void> _playSongAtCurrentIndex() async {
    if (!_isActive || _songBatch.isEmpty) return;
    final track = _songBatch[_songIndex];
    if (!_hasStartedCariSongs) {
      final player = PlayerService.instance;
      if (player.currentTrack != null && player.currentPlaylistName != 'Cari') {
        _previousPlayback = _CariPlaybackSnapshot(
          queue: player.queue,
          index: player.currentIndex,
          position: player.position,
          wasPlaying: player.isPlaying,
          playlistName: player.currentPlaylistName,
          playlistColor: player.currentPlaylistColor,
        );
      }
      _hasStartedCariSongs = true;
    }
    _currentSongListenPosition = Duration.zero;
    _rememberTrack(track);
    await PlayerService.instance.playCariQueue(
      _songBatch,
      startIndex: _songIndex,
    );
  }

  Future<void> _finishSong() async {
    if (!_isActive || !_isPlayingSongs || _isFinishingSong) return;
    _isFinishingSong = true;
    try {
      final player = PlayerService.instance;
      final currentTrack = player.currentTrack;
      if (currentTrack != null) _syncSongIndex(currentTrack);
      final position = player.position;
      if (player.isPlaying && position > _currentSongListenPosition) {
        _currentSongListenPosition = position;
      }
      if (_currentSongListenPosition > _likedAfter) {
        _songsListenedMoreThan30Seconds++;
      } else if (_currentSongListenPosition < _likedAfter) {
        _songsListenedLessThan30Seconds++;
      }
      _songsPlayed++;
      final shouldPlayTransition =
          (_songsPlayed >= 5 && _songsListenedMoreThan30Seconds >= 2) ||
          (_songsPlayed >= 3 && _songsListenedLessThan30Seconds >= 2);
      if (shouldPlayTransition) {
        final transitionIndex = _randomIndex(
          _transitions.length,
          _lastTransitionIndex,
        );
        _lastTransitionIndex = transitionIndex;
        await _startSongBatch();
        if (_isActive && _isPlayingSongs) {
          unawaited(
            _playVoice(_transitions[transitionIndex], _CariPhase.transition),
          );
        }
        return;
      }
      _songIndex = (_songIndex + 1) % _songBatch.length;
      PlayerService.instance.next(fromCari: true);
    } finally {
      _isFinishingSong = false;
    }
  }

  List<LocalTrack> _chooseSongBatch(List<LocalTrack> tracks) {
    final batch = <LocalTrack>[];
    while (batch.length < 5) {
      var candidates = tracks.where((track) {
        final key = trackPathKey(track.path);
        return !batch.any((selected) => trackPathKey(selected.path) == key) &&
            !_recentTrackKeys.contains(key);
      }).toList();
      if (candidates.isEmpty) {
        candidates = tracks.where((track) {
          return !batch.any(
            (selected) =>
                trackPathKey(selected.path) == trackPathKey(track.path),
          );
        }).toList();
      }
      if (candidates.isEmpty) candidates = tracks;
      final picked = _weightedPick(candidates);
      if (picked == null) break;
      batch.add(picked);
    }
    return batch;
  }

  LocalTrack? _weightedPick(List<LocalTrack> candidates) {
    if (candidates.isEmpty) return null;
    final weights = candidates.map((track) {
      final rating = _ratings[trackPathKey(track.path)] ?? 0;
      if (rating > 0) return 1.0 + min(rating, 5) * (_shuffle ? 2 : 1.5);
      if (rating < 0) return (_shuffle ? 0.1 : 0.25) / min(rating.abs(), 5);
      return 1.0;
    }).toList();
    final totalWeight = weights.fold<double>(
      0,
      (total, weight) => total + weight,
    );
    var value = _random.nextDouble() * totalWeight;
    for (var index = 0; index < candidates.length; index++) {
      value -= weights[index];
      if (value <= 0) return candidates[index];
    }
    return candidates.last;
  }

  void _rateCurrentTrackAsSkipped() {
    final player = PlayerService.instance;
    final track = player.currentTrack;
    if (track == null || _ratedThisSession.contains(trackPathKey(track.path))) {
      return;
    }
    if (player.isPlaying && player.position > _currentSongListenPosition) {
      _currentSongListenPosition = player.position;
    }
    if (_currentSongListenPosition < _likedAfter) {
      _recordRating(track, liked: false);
    }
  }

  void _syncSongIndex(LocalTrack track) {
    final index = _songBatch.indexWhere(
      (song) => trackPathKey(song.path) == trackPathKey(track.path),
    );
    if (index < 0 || index == _songIndex) return;
    _songIndex = index;
    _currentSongListenPosition = Duration.zero;
  }

  void _recordRating(LocalTrack track, {required bool liked}) {
    final key = trackPathKey(track.path);
    if (!_ratedThisSession.add(key)) return;
    final rating = _ratings[key] ?? 0;
    _ratings[key] = (rating + (liked ? 1 : -1)).clamp(-5, 5).toInt();
    unawaited(_saveRatings());
  }

  void _rememberTrack(LocalTrack track) {
    final key = trackPathKey(track.path);
    _recentTrackKeys.remove(key);
    _recentTrackKeys.add(key);
    if (_recentTrackKeys.length > 20) _recentTrackKeys.removeAt(0);
  }

  Future<void> _loadRatings() => _ratingsLoad ??= _readRatings();

  Future<void> _readRatings() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final encoded = preferences.getString(_ratingPreference);
      if (encoded == null) return;
      final decoded = jsonDecode(encoded);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final rating = int.tryParse(entry.value.toString());
        if (rating != null) {
          _ratings[entry.key.toString()] = rating.clamp(-5, 5).toInt();
        }
      }
    } catch (_) {}
  }

  Future<void> _saveRatings() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(_ratingPreference, jsonEncode(_ratings));
    } catch (_) {}
  }

  int _randomIndex(int length, int? previous) {
    if (length <= 1) return 0;
    var index = _random.nextInt(length);
    while (index == previous) {
      index = _random.nextInt(length);
    }
    return index;
  }
}

class _CariPlaybackSnapshot {
  const _CariPlaybackSnapshot({
    required this.queue,
    required this.index,
    required this.position,
    required this.wasPlaying,
    required this.playlistName,
    required this.playlistColor,
  });

  final List<LocalTrack> queue;
  final int index;
  final Duration position;
  final bool wasPlaying;
  final String playlistName;
  final Color? playlistColor;
}
