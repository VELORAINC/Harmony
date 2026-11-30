import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_metadata_reader_stub.dart'
    if (dart.library.io) 'package:audio_metadata_reader/audio_metadata_reader.dart'
    as metadata;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/local_track.dart';
import 'track_text_cleaner.dart';

class DeviceFolderPlaylist {
  DeviceFolderPlaylist({
    required this.name,
    required this.path,
    required List<LocalTrack> tracks,
    this.coverPath,
    this.coverData,
  }) : tracks = List.unmodifiable(tracks);

  final String name;
  final String path;
  final List<LocalTrack> tracks;
  final String? coverPath;
  final String? coverData;
}

class LocalMusicService {
  LocalMusicService._()
    : _roots = const [
        '/home/saaarmyx/Music/Harmony',
        '/storage/emulated/0/Music/Harmony',
      ];

  @visibleForTesting
  LocalMusicService.forTesting(List<String> roots)
    : _roots = List.unmodifiable(roots);

  static final instance = LocalMusicService._();

  final List<String> _roots;
  static const _folderCoversStorageKey = 'harmony_device_folder_covers';
  List<LocalTrack>? _cached;
  Future<List<LocalTrack>>? _inflight;
  final libraryTracks = ValueNotifier<List<LocalTrack>>(const []);
  final folderPlaylists = ValueNotifier<List<DeviceFolderPlaylist>>(const []);
  final Map<String, Map<String, String?>> _folderCovers = {};
  bool _folderCoversLoaded = false;
  Future<void>? _folderCoversLoad;

  static const _audioExtensions = {
    '.mp3',
    '.flac',
    '.wav',
    '.ogg',
    '.m4a',
    '.aac',
    '.opus',
    '.wma',
  };

  File? _cacheFileRef;

  Future<void> _ensureFolderCoversLoaded() {
    if (_folderCoversLoaded) return Future.value();
    return _folderCoversLoad ??= _loadFolderCovers();
  }

  Future<void> _loadFolderCovers() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(_folderCoversStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        if (entry.value is! Map) continue;
        final value = Map<String, dynamic>.from(entry.value as Map);
        _folderCovers[entry.key.toString()] = {
          'coverPath': value['coverPath']?.toString(),
          'coverData': value['coverData']?.toString(),
        };
      }
    } catch (_) {
    } finally {
      _folderCoversLoaded = true;
      _folderCoversLoad = null;
    }
  }

  Future<void> _saveFolderCovers() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        _folderCoversStorageKey,
        jsonEncode(_folderCovers),
      );
    } catch (_) {}
  }

  Future<void> updateFolderCover(
    String folderPath, {
    String? coverPath,
    String? coverData,
  }) async {
    await _ensureFolderCoversLoaded();
    _folderCovers[folderPath] = {
      'coverPath': coverPath,
      'coverData': coverData,
    };
    await _saveFolderCovers();
    folderPlaylists.value = folderPlaylists.value
        .map(
          (folder) => folder.path == folderPath
              ? DeviceFolderPlaylist(
                  name: folder.name,
                  path: folder.path,
                  tracks: folder.tracks,
                  coverPath: coverPath,
                  coverData: coverData,
                )
              : folder,
        )
        .toList();
  }

  Future<File> _cacheFile() async {
    if (_cacheFileRef != null) return _cacheFileRef!;
    final dir = await getApplicationDocumentsDirectory();
    _cacheFileRef = File(p.join(dir.path, 'harmony_tracks_cache.json'));
    return _cacheFileRef!;
  }

  List<LocalTrack> _decodeCache(String raw) {
    final data = jsonDecode(raw) as List;
    return uniqueTracksByPath(
      data.whereType<Map>().map(
        (e) => LocalTrack(
          path: e['path']?.toString() ?? '',
          title: e['title']?.toString() ?? '',
          artist: e['artist']?.toString() ?? '',
          album: e['album']?.toString() ?? '',
          durationMs: (e['durationMs'] as num?)?.toInt() ?? 0,
          coverPath: e['coverPath']?.toString(),
          modifiedAt: e['modifiedAt'] is num
              ? DateTime.fromMillisecondsSinceEpoch(
                  (e['modifiedAt'] as num).toInt(),
                )
              : null,
        ),
      ),
    );
  }

  String _encodeCache(List<LocalTrack> tracks) {
    return jsonEncode(
      tracks
          .map(
            (t) => {
              'path': t.path,
              'title': t.title,
              'artist': t.artist,
              'album': t.album,
              'durationMs': t.durationMs,
              'coverPath': t.coverPath,
              'modifiedAt': t.modifiedAt?.millisecondsSinceEpoch,
            },
          )
          .toList(),
    );
  }

  Future<void> _saveCache(List<LocalTrack> tracks) async {
    try {
      final f = await _cacheFile();
      await f.writeAsString(_encodeCache(tracks));
    } catch (_) {}
  }

  void _refreshInBackground() {
    if (_inflight != null) return;
    _inflight = _doScan();
    _inflight!
        .then((result) async {
          _cached = result;
          libraryTracks.value = result;
          _inflight = null;
          await _saveCache(result);
        })
        .catchError((_) {
          _inflight = null;
        });
  }

  Future<List<LocalTrack>> scan() async {
    if (_cached != null) return _cached!;
    if (_inflight != null) return _inflight!;
    // Try disk cache first for instant load.
    try {
      final f = await _cacheFile();
      if (await f.exists()) {
        final raw = await f.readAsString();
        final tracks = _decodeCache(raw);
        if (tracks.isNotEmpty) {
          _cached = tracks;
          libraryTracks.value = tracks;
          _refreshInBackground();
          return tracks;
        }
      }
    } catch (_) {}
    if (_cached != null) return _cached!;
    if (_inflight != null) return _inflight!;
    _inflight = _doScan();
    final result = await _inflight!;
    _cached = result;
    _inflight = null;
    libraryTracks.value = result;
    await _saveCache(result);
    return result;
  }

  Future<List<LocalTrack>> refresh() async {
    final pending = _inflight;
    if (pending != null) return pending;

    final future = _doScan();
    _inflight = future;
    try {
      final result = await future;
      _cached = result;
      libraryTracks.value = result;
      await _saveCache(result);
      return result;
    } finally {
      if (identical(_inflight, future)) _inflight = null;
    }
  }

  Future<List<LocalTrack>> _doScan() async {
    try {
      await _ensureFolderCoversLoaded();
      final files = <File>[];
      final folderNames = <String, String>{};
      final folderTracks = <String, List<LocalTrack>>{};
      final folderByTrackPath = <String, String>{};
      for (final root in _roots) {
        final dir = Directory(root);
        if (!await dir.exists()) continue;

        try {
          await for (final entity in dir.list(followLinks: false)) {
            if (entity is Directory) {
              folderNames[entity.path] = p.basename(entity.path);
              folderTracks[entity.path] = [];
            }
          }
          await for (final entity in dir.list(
            recursive: true,
            followLinks: false,
          )) {
            if (entity is File) {
              final ext = p.extension(entity.path).toLowerCase();
              if (!_audioExtensions.contains(ext)) continue;
              files.add(entity);
              final pathParts = p.split(p.relative(entity.path, from: root));
              if (pathParts.length > 1) {
                final folderPath = p.join(root, pathParts.first);
                if (folderTracks.containsKey(folderPath)) {
                  folderByTrackPath[entity.path] = folderPath;
                }
              }
            }
          }
        } catch (_) {}
      }

      final modifiedAtByPath = <String, DateTime>{};
      for (final file in files) {
        try {
          modifiedAtByPath[file.path] = await file.lastModified();
        } catch (_) {
          modifiedAtByPath[file.path] = DateTime.fromMillisecondsSinceEpoch(0);
        }
      }
      files.sort(
        (a, b) =>
            modifiedAtByPath[b.path]!.compareTo(modifiedAtByPath[a.path]!),
      );

      final tracks = <LocalTrack>[];
      for (final file in files) {
        LocalTrack track;
        try {
          final meta = metadata.readMetadata(file, getImage: true);
          String? coverPath;
          if (meta.pictures.isNotEmpty) {
            final tempDir = await getTemporaryDirectory();
            final coverFile = File(
              p.join(tempDir.path, 'cover_${file.uri.pathSegments.last}.jpg'),
            );
            await coverFile.writeAsBytes(
              meta.pictures.first.bytes,
              flush: true,
            );
            coverPath = coverFile.path;
          }
          track = LocalTrack(
            path: file.path,
            title: (meta.title != null && meta.title!.trim().isNotEmpty)
                ? TrackTextCleaner.cleanTitle(meta.title!)
                : TrackTextCleaner.cleanTitle(
                    p.basenameWithoutExtension(file.path),
                  ),
            artist: (meta.artist != null && meta.artist!.trim().isNotEmpty)
                ? TrackTextCleaner.cleanArtist(meta.artist!)
                : 'Unknown artist',
            album: meta.album ?? '',
            durationMs: meta.duration?.inMilliseconds ?? 0,
            coverPath: coverPath,
            modifiedAt: modifiedAtByPath[file.path],
          );
        } catch (_) {
          track = LocalTrack(
            path: file.path,
            title: TrackTextCleaner.cleanTitle(
              p.basenameWithoutExtension(file.path),
            ),
            artist: 'Unknown artist',
            modifiedAt: modifiedAtByPath[file.path],
          );
        }
        tracks.add(track);
        final folderPath = folderByTrackPath[file.path];
        if (folderPath != null) folderTracks[folderPath]?.add(track);
      }

      folderPlaylists.value =
          folderNames.entries
              .map(
                (entry) => DeviceFolderPlaylist(
                  name: entry.value,
                  path: entry.key,
                  tracks: sortTracksAlphabetically(
                    uniqueTracksByPath(folderTracks[entry.key] ?? const []),
                  ),
                  coverPath: _folderCovers[entry.key]?['coverPath'],
                  coverData: _folderCovers[entry.key]?['coverData'],
                ),
              )
              .toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            );

      return uniqueTracksByPath(tracks);
    } catch (_) {
      return [];
    }
  }
}
