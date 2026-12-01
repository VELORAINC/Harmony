import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'audio_metadata_reader_stub.dart'
    if (dart.library.io) 'package:audio_metadata_reader/audio_metadata_reader.dart'
    as metadata;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/local_track.dart';
import 'favorites_store.dart';
import 'player_service.dart';
import 'playlists_store.dart';
import 'recent_tracks_service.dart';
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
  static const _folderTracksStorageKey = 'harmony_device_folder_tracks';
  static const _fileManagementChannel = MethodChannel(
    'com.velora.harmony/file_management',
  );
  List<LocalTrack>? _cached;
  Future<List<LocalTrack>>? _inflight;
  final libraryTracks = ValueNotifier<List<LocalTrack>>(const []);
  final folderPlaylists = ValueNotifier<List<DeviceFolderPlaylist>>(const []);
  final Map<String, Map<String, String?>> _folderCovers = {};
  final Map<String, Map<String, LocalTrack>> _folderTrackAssociations = {};
  bool _folderCoversLoaded = false;
  Future<void>? _folderCoversLoad;
  bool _folderTrackAssociationsLoaded = false;
  Future<void>? _folderTrackAssociationsLoad;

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

  Future<void> _ensureFolderTrackAssociationsLoaded() {
    if (_folderTrackAssociationsLoaded) return Future.value();
    return _folderTrackAssociationsLoad ??= _loadFolderTrackAssociations();
  }

  Future<void> _loadFolderTrackAssociations() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(_folderTracksStorageKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        if (entry.value is! List) continue;
        final tracks = <String, LocalTrack>{};
        for (final value in entry.value as List) {
          if (value is! Map) continue;
          final track = _trackFromJson(Map<String, dynamic>.from(value));
          if (isLocalTrackPath(track.path)) {
            tracks[trackPathKey(track.path)] = track;
          }
        }
        _folderTrackAssociations[entry.key.toString()] = tracks;
      }
    } catch (_) {
    } finally {
      _folderTrackAssociationsLoaded = true;
      _folderTrackAssociationsLoad = null;
    }
  }

  Future<bool> _saveFolderTrackAssociations() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      return await preferences.setString(
        _folderTracksStorageKey,
        jsonEncode(
          _folderTrackAssociations.map(
            (folderPath, tracks) =>
                MapEntry(folderPath, tracks.values.map(_trackToJson).toList()),
          ),
        ),
      );
    } catch (_) {
      return false;
    }
  }

  Map<String, dynamic> _trackToJson(LocalTrack track) => {
    'path': track.path,
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'durationMs': track.durationMs,
    'coverPath': track.coverPath,
    'modifiedAt': track.modifiedAt?.millisecondsSinceEpoch,
  };

  LocalTrack _trackFromJson(Map<String, dynamic> data) => LocalTrack(
    path: data['path']?.toString() ?? '',
    title: data['title']?.toString() ?? '',
    artist: data['artist']?.toString() ?? '',
    album: data['album']?.toString() ?? '',
    durationMs: (data['durationMs'] as num?)?.toInt() ?? 0,
    coverPath: data['coverPath']?.toString(),
    modifiedAt: data['modifiedAt'] is num
        ? DateTime.fromMillisecondsSinceEpoch(
            (data['modifiedAt'] as num).toInt(),
          )
        : null,
  );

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

  Map<String, List<LocalTrack>> _groupTracksByFolder(
    Iterable<LocalTrack> tracks,
    Iterable<String> folderPaths,
  ) {
    final grouped = {
      for (final folderPath in folderPaths) folderPath: <LocalTrack>[],
    };
    for (final track in tracks) {
      for (final root in _roots) {
        final pathParts = p.split(p.relative(track.path, from: root));
        if (pathParts.length < 2) continue;
        final folderPath = p.join(root, pathParts.first);
        final folderTracks = grouped[folderPath];
        if (folderTracks == null) continue;
        folderTracks.add(track);
        break;
      }
    }
    return grouped;
  }

  void _publishFolderPlaylists(
    Map<String, String> folderNames,
    Map<String, List<LocalTrack>> folderTracks,
  ) {
    for (final entry in folderNames.entries) {
      folderTracks.putIfAbsent(entry.key, () => []);
      folderTracks[entry.key]!.addAll(
        _folderTrackAssociations[entry.key]?.values ?? const [],
      );
    }
    final playlists =
        folderNames.entries
            .where(
              (entry) =>
                  entry.value.trim().toUpperCase() != 'LOCAL' &&
                  entry.value.trim().toUpperCase() != 'FAVORITES',
            )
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
    folderPlaylists.value = playlists;
    FavoritesStore.instance.setAutomaticFavorites(
      folderNames.entries
          .where((entry) => entry.value.trim().toUpperCase() == 'FAVORITES')
          .expand((entry) => folderTracks[entry.key] ?? const <LocalTrack>[]),
    );
  }

  Future<void> _publishCachedFolderPlaylists(List<LocalTrack> tracks) async {
    await _ensureFolderCoversLoaded();
    await _ensureFolderTrackAssociationsLoaded();
    final folderNames = <String, String>{};
    for (final root in _roots) {
      final dir = Directory(root);
      if (!await dir.exists()) continue;
      try {
        await for (final entity in dir.list(followLinks: false)) {
          if (entity is Directory) {
            folderNames[entity.path] = p.basename(entity.path);
          }
        }
      } catch (_) {}
    }
    _publishFolderPlaylists(
      folderNames,
      _groupTracksByFolder(tracks, folderNames.keys),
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
          await _publishCachedFolderPlaylists(tracks);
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

  Future<List<LocalTrack>> scanLocalTracks() async {
    var tracks = await scan();
    final refresh = _inflight;
    if (refresh != null) tracks = await refresh;
    return sortTracksAlphabetically(
      tracks.where(
        (track) =>
            _roots.any((root) => p.isWithin(p.join(root, 'LOCAL'), track.path)),
      ),
    );
  }

  Future<void> _updateTrackReferences(
    LocalTrack oldTrack,
    LocalTrack newTrack, {
    required Set<String> folderPaths,
    required String destinationFolderPath,
  }) async {
    final oldPathKey = trackPathKey(oldTrack.path);
    final replacements = {oldPathKey: newTrack};
    await PlaylistsStore.instance.replaceTrackPaths(replacements);
    await FavoritesStore.instance.replaceTrackPaths(replacements);
    PlayerService.instance.replaceTrackPaths(replacements);
    RecentTracksService.instance.replaceTrackPaths(replacements);
    final currentTracks = _cached ?? libraryTracks.value;
    final containsTrack = currentTracks.any(
      (cachedTrack) => trackPathKey(cachedTrack.path) == oldPathKey,
    );
    _cached = uniqueTracksByPath([
      ...currentTracks.map(
        (cachedTrack) => trackPathKey(cachedTrack.path) == oldPathKey
            ? newTrack
            : cachedTrack,
      ),
      if (!containsTrack) newTrack,
    ]);
    libraryTracks.value = _cached!;
    await _saveCache(_cached!);
    final destinationIsLocal =
        p.basename(destinationFolderPath).toUpperCase() == 'LOCAL';
    final updatedFolders = folderPlaylists.value.map((folder) {
      final updatedTracks = <LocalTrack>[
        for (final folderTrack in folder.tracks)
          if (trackPathKey(folderTrack.path) != oldPathKey) folderTrack,
        if (folderPaths.contains(folder.path) ||
            (!destinationIsLocal && folder.path == destinationFolderPath))
          newTrack,
      ];
      return DeviceFolderPlaylist(
        name: folder.name,
        path: folder.path,
        tracks: uniqueTracksByPath(updatedTracks),
        coverPath: folder.coverPath,
        coverData: folder.coverData,
      );
    }).toList();
    if (!destinationIsLocal &&
        !updatedFolders.any((folder) => folder.path == destinationFolderPath)) {
      updatedFolders.add(
        DeviceFolderPlaylist(
          name: p.basename(destinationFolderPath),
          path: destinationFolderPath,
          tracks: [newTrack],
        ),
      );
    }
    folderPlaylists.value = updatedFolders;
  }

  Future<LocalTrack> prepareTrackForPlaylistAddition(
    LocalTrack track, {
    String? addToFolderPath,
    bool preserveFavoriteMembership = true,
  }) async {
    final scanInProgress = _inflight;
    if (scanInProgress != null) await scanInProgress;
    await _ensureFolderTrackAssociationsLoaded();
    final pathKey = trackPathKey(track.path);
    final folderPaths = <String>{
      for (final folder in folderPlaylists.value)
        if (folder.tracks.any(
          (folderTrack) => trackPathKey(folderTrack.path) == pathKey,
        ))
          folder.path,
      for (final entry in _folderTrackAssociations.entries)
        if (entry.value.containsKey(pathKey)) entry.key,
    };
    if (addToFolderPath != null) folderPaths.add(addToFolderPath);
    String? sourceFolderPath;
    for (final root in _roots) {
      if (!p.isWithin(root, track.path)) continue;
      final pathParts = p.split(p.relative(track.path, from: root));
      sourceFolderPath = root;
      if (pathParts.length > 1) {
        sourceFolderPath = p.join(root, pathParts.first);
        folderPaths.add(sourceFolderPath);
      }
      break;
    }
    final sourceIsFavorites =
        p.basename(sourceFolderPath ?? '').toUpperCase() == 'FAVORITES';
    if (!preserveFavoriteMembership) {
      folderPaths.removeWhere(
        (folderPath) => p.basename(folderPath).toUpperCase() == 'FAVORITES',
      );
    }
    final sourceIsLocal = _roots.any(
      (root) => p.isWithin(p.join(root, 'LOCAL'), track.path),
    );
    if (sourceIsLocal) {
      if (!preserveFavoriteMembership) {
        final previousAssociations = _folderTrackAssociations.map(
          (path, associatedTracks) =>
              MapEntry(path, Map<String, LocalTrack>.of(associatedTracks)),
        );
        for (final entry in _folderTrackAssociations.entries) {
          if (p.basename(entry.key).toUpperCase() == 'FAVORITES') {
            entry.value.remove(pathKey);
          }
        }
        if (!await _saveFolderTrackAssociations()) {
          _folderTrackAssociations
            ..clear()
            ..addAll(previousAssociations);
          return track;
        }
        FavoritesStore.instance.removeAutomaticFavorite(track);
      }
      if (addToFolderPath != null) {
        final previousTrack =
            _folderTrackAssociations[addToFolderPath]?[pathKey];
        _folderTrackAssociations.putIfAbsent(
          addToFolderPath,
          () => {},
        )[pathKey] = track;
        if (await _saveFolderTrackAssociations()) {
          final folders = {
            for (final folder in folderPlaylists.value)
              folder.path: folder.name,
          };
          folders[addToFolderPath] = p.basename(addToFolderPath);
          final folderTracks = {
            for (final folder in folderPlaylists.value)
              folder.path: folder.tracks.toList(),
          };
          folderTracks.putIfAbsent(addToFolderPath, () => []);
          _publishFolderPlaylists(folders, folderTracks);
        } else {
          final associations = _folderTrackAssociations[addToFolderPath];
          if (previousTrack == null) {
            associations?.remove(pathKey);
          } else {
            associations?[pathKey] = previousTrack;
          }
        }
      }
      return track;
    }
    if ((!sourceIsFavorites && folderPaths.length <= 2) ||
        sourceFolderPath == null) {
      return track;
    }

    final localFolderPath = p.join(p.dirname(sourceFolderPath), 'LOCAL');
    final localDirectory = Directory(localFolderPath);
    if (!Platform.isAndroid) {
      try {
        await localDirectory.create(recursive: true);
      } catch (_) {
        return track;
      }
    }
    final source = File(track.path);
    final destination = await _availableLocalDestination(
      localDirectory,
      source,
    );
    final localFile = await _moveFile(source, destination);
    if (localFile == null) return track;
    final localTrack = LocalTrack(
      path: localFile.path,
      title: track.title,
      artist: track.artist,
      album: track.album,
      durationMs: track.durationMs,
      coverPath: track.coverPath,
      modifiedAt: track.modifiedAt,
    );

    final previousAssociations = _folderTrackAssociations.map(
      (path, associatedTracks) =>
          MapEntry(path, Map<String, LocalTrack>.of(associatedTracks)),
    );
    for (final association in _folderTrackAssociations.values) {
      association.remove(pathKey);
    }
    for (final folderPath in folderPaths) {
      if (p.basename(folderPath) == 'LOCAL') continue;
      _folderTrackAssociations.putIfAbsent(
        folderPath,
        () => {},
      )[trackPathKey(localTrack.path)] = localTrack;
    }
    if (!await _saveFolderTrackAssociations()) {
      _folderTrackAssociations
        ..clear()
        ..addAll(previousAssociations);
      await _moveFile(localFile, source);
      return track;
    }

    await _updateTrackReferences(
      track,
      localTrack,
      folderPaths: folderPaths,
      destinationFolderPath: localFolderPath,
    );
    if (!preserveFavoriteMembership) {
      FavoritesStore.instance.removeAutomaticFavorite(localTrack);
    }
    return localTrack;
  }

  Future<LocalTrack?> moveTrackToLocal(
    LocalTrack track, {
    bool preserveFavoriteMembership = true,
    String? removeFromFolderPath,
  }) async {
    final scanInProgress = _inflight;
    if (scanInProgress != null) await scanInProgress;
    await _ensureFolderTrackAssociationsLoaded();
    final favorites = FavoritesStore.instance;
    await favorites.ready;

    String? rootPath;
    for (final root in _roots) {
      if (p.isWithin(root, track.path)) {
        rootPath = root;
        break;
      }
    }
    if (rootPath == null) return null;

    final localFolderPath = p.join(rootPath, 'LOCAL');
    final pathKey = trackPathKey(track.path);
    if (p.isWithin(localFolderPath, track.path)) {
      final foldersToRemove = <String>{
        ?removeFromFolderPath,
        if (!preserveFavoriteMembership)
          for (final folderPath in _folderTrackAssociations.keys)
            if (p.basename(folderPath).toUpperCase() == 'FAVORITES') folderPath,
      };
      if (foldersToRemove.isNotEmpty) {
        final previousAssociations = _folderTrackAssociations.map(
          (path, associatedTracks) =>
              MapEntry(path, Map<String, LocalTrack>.of(associatedTracks)),
        );
        for (final folderPath in foldersToRemove) {
          _folderTrackAssociations[folderPath]?.remove(pathKey);
        }
        if (!await _saveFolderTrackAssociations()) {
          _folderTrackAssociations
            ..clear()
            ..addAll(previousAssociations);
          return null;
        }
        folderPlaylists.value = folderPlaylists.value.map((folder) {
          if (!foldersToRemove.contains(folder.path)) return folder;
          return DeviceFolderPlaylist(
            name: folder.name,
            path: folder.path,
            tracks: folder.tracks
                .where(
                  (folderTrack) => trackPathKey(folderTrack.path) != pathKey,
                )
                .toList(),
            coverPath: folder.coverPath,
            coverData: folder.coverData,
          );
        }).toList();
      }
      if (!preserveFavoriteMembership) {
        favorites.removeAutomaticFavorite(track);
      }
      return track;
    }

    final localDirectory = Directory(localFolderPath);
    if (!Platform.isAndroid) {
      try {
        await localDirectory.create(recursive: true);
      } catch (_) {
        return null;
      }
    }
    final source = File(track.path);
    final destination = await _availableLocalDestination(
      localDirectory,
      source,
    );
    final movedFile = await _moveFile(source, destination);
    if (movedFile == null) return null;

    final localTrack = LocalTrack(
      path: movedFile.path,
      title: track.title,
      artist: track.artist,
      album: track.album,
      durationMs: track.durationMs,
      coverPath: track.coverPath,
      modifiedAt: track.modifiedAt,
    );
    final favoriteFolderPaths = <String>{};
    if (preserveFavoriteMembership) {
      for (final entry in _folderTrackAssociations.entries) {
        if (p.basename(entry.key).toUpperCase() == 'FAVORITES' &&
            entry.value.containsKey(pathKey)) {
          favoriteFolderPaths.add(entry.key);
        }
      }
      if (favorites.isFavorite(track)) {
        final favoritesFolderPath = p.join(rootPath, 'FAVORITES');
        if (p.isWithin(favoritesFolderPath, track.path)) {
          favoriteFolderPaths.add(favoritesFolderPath);
        }
      }
    }

    final previousAssociations = _folderTrackAssociations.map(
      (path, associatedTracks) =>
          MapEntry(path, Map<String, LocalTrack>.of(associatedTracks)),
    );
    for (final association in _folderTrackAssociations.values) {
      association.remove(pathKey);
    }
    for (final folderPath in favoriteFolderPaths) {
      _folderTrackAssociations.putIfAbsent(
        folderPath,
        () => {},
      )[trackPathKey(localTrack.path)] = localTrack;
    }
    if (!await _saveFolderTrackAssociations()) {
      _folderTrackAssociations
        ..clear()
        ..addAll(previousAssociations);
      await _moveFile(movedFile, source);
      return null;
    }

    await _updateTrackReferences(
      track,
      localTrack,
      folderPaths: favoriteFolderPaths,
      destinationFolderPath: localFolderPath,
    );
    if (!preserveFavoriteMembership) {
      favorites.removeAutomaticFavorite(localTrack);
    }
    return localTrack;
  }

  Future<void> toggleFavorite(LocalTrack track) async {
    final favorites = FavoritesStore.instance;
    await favorites.ready;
    if (!favorites.isAutomaticFavorite(track)) {
      favorites.toggle(track);
      return;
    }

    final updatedTrack = await prepareTrackForPlaylistAddition(
      track,
      preserveFavoriteMembership: false,
    );
    if (!favorites.isAutomaticFavorite(updatedTrack)) {
      favorites.remove(updatedTrack);
    }
  }

  Future<bool> addTrackToDeviceFolder(
    LocalTrack track,
    String folderPath,
  ) async {
    final scanInProgress = _inflight;
    if (scanInProgress != null) await scanInProgress;
    await _ensureFolderTrackAssociationsLoaded();
    if (!await Directory(folderPath).exists() ||
        !_roots.any((root) => p.isWithin(root, folderPath))) {
      return false;
    }
    final pathKey = trackPathKey(track.path);
    final folderPaths = <String>{
      for (final folder in folderPlaylists.value)
        if (folder.tracks.any(
          (folderTrack) => trackPathKey(folderTrack.path) == pathKey,
        ))
          folder.path,
      for (final entry in _folderTrackAssociations.entries)
        if (entry.value.containsKey(pathKey)) entry.key,
      folderPath,
    };
    String? sourceFolderPath;
    for (final root in _roots) {
      if (!p.isWithin(root, track.path)) continue;
      final pathParts = p.split(p.relative(track.path, from: root));
      sourceFolderPath = root;
      if (pathParts.length > 1) {
        sourceFolderPath = p.join(root, pathParts.first);
        folderPaths.add(sourceFolderPath);
      }
      break;
    }
    if (sourceFolderPath == folderPath) return true;

    final preparedTrack = await prepareTrackForPlaylistAddition(
      track,
      addToFolderPath: folderPath,
    );
    if (preparedTrack.path != track.path ||
        p.basename(sourceFolderPath ?? '') == 'LOCAL') {
      if (p.basename(sourceFolderPath ?? '') == 'LOCAL') {
        return _folderTrackAssociations[folderPath]?.containsKey(pathKey) ??
            false;
      }
      return true;
    }
    if (folderPaths.length > 2 || sourceFolderPath == null) return false;

    final source = File(track.path);
    final destination = await _availableLocalDestination(
      Directory(folderPath),
      source,
    );
    final movedFile = await _moveFile(source, destination);
    if (movedFile == null) return false;
    final movedTrack = LocalTrack(
      path: movedFile.path,
      title: track.title,
      artist: track.artist,
      album: track.album,
      durationMs: track.durationMs,
      coverPath: track.coverPath,
      modifiedAt: track.modifiedAt,
    );

    final previousAssociations = _folderTrackAssociations.map(
      (path, associatedTracks) =>
          MapEntry(path, Map<String, LocalTrack>.of(associatedTracks)),
    );
    for (final association in _folderTrackAssociations.values) {
      association.remove(pathKey);
    }
    if (!await _saveFolderTrackAssociations()) {
      _folderTrackAssociations
        ..clear()
        ..addAll(previousAssociations);
      await _moveFile(movedFile, source);
      return false;
    }
    await _updateTrackReferences(
      track,
      movedTrack,
      folderPaths: {folderPath},
      destinationFolderPath: folderPath,
    );
    return true;
  }

  Future<String> _contentFingerprint(File file) async {
    final size = await file.length();
    final digest = await sha256.bind(file.openRead()).first;
    return '$size:$digest';
  }

  Future<bool> _filesHaveIdenticalContents(File first, File second) async {
    RandomAccessFile? firstHandle;
    RandomAccessFile? secondHandle;
    try {
      if (await first.length() != await second.length()) return false;
      firstHandle = await first.open();
      secondHandle = await second.open();
      while (true) {
        final firstChunk = await firstHandle.read(64 * 1024);
        final secondChunk = await secondHandle.read(64 * 1024);
        if (firstChunk.length != secondChunk.length) return false;
        if (firstChunk.isEmpty) return true;
        for (var index = 0; index < firstChunk.length; index++) {
          if (firstChunk[index] != secondChunk[index]) return false;
        }
      }
    } catch (_) {
      return false;
    } finally {
      await firstHandle?.close();
      await secondHandle?.close();
    }
  }

  Future<File?> _moveFile(File source, File destination) async {
    if (Platform.isAndroid) {
      try {
        final moved = await _fileManagementChannel.invokeMethod<bool?>(
          'moveAudioFile',
          {'sourcePath': source.path, 'destinationPath': destination.path},
        );
        if (moved == true && await destination.exists()) return destination;
        if (moved == false) return null;
      } catch (_) {
        return null;
      }
    }
    try {
      return await source.rename(destination.path);
    } catch (_) {
      try {
        await source.copy(destination.path);
        if (!await _filesHaveIdenticalContents(source, destination)) {
          await destination.delete();
          return null;
        }
        await source.delete();
        return destination;
      } catch (_) {
        if (await destination.exists()) {
          try {
            await destination.delete();
          } catch (_) {}
        }
        return null;
      }
    }
  }

  Future<bool> _deleteDuplicateFiles(List<File> files) async {
    final existingFiles = <File>[];
    for (final file in files) {
      if (await file.exists()) existingFiles.add(file);
    }
    if (existingFiles.isEmpty) return true;

    if (Platform.isAndroid) {
      try {
        final deleted = await _fileManagementChannel.invokeMethod<bool?>(
          'deleteAudioFiles',
          {'paths': existingFiles.map((file) => file.path).toList()},
        );
        if (deleted != null) {
          return deleted &&
              (await Future.wait(existingFiles.map((file) => file.exists())))
                  .every((exists) => !exists);
        }
      } catch (_) {
        return false;
      }
    }

    for (final file in existingFiles) {
      try {
        await file.delete();
      } catch (_) {
        return false;
      }
      if (await file.exists()) return false;
    }
    return true;
  }

  Future<File> _availableLocalDestination(
    Directory localDirectory,
    File source,
  ) async {
    final extension = p.extension(source.path);
    final name = p.basenameWithoutExtension(source.path);
    var candidate = File(p.join(localDirectory.path, p.basename(source.path)));
    var suffix = 2;
    while (await candidate.exists()) {
      candidate = File(
        p.join(localDirectory.path, '$name ($suffix)$extension'),
      );
      suffix++;
    }
    return candidate;
  }

  Future<void> _deduplicateTracks(
    List<LocalTrack> tracks,
    Map<String, String> folderByTrackPath,
    Map<String, String> folderNames,
  ) async {
    final tracksBySize = <int, List<LocalTrack>>{};
    for (final track in tracks) {
      final folderPath = folderByTrackPath[track.path];
      if (folderPath == null) continue;
      try {
        final file = File(track.path);
        final size = await file.length();
        tracksBySize.putIfAbsent(size, () => []).add(track);
      } catch (_) {}
    }

    final tracksByFingerprint = <String, List<LocalTrack>>{};
    for (final sameSizeTracks in tracksBySize.values) {
      if (sameSizeTracks.length < 2 ||
          sameSizeTracks
                  .map((track) => folderByTrackPath[track.path])
                  .whereType<String>()
                  .toSet()
                  .length <
              2) {
        continue;
      }
      for (final track in sameSizeTracks) {
        try {
          final fingerprint = await _contentFingerprint(File(track.path));
          tracksByFingerprint.putIfAbsent(fingerprint, () => []).add(track);
        } catch (_) {}
      }
    }

    final replacements = <String, LocalTrack>{};
    for (final candidates in tracksByFingerprint.values) {
      if (candidates.length < 2) continue;
      final identicalGroups = <List<LocalTrack>>[];
      for (final candidate in candidates) {
        List<LocalTrack>? matchingGroup;
        for (final group in identicalGroups) {
          if (await _filesHaveIdenticalContents(
            File(group.first.path),
            File(candidate.path),
          )) {
            matchingGroup = group;
            break;
          }
        }
        if (matchingGroup == null) {
          identicalGroups.add([candidate]);
        } else {
          matchingGroup.add(candidate);
        }
      }

      for (final group in identicalGroups) {
        if (group.length < 2) continue;
        final folderPaths = <String>{
          for (final track in group)
            if (folderByTrackPath[track.path] != null)
              folderByTrackPath[track.path]!,
        };
        final groupPathKeys = group.map((track) => trackPathKey(track.path));
        for (final association in _folderTrackAssociations.entries) {
          if (association.value.keys.any(groupPathKeys.toSet().contains)) {
            folderPaths.add(association.key);
          }
        }
        if (folderPaths.length < 2) continue;

        group.sort((a, b) {
          final aIsLocal =
              p.basename(folderByTrackPath[a.path] ?? '').toUpperCase() ==
              'LOCAL';
          final bIsLocal =
              p.basename(folderByTrackPath[b.path] ?? '').toUpperCase() ==
              'LOCAL';
          if (aIsLocal != bIsLocal) return aIsLocal ? -1 : 1;
          final modifiedComparison = (b.modifiedAt?.millisecondsSinceEpoch ?? 0)
              .compareTo(a.modifiedAt?.millisecondsSinceEpoch ?? 0);
          return modifiedComparison != 0
              ? modifiedComparison
              : a.path.compareTo(b.path);
        });

        final keeper = group.first;
        final keeperFolder = folderByTrackPath[keeper.path];
        if (keeperFolder == null) continue;
        final localFolderPath = p.join(p.dirname(keeperFolder), 'LOCAL');
        final localDirectory = Directory(localFolderPath);
        if (!Platform.isAndroid) {
          try {
            await localDirectory.create(recursive: true);
          } catch (_) {
            continue;
          }
        }
        folderNames[localFolderPath] = 'LOCAL';

        var localFile = File(keeper.path);
        final alreadyLocal = p.basename(keeperFolder) == 'LOCAL';
        if (!alreadyLocal) {
          final destination = await _availableLocalDestination(
            localDirectory,
            localFile,
          );
          final movedFile = await _moveFile(localFile, destination);
          if (movedFile == null) continue;
          localFile = movedFile;
        }

        final localTrack = LocalTrack(
          path: localFile.path,
          title: keeper.title,
          artist: keeper.artist,
          album: keeper.album,
          durationMs: keeper.durationMs,
          coverPath: keeper.coverPath,
          modifiedAt: keeper.modifiedAt,
        );
        final previousAssociations = _folderTrackAssociations.map(
          (path, associatedTracks) =>
              MapEntry(path, Map<String, LocalTrack>.of(associatedTracks)),
        );
        final oldPathKeys = group
            .map((track) => trackPathKey(track.path))
            .toSet();
        for (final association in _folderTrackAssociations.values) {
          association.removeWhere((path, _) => oldPathKeys.contains(path));
        }
        for (final folderPath in folderPaths) {
          if (p.basename(folderPath) == 'LOCAL') continue;
          _folderTrackAssociations.putIfAbsent(
            folderPath,
            () => {},
          )[trackPathKey(localTrack.path)] = localTrack;
        }

        if (!await _saveFolderTrackAssociations()) {
          _folderTrackAssociations
            ..clear()
            ..addAll(previousAssociations);
          if (!alreadyLocal) {
            await _moveFile(localFile, File(keeper.path));
          }
          continue;
        }

        final duplicateFiles = group
            .skip(1)
            .map((track) => File(track.path))
            .toList();
        var contentsStillMatch = true;
        for (final duplicateFile in duplicateFiles) {
          if (!await duplicateFile.exists() ||
              !await _filesHaveIdenticalContents(localFile, duplicateFile)) {
            contentsStillMatch = false;
            break;
          }
        }
        if (!contentsStillMatch ||
            !await _deleteDuplicateFiles(duplicateFiles)) {
          _folderTrackAssociations
            ..clear()
            ..addAll(previousAssociations);
          await _saveFolderTrackAssociations();
          if (!alreadyLocal) {
            await _moveFile(localFile, File(keeper.path));
          }
          continue;
        }

        for (final track in group) {
          replacements[trackPathKey(track.path)] = localTrack;
        }
        await PlaylistsStore.instance.replaceTrackPaths(replacements);
        await FavoritesStore.instance.replaceTrackPaths(replacements);
        PlayerService.instance.replaceTrackPaths(replacements);
        RecentTracksService.instance.replaceTrackPaths(replacements);

        tracks.removeWhere(
          (track) => oldPathKeys.contains(trackPathKey(track.path)),
        );
        tracks.add(localTrack);
        folderByTrackPath
          ..removeWhere((path, _) => oldPathKeys.contains(trackPathKey(path)))
          ..[localTrack.path] = localFolderPath;
      }
    }
  }

  void _appendArtist(List<String> artists, dynamic value) {
    if (value is Iterable) {
      for (final artist in value) {
        _appendArtist(artists, artist);
      }
      return;
    }
    final artist = value?.toString().trim();
    if (artist == null || artist.isEmpty) return;
    if (artists.every(
      (existing) => existing.toLowerCase() != artist.toLowerCase(),
    )) {
      artists.add(artist);
    }
  }

  String _readArtist(File file, dynamic genericMetadata) {
    final artists = <String>[];
    final extension = p.extension(file.path).toLowerCase();
    try {
      final reader = file.openSync();
      try {
        if (extension == '.mp3') {
          final parsed = metadata.MP3Parser().parse(reader);
          _appendArtist(artists, parsed.leadPerformer);
          _appendArtist(artists, genericMetadata.performers);
          if (artists.isEmpty) _appendArtist(artists, parsed.originalArtist);
          if (artists.isEmpty) _appendArtist(artists, parsed.bandOrOrchestra);
        } else if ({'.flac', '.ogg', '.opus', '.webm'}.contains(extension)) {
          final parsed = switch (extension) {
            '.flac' => metadata.FlacParser().parse(reader),
            '.webm' => metadata.WebmParser().parse(reader),
            _ => metadata.OGGParser(fetchImage: false).parse(reader),
          };
          _appendArtist(artists, parsed.artist);
          _appendArtist(artists, parsed.performer);
          if (artists.isEmpty) _appendArtist(artists, parsed.albumArtist);
        }
      } finally {
        reader.closeSync();
      }
    } catch (_) {}

    if (artists.isEmpty) {
      _appendArtist(artists, genericMetadata.artist);
      _appendArtist(artists, genericMetadata.performers);
    }
    return artists.map(TrackTextCleaner.cleanArtist).join(' · ');
  }

  Future<List<LocalTrack>> _doScan() async {
    try {
      await _ensureFolderCoversLoaded();
      await _ensureFolderTrackAssociationsLoaded();
      final files = <File>[];
      final folderNames = <String, String>{};
      final folderTracks = <String, List<LocalTrack>>{};
      final folderByTrackPath = <String, String>{};
      final availableRoots = <String>[];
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
          availableRoots.add(root);
        } catch (_) {}
      }
      _publishFolderPlaylists(
        folderNames,
        _groupTracksByFolder(_cached ?? libraryTracks.value, folderNames.keys),
      );

      for (final root in availableRoots) {
        final dir = Directory(root);
        try {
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
          final artist = _readArtist(file, meta);
          track = LocalTrack(
            path: file.path,
            title: (meta.title != null && meta.title!.trim().isNotEmpty)
                ? TrackTextCleaner.cleanTitle(meta.title!)
                : TrackTextCleaner.cleanTitle(
                    p.basenameWithoutExtension(file.path),
                  ),
            artist: artist.isNotEmpty ? artist : 'Unknown artist',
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

      await _deduplicateTracks(tracks, folderByTrackPath, folderNames);
      for (final folderTracksList in folderTracks.values) {
        folderTracksList.clear();
      }
      for (final track in tracks) {
        final folderPath = folderByTrackPath[track.path];
        if (folderPath != null) {
          folderTracks.putIfAbsent(folderPath, () => []).add(track);
        }
      }

      _publishFolderPlaylists(folderNames, folderTracks);

      return uniqueTracksByPath(tracks);
    } catch (_) {
      return [];
    }
  }
}
