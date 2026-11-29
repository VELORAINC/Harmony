import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'audio_metadata_reader_stub.dart'
    if (dart.library.io) 'package:audio_metadata_reader/audio_metadata_reader.dart'
    as metadata;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/local_track.dart';
import 'track_text_cleaner.dart';

class LocalMusicService {
  LocalMusicService._();
  static final instance = LocalMusicService._();

  List<LocalTrack>? _cached;
  Future<List<LocalTrack>>? _inflight;
  final libraryTracks = ValueNotifier<List<LocalTrack>>(const []);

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
      final roots = <String>[
        '/home/saaarmyx/Music/Harmony',
        '/storage/emulated/0/Music/Harmony',
      ];

      final files = <File>[];
      for (final root in roots) {
        final dir = Directory(root);
        if (!await dir.exists()) continue;
        await for (final entity in dir.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is File) {
            final ext = p.extension(entity.path).toLowerCase();
            if (_audioExtensions.contains(ext)) files.add(entity);
          }
        }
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
          tracks.add(
            LocalTrack(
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
            ),
          );
        } catch (_) {
          tracks.add(
            LocalTrack(
              path: file.path,
              title: TrackTextCleaner.cleanTitle(
                p.basenameWithoutExtension(file.path),
              ),
              artist: 'Unknown artist',
              modifiedAt: modifiedAtByPath[file.path],
            ),
          );
        }
      }

      return uniqueTracksByPath(tracks);
    } catch (_) {
      return [];
    }
  }
}
