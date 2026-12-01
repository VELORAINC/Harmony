import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/models/local_track.dart';

class FavoritesStore {
  FavoritesStore._() {
    ready = _load();
  }
  static final instance = FavoritesStore._();

  late final Future<void> ready;
  static const _storageKey = 'harmony_favorites';

  final List<LocalTrack> _manualTracks = [];
  List<LocalTrack> _automaticTracks = const [];

  final ValueNotifier<List<LocalTrack>> tracks =
      ValueNotifier<List<LocalTrack>>([]);

  /// Paths of favorited tracks (kept for compatibility).
  final ValueNotifier<Set<String>> paths = ValueNotifier<Set<String>>({});

  bool isFavorite(LocalTrack track) => paths.value.contains(track.path);

  bool isAutomaticFavorite(LocalTrack track) => _automaticTracks.any(
    (favorite) => trackPathKey(favorite.path) == trackPathKey(track.path),
  );

  void setAutomaticFavorites(Iterable<LocalTrack> automaticTracks) {
    _automaticTracks = uniqueTracksByPath(
      automaticTracks.where((track) => isLocalTrackPath(track.path)),
    );
    _publishTracks();
  }

  void _publishTracks() {
    final favoritesByPath = <String, LocalTrack>{};
    for (final track in _manualTracks) {
      favoritesByPath[trackPathKey(track.path)] = track;
    }
    for (final track in _automaticTracks) {
      favoritesByPath.putIfAbsent(trackPathKey(track.path), () => track);
    }
    tracks.value = favoritesByPath.values.toList();
    paths.value = {
      for (final track in tracks.value) track.path,
      for (final track in tracks.value) trackPathKey(track.path),
    };
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw) as List;
      final decodedTracks = data
          .whereType<Map>()
          .map(
            (e) => LocalTrack(
              path: e['path']?.toString() ?? '',
              title: e['title']?.toString() ?? '',
              artist: e['artist']?.toString() ?? '',
              album: e['album']?.toString() ?? '',
              durationMs: (e['durationMs'] as num?)?.toInt() ?? 0,
              coverPath: e['coverPath']?.toString(),
            ),
          )
          .toList();
      final loaded = decodedTracks
          .where((track) => isLocalTrackPath(track.path))
          .toList();
      _manualTracks
        ..clear()
        ..addAll(loaded);
      _publishTracks();
      if (loaded.length != decodedTracks.length) await _save();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey,
        jsonEncode(
          _manualTracks
              .map(
                (t) => {
                  'path': t.path,
                  'title': t.title,
                  'artist': t.artist,
                  'album': t.album,
                  'durationMs': t.durationMs,
                  'coverPath': t.coverPath,
                },
              )
              .toList(),
        ),
      );
    } catch (_) {}
  }

  void add(LocalTrack track) {
    if (!isLocalTrackPath(track.path)) return;
    if (_manualTracks.any(
          (favorite) => trackPathKey(favorite.path) == trackPathKey(track.path),
        ) ||
        _automaticTracks.any(
          (favorite) => trackPathKey(favorite.path) == trackPathKey(track.path),
        )) {
      return;
    }
    _manualTracks.add(track);
    _publishTracks();
    _save();
  }

  void toggle(LocalTrack track) {
    if (!isLocalTrackPath(track.path)) return;
    final manualIndex = _manualTracks.indexWhere(
      (favorite) => trackPathKey(favorite.path) == trackPathKey(track.path),
    );
    if (manualIndex >= 0) {
      _manualTracks.removeAt(manualIndex);
    } else if (_automaticTracks.any(
      (favorite) => trackPathKey(favorite.path) == trackPathKey(track.path),
    )) {
      return;
    } else {
      _manualTracks.add(track);
    }
    _publishTracks();
    _save();
  }

  void removeAutomaticFavorite(LocalTrack track) {
    final oldLength = _automaticTracks.length;
    _automaticTracks = _automaticTracks
        .where(
          (favorite) => trackPathKey(favorite.path) != trackPathKey(track.path),
        )
        .toList();
    if (_automaticTracks.length != oldLength) _publishTracks();
  }

  void remove(LocalTrack track) {
    _manualTracks.removeWhere(
      (favorite) => trackPathKey(favorite.path) == trackPathKey(track.path),
    );
    _publishTracks();
    _save();
  }

  Future<void> replaceTrackPaths(Map<String, LocalTrack> replacements) async {
    await ready;
    if (replacements.isEmpty) return;
    for (var index = 0; index < _manualTracks.length; index++) {
      final replacement = replacements[trackPathKey(_manualTracks[index].path)];
      if (replacement != null) _manualTracks[index] = replacement;
    }
    _automaticTracks = uniqueTracksByPath(
      _automaticTracks.map(
        (track) => replacements[trackPathKey(track.path)] ?? track,
      ),
    );
    final unique = uniqueTracksByPath(_manualTracks);
    _manualTracks
      ..clear()
      ..addAll(unique);
    _publishTracks();
    await _save();
  }
}
