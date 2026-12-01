import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/local_track.dart';

class PlaylistEntry {
  const PlaylistEntry({
    required this.name,
    required this.color,
    this.coverPath,
    this.coverData,
  });

  final String name;
  final Color color;
  final String? coverPath;
  final String? coverData;

  Map<String, dynamic> toJson() => {
    'name': name,
    'color': color.toARGB32(),
    'coverPath': coverPath,
    'coverData': coverData,
  };

  factory PlaylistEntry.fromJson(Map<String, dynamic> json) => PlaylistEntry(
    name: json['name']?.toString() ?? '',
    color: Color((json['color'] as num?)?.toInt() ?? 0xFF1ED760),
    coverPath: json['coverPath']?.toString(),
    coverData: json['coverData']?.toString(),
  );
}

class PlaylistsStore {
  PlaylistsStore._() {
    _ready = _load();
  }
  static final instance = PlaylistsStore._();

  late final Future<void> _ready;
  Future<void> get ready => _ready;

  static const _softColors = [
    Color(0xFFB39DDB),
    Color(0xFF90CAF9),
    Color(0xFFA5D6A7),
    Color(0xFFFFCC80),
    Color(0xFFF48FB1),
    Color(0xFF80DEEA),
    Color(0xFFE6EE9C),
    Color(0xFFCE93D8),
    Color(0xFFFFAB91),
    Color(0xFFB0BEC5),
  ];

  static const _storageKey = 'harmony_playlists_store';

  final ValueNotifier<List<PlaylistEntry>> playlists =
      ValueNotifier<List<PlaylistEntry>>([
        const PlaylistEntry(name: 'Local', color: Color(0xFF1ED760)),
      ]);

  /// playlist name -> tracks (full data)
  final Map<String, List<LocalTrack>> _tracks = {};

  List<LocalTrack> tracksOf(String name) => List.unmodifiable(
    sortTracksAlphabetically(uniqueTracksByPath(_tracks[name] ?? const [])),
  );

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return;
      final data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final pls = (data['playlists'] as List?) ?? [];
      final loaded = pls
          .whereType<Map>()
          .map((e) => PlaylistEntry.fromJson(Map<String, dynamic>.from(e)))
          .where((e) => e.name.isNotEmpty)
          .toList();
      if (loaded.isNotEmpty) playlists.value = loaded;
      final tracks = Map<String, dynamic>.from(data['tracks'] as Map? ?? {});
      _tracks.clear();
      var removedDuplicates = false;
      for (final entry in tracks.entries) {
        final list = (entry.value as List?) ?? [];
        final decodedTracks = list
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
        final localTracks = decodedTracks
            .where((track) => isLocalTrackPath(track.path))
            .toList();
        final uniqueTracks = uniqueTracksByPath(localTracks);
        if (uniqueTracks.length != decodedTracks.length) {
          removedDuplicates = true;
        }
        _tracks[entry.key.toString()] = sortTracksAlphabetically(uniqueTracks);
      }
      if (removedDuplicates) await _save();
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = {
        'playlists': playlists.value.map((e) => e.toJson()).toList(),
        'tracks': _tracks.map(
          (k, v) => MapEntry(
            k,
            v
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
        ),
      };
      await prefs.setString(_storageKey, jsonEncode(data));
    } catch (_) {}
  }

  void add(String name) {
    if (name.trim().isEmpty) return;
    final color =
        _softColors[DateTime.now().microsecondsSinceEpoch % _softColors.length];
    playlists.value = [
      ...playlists.value,
      PlaylistEntry(name: name.trim(), color: color),
    ];
    _save();
  }

  Future<void> addWithTracks(String name, Iterable<LocalTrack> tracks) async {
    await ready;
    final normalizedName = name.trim();
    final localTracks = uniqueTracksByPath(
      tracks.where((track) => isLocalTrackPath(track.path)),
    );
    if (normalizedName.isEmpty ||
        localTracks.isEmpty ||
        playlists.value.any(
          (playlist) =>
              playlist.name.toLowerCase() == normalizedName.toLowerCase(),
        )) {
      return;
    }
    final color =
        _softColors[DateTime.now().microsecondsSinceEpoch % _softColors.length];
    playlists.value = [
      ...playlists.value,
      PlaylistEntry(name: normalizedName, color: color),
    ];
    _tracks[normalizedName] = sortTracksAlphabetically(localTracks);
    await _save();
  }

  void addTrack(String playlistName, LocalTrack track) {
    addTracks(playlistName, [track]);
  }

  void addTracks(String playlistName, Iterable<LocalTrack> tracks) {
    final list = _tracks.putIfAbsent(playlistName, () => []);
    final paths = list.map((track) => trackPathKey(track.path)).toSet();
    var changed = false;
    for (final track in tracks) {
      if (!isLocalTrackPath(track.path)) continue;
      if (paths.add(trackPathKey(track.path))) {
        list.add(track);
        changed = true;
      }
    }
    if (!changed) return;
    list.sort(compareTracksAlphabetically);
    _save();
  }

  Future<void> replaceTrackPaths(Map<String, LocalTrack> replacements) async {
    await ready;
    if (replacements.isEmpty) return;
    for (final entry in _tracks.entries) {
      final updated = entry.value.map((track) {
        return replacements[trackPathKey(track.path)] ?? track;
      });
      entry.value
        ..clear()
        ..addAll(uniqueTracksByPath(updated))
        ..sort(compareTracksAlphabetically);
    }
    await _save();
  }

  Future<void> updateCover(
    String playlistName, {
    String? coverPath,
    String? coverData,
  }) async {
    var changed = false;
    playlists.value = playlists.value.map((entry) {
      if (entry.name != playlistName) return entry;
      changed = true;
      return PlaylistEntry(
        name: entry.name,
        color: entry.color,
        coverPath: coverPath,
        coverData: coverData,
      );
    }).toList();
    if (changed) await _save();
  }

  void remove(String playlistName) {
    if (playlistName == 'Local') return;
    final remaining = playlists.value
        .where((entry) => entry.name != playlistName)
        .toList();
    if (remaining.length == playlists.value.length) return;
    playlists.value = remaining;
    _tracks.remove(playlistName);
    _save();
  }

  void removeTrack(String playlistName, String path) {
    final list = _tracks[playlistName];
    if (list == null) return;
    list.removeWhere((t) => t.path == path);
    _save();
  }
}
