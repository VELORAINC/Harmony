import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/models/local_track.dart';

class FavoritesStore {
  FavoritesStore._() {
    _load();
  }
  static final instance = FavoritesStore._();

  static const _storageKey = 'harmony_favorites';

  final ValueNotifier<List<LocalTrack>> tracks =
      ValueNotifier<List<LocalTrack>>([]);

  /// Paths of favorited tracks (kept for compatibility).
  final ValueNotifier<Set<String>> paths = ValueNotifier<Set<String>>({});

  bool isFavorite(LocalTrack track) => paths.value.contains(track.path);

  void _syncPaths() {
    paths.value = tracks.value.map((t) => t.path).toSet();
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
      tracks.value = loaded;
      _syncPaths();
      if (loaded.length != decodedTracks.length) await _save();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey,
        jsonEncode(
          tracks.value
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
    if (paths.value.contains(track.path)) return;
    tracks.value = [...tracks.value, track];
    _syncPaths();
    _save();
  }

  void toggle(LocalTrack track) {
    if (!isLocalTrackPath(track.path)) return;
    if (paths.value.contains(track.path)) {
      tracks.value = tracks.value.where((t) => t.path != track.path).toList();
    } else {
      tracks.value = [...tracks.value, track];
    }
    _syncPaths();
    _save();
  }

  void remove(LocalTrack track) {
    tracks.value = tracks.value.where((t) => t.path != track.path).toList();
    _syncPaths();
    _save();
  }
}
