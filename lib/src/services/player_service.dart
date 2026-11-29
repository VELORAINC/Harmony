import 'package:audioplayers/audioplayers.dart';

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/harmony_audio_handler.dart';
import 'package:harmony/src/services/recent_tracks_service.dart';
import 'package:harmony/src/services/webview_player_service.dart';

class PlayerService extends ChangeNotifier {
  PlayerService._() {
    _player.onPositionChanged.listen((d) {
      _position = d;
      notifyListeners();
    });
    _player.onDurationChanged.listen((d) {
      _duration = d;
      _publishMediaSession();
      notifyListeners();
    });
    _player.onPlayerStateChanged.listen((s) {
      _isPlaying = s == PlayerState.playing;
      _publishMediaSession();
      notifyListeners();
    });
    _player.onPlayerComplete.listen((_) => handleComplete());
    WebViewPlayerService.instance.onEnded = () => handleComplete();
    WebViewPlayerService.instance.onProgress = (pos, dur) {
      if (_currentWebPath != currentTrack?.path) return;
      if (dur.inMilliseconds <= 0) return;
      _duration = dur;
      if (pos.inMilliseconds < 0) {
        _position = Duration.zero;
      } else if (pos.inMilliseconds > dur.inMilliseconds) {
        _position = dur;
      } else {
        _position = pos;
      }
      notifyListeners();
    };
    WebViewPlayerService.instance.onStateChanged = (playing) {
      _isPlaying = playing;
      _publishMediaSession();
      notifyListeners();
    };
  }

  void handleComplete() {
    _watchdogTimer?.cancel();
    if (_queue.isEmpty) {
      _isPlaying = false;
      _publishMediaSession();
      notifyListeners();
      return;
    }
    if (_repeatRemaining > 0) {
      _repeatRemaining--;
      _playCurrent();
      return;
    }
    if (_queue.length <= 1) {
      _isPlaying = false;
      _publishMediaSession();
      notifyListeners();
      return;
    }
    if (_shuffleMode != 0) {
      int next;
      do {
        next = Random().nextInt(_queue.length);
      } while (next == _index);
      _index = next;
    } else {
      _index = (_index + 1) % _queue.length;
    }
    _playCurrent();
  }

  static final instance = PlayerService._();

  final AudioPlayer _player = AudioPlayer();
  Timer? _pollTimer;
  Timer? _watchdogTimer;
  Duration _lastWebPosition = Duration.zero;
  DateTime _lastWebProgressAt = DateTime.now();

  List<LocalTrack> _queue = [];
  int _index = 0;
  bool _isPlaying = false;
  int _shuffleMode = 0; // 0 off, 1 shuffle, 2 smart
  int _repeatCount = 0; // 0 off, 1, 2
  int _repeatRemaining = 0;
  bool _isWeb = false;
  bool _userPaused = false;
  String? _currentWebPath;
  String _currentPlaylistName = 'Harmony';
  Color? _currentPlaylistColor;
  HarmonyAudioHandler? _audioHandler;
  void Function(LocalTrack)? onTrackChanged;
  int get shuffleMode => _shuffleMode;
  bool get shuffle => _shuffleMode != 0;
  int get repeatCount => _repeatCount;
  List<LocalTrack> get queue => List.unmodifiable(_queue);
  int get currentIndex => _index;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  Duration get position => _position;
  Duration get duration => _duration;

  LocalTrack? get currentTrack =>
      _queue.isEmpty ? null : _queue[_index.clamp(0, _queue.length - 1)];
  bool get isPlaying => _isPlaying;
  String get currentPlaylistName => _currentPlaylistName;
  Color? get currentPlaylistColor => _currentPlaylistColor;

  void attachAudioHandler(HarmonyAudioHandler handler) {
    _audioHandler = handler;
    handler.onPlayRequested = _playFromSystem;
    handler.onPauseRequested = _pauseFromSystem;
    handler.onNextRequested = () async => next();
    handler.onPreviousRequested = () async => previous();
    handler.onSeekRequested = seek;
    _publishMediaSession(updateMedia: true);
  }

  Future<void> _playFromSystem() async {
    if (currentTrack != null && !_isPlaying) togglePlay();
  }

  Future<void> _pauseFromSystem() async {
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

  Future<void> _playCurrent() async {
    _repeatRemaining = _repeatCount;
    final track = currentTrack;
    if (track == null) return;
    _userPaused = false;
    if (track.path.startsWith('http')) {
      _isWeb = true;
      _currentWebPath = track.path;
      _lastWebPosition = Duration.zero;
      _lastWebProgressAt = DateTime.now();
      await WebViewPlayerService.instance.loadAndPlay(track.path);
      WebViewPlayerService.instance.unmute();
      _position = Duration.zero;
      _duration = Duration.zero;
      _isPlaying = true;
      _startWebWatchdog();
      RecentTracksService.instance.record(track);
      _publishMediaSession(updateMedia: true);
      notifyListeners();
      if (onTrackChanged != null) {
        onTrackChanged!(track);
      }
      return;
    }
    _isWeb = false;
    _watchdogTimer?.cancel();
    _currentWebPath = null;
    if (track.path.isNotEmpty) {
      await _player.stop();
      await _player.play(DeviceFileSource(track.path));
    }
    _position = Duration.zero;
    _duration = Duration.zero;
    _isPlaying = true;
    _startPolling();
    RecentTracksService.instance.record(track);
    _publishMediaSession(updateMedia: true);
    notifyListeners();
    if (onTrackChanged != null) {
      onTrackChanged!(track);
    }
  }

  void addToQueue(List<LocalTrack> tracks) {
    for (final t in tracks) {
      final exists = _queue.any(
        (q) => q.path == t.path || (q.title == t.title && q.artist == t.artist),
      );
      if (!exists) {
        _queue.add(t);
      }
    }
    notifyListeners();
  }

  void moveQueueItem(int from, int to) {
    if (from < 0 || to < 0 || from >= _queue.length || to >= _queue.length)
      return;
    final item = _queue.removeAt(from);
    _queue.insert(to, item);
    if (_index == from) {
      _index = to;
    } else if (from < _index && to >= _index) {
      _index -= 1;
    } else if (from > _index && to <= _index) {
      _index += 1;
    }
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

  List<LocalTrack> _applyShuffle(List<LocalTrack> tracks) {
    if (_shuffleMode == 0 || tracks.length <= 1)
      return List<LocalTrack>.from(tracks);
    final rng = Random();
    final byArtist = <String, List<LocalTrack>>{};
    for (final t in tracks) {
      byArtist.putIfAbsent(t.artist, () => []).add(t);
    }
    final artists = byArtist.keys.toList()..shuffle(rng);
    final result = <LocalTrack>[];
    final maxLen = byArtist.values
        .map((v) => v.length)
        .fold<int>(0, (a, b) => a > b ? a : b);
    for (int i = 0; i < maxLen; i++) {
      for (final a in artists) {
        final list = byArtist[a]!;
        if (i < list.length) result.add(list[i]);
      }
    }
    // dither
    for (int i = 0; i < result.length; i++) {
      if (rng.nextDouble() < 0.35 && i + 1 < result.length) {
        final j = (i + 1 + rng.nextInt(2)).clamp(0, result.length - 1);
        final tmp = result[i];
        result[i] = result[j];
        result[j] = tmp;
      }
    }
    return result;
  }

  void play(
    LocalTrack track, {
    List<LocalTrack>? queue,
    String? playlistName,
    Color? playlistColor,
  }) {
    _watchdogTimer?.cancel();
    _userPaused = false;
    if (playlistName != null) _currentPlaylistName = playlistName;
    if (playlistColor != null) _currentPlaylistColor = playlistColor;
    if (queue != null && queue.isNotEmpty) {
      var q = List<LocalTrack>.from(queue);
      if (_shuffleMode != 0) {
        q = _applyShuffle(q);
      }
      _queue = q;
      _index = _queue.indexWhere((t) => t.path == track.path);
      if (_index < 0) _index = 0;
    } else {
      _queue = [track];
      _index = 0;
    }
    _playCurrent();
  }

  void playQueue(
    List<LocalTrack> queue,
    int startIndex, {
    String? playlistName,
    Color? playlistColor,
  }) {
    if (playlistName != null) _currentPlaylistName = playlistName;
    if (playlistColor != null) _currentPlaylistColor = playlistColor;
    if (queue.isEmpty) return;
    _queue = List<LocalTrack>.from(queue);
    _index = startIndex.clamp(0, queue.length - 1);
    _playCurrent();
  }

  Future<void> seek(Duration d) async {
    if (_isWeb) {
      await WebViewPlayerService.instance.seek(d);
      _position = d;
      _publishMediaSession();
      notifyListeners();
      return;
    }
    await _player.seek(d);
    _position = d;
    _publishMediaSession();
    notifyListeners();
  }

  void togglePlayPause() => togglePlay();
  void toggleShuffle() {
    _shuffleMode = (_shuffleMode + 1) % 3;
    if (_queue.isNotEmpty) {
      final current = currentTrack;
      final rest = List<LocalTrack>.from(_queue);
      if (current != null && rest.isNotEmpty)
        rest.removeAt(_index.clamp(0, rest.length - 1));
      final newRest = _shuffleMode == 0 ? rest : _applyShuffle(rest);
      if (current != null) {
        _queue = [current, ...newRest];
        _index = 0;
      } else {
        _queue = newRest;
        _index = 0;
      }
    }
    notifyListeners();
  }

  void toggleRepeat() {
    _repeatCount = (_repeatCount + 1) % 3;
    _repeatRemaining = _repeatCount;
    notifyListeners();
  }

  void _startWebWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_isWeb || !_isPlaying || _userPaused) return;
      if (_position > _lastWebPosition) {
        _lastWebPosition = _position;
        _lastWebProgressAt = DateTime.now();
      } else if (DateTime.now().difference(_lastWebProgressAt).inSeconds >= 3) {
        // Stall detected: resume.
        WebViewPlayerService.instance.play();
        _lastWebProgressAt = DateTime.now();
      }
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      final pos = await _player.getCurrentPosition();
      final dur = await _player.getDuration();
      if (pos != null) _position = pos;
      if (dur != null) _duration = dur;
      notifyListeners();
    });
  }

  void togglePlay() {
    if (_isWeb) {
      if (_isPlaying) {
        _userPaused = true;
        _watchdogTimer?.cancel();
        WebViewPlayerService.instance.pause();
        _isPlaying = false;
      } else {
        _userPaused = false;
        WebViewPlayerService.instance.play();
        _isPlaying = true;
        _startWebWatchdog();
      }
      _publishMediaSession();
      notifyListeners();
      return;
    }
    if (_isPlaying) {
      _userPaused = true;
      _player.pause();
      _isPlaying = false;
    } else {
      _userPaused = false;
      _player.resume();
      _isPlaying = true;
    }
    _publishMediaSession();
    notifyListeners();
  }

  void next() {
    if (_queue.isEmpty) return;
    _index = (_index + 1) % _queue.length;
    _playCurrent();
  }

  void previous() {
    if (_queue.isEmpty) return;
    _index = (_index - 1 + _queue.length) % _queue.length;
    _playCurrent();
  }
}
