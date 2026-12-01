import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:xora/xora.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/harmony_settings_store.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/playlists_store.dart';

class DevicesSettingsScreen extends StatefulWidget {
  const DevicesSettingsScreen({super.key});

  @override
  State<DevicesSettingsScreen> createState() => _DevicesSettingsScreenState();
}

class _DevicesSettingsScreenState extends State<DevicesSettingsScreen> {
  bool _importingPlaylist = false;

  Widget _section(BuildContext context, String title, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.only(bottom: XoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: XoraSpacing.sm),
            child: Text(
              title,
              style: XoraTypography.subtitle.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          XoraCard(child: Column(children: tiles)),
        ],
      ),
    );
  }

  void _showMapsNotice() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Google Maps'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  Future<void> _importPlaylist() async {
    if (_importingPlaylist) return;
    setState(() => _importingPlaylist = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['m3u', 'm3u8'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        _showMessage('No se pudo leer el archivo seleccionado.');
        return;
      }

      final tracks = await LocalMusicService.instance.scan();
      final matchingTracks = _matchPlaylistTracks(
        utf8.decode(bytes, allowMalformed: true),
        file.path,
        tracks,
      );
      if (matchingTracks.isEmpty) {
        _showMessage(
          'No se encontraron canciones de la playlist en tu biblioteca.',
        );
        return;
      }

      final store = PlaylistsStore.instance;
      await store.ready;
      final name = _uniquePlaylistName(
        p.basenameWithoutExtension(file.name),
        store.playlists.value.map((playlist) => playlist.name),
      );
      await store.addWithTracks(name, matchingTracks);
      _showMessage(
        'Playlist "$name" importada con ${matchingTracks.length} canciones.',
      );
    } catch (_) {
      _showMessage('No se pudo importar la playlist.');
    } finally {
      if (mounted) setState(() => _importingPlaylist = false);
    }
  }

  List<LocalTrack> _matchPlaylistTracks(
    String content,
    String? playlistPath,
    List<LocalTrack> libraryTracks,
  ) {
    final byPath = <String, LocalTrack>{};
    final byName = <String, List<LocalTrack>>{};
    for (final track in libraryTracks) {
      final normalizedPath = p.normalize(trackPathKey(track.path));
      byPath[normalizedPath.toLowerCase()] = track;
      final name = p.posix
          .basename(track.path.replaceAll(r'\', '/'))
          .toLowerCase();
      byName.putIfAbsent(name, () => []).add(track);
    }

    final playlistDirectory = playlistPath == null
        ? null
        : p.dirname(playlistPath);
    final matches = <LocalTrack>[];
    final seen = <String>{};
    for (final line
        in content.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'))) {
      final entry = line.trim();
      if (entry.isEmpty || entry.startsWith('#')) continue;

      final uri = Uri.tryParse(entry);
      if (uri != null &&
          uri.hasScheme &&
          uri.scheme != 'file' &&
          !RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(entry)) {
        continue;
      }
      final entryPath = uri?.scheme == 'file' ? uri!.toFilePath() : entry;
      final normalizedEntry = entryPath.replaceAll(r'\', '/');
      final resolvedPath =
          playlistDirectory != null && !p.isAbsolute(normalizedEntry)
          ? p.join(playlistDirectory, normalizedEntry)
          : normalizedEntry;
      final normalizedPath = p.normalize(trackPathKey(resolvedPath));
      final track =
          byPath[normalizedPath.toLowerCase()] ??
          _uniqueNameMatch(byName, p.posix.basename(normalizedEntry));
      if (track != null && seen.add(trackPathKey(track.path))) {
        matches.add(track);
      }
    }
    return matches;
  }

  LocalTrack? _uniqueNameMatch(
    Map<String, List<LocalTrack>> tracksByName,
    String fileName,
  ) {
    final matches = tracksByName[fileName.toLowerCase()];
    return matches?.length == 1 ? matches!.single : null;
  }

  String _uniquePlaylistName(String requested, Iterable<String> existing) {
    final trimmedName = requested.trim();
    final baseName = trimmedName.isEmpty ? 'Playlist importada' : trimmedName;
    final names = existing.map((name) => name.toLowerCase()).toSet();
    if (!names.contains(baseName.toLowerCase())) return baseName;
    var suffix = 2;
    while (names.contains('$baseName ($suffix)'.toLowerCase())) {
      suffix++;
    }
    return '$baseName ($suffix)';
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final settings = HarmonySettingsStore.instance;
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => Scaffold(
        body: Column(
          children: [
            const XoraBackTopBar(title: 'Dispositivos'),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(XoraSpacing.lg),
                children: [
                  _section(context, 'Conexiones', [
                    ListTile(
                      leading: const Icon(Icons.map_outlined),
                      title: const Text('Conectar con Google Maps'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _showMapsNotice,
                    ),
                  ]),
                  _section(context, 'Android Auto', [
                    SwitchListTile(
                      secondary: const Icon(Icons.directions_car_outlined),
                      title: const Text('Activar Android Auto'),
                      value: settings.androidAutoEnabled,
                      onChanged: (value) {
                        settings.setAndroidAutoEnabled(value);
                      },
                    ),
                    SwitchListTile(
                      secondary: const Icon(Icons.album_outlined),
                      title: const Text('Mostrar carátulas'),
                      value: settings.androidAutoArtwork,
                      onChanged: settings.androidAutoEnabled
                          ? (value) {
                              settings.setAndroidAutoArtwork(value);
                            }
                          : null,
                    ),
                    SwitchListTile(
                      secondary: const Icon(Icons.play_arrow_rounded),
                      title: const Text('Reanudar al conectar'),
                      value: settings.androidAutoResume,
                      onChanged: settings.androidAutoEnabled
                          ? (value) {
                              settings.setAndroidAutoResume(value);
                            }
                          : null,
                    ),
                  ]),
                  _section(context, 'Playlists', [
                    ListTile(
                      leading: const Icon(Icons.playlist_add),
                      title: const Text('Importar playlist'),
                      trailing: _importingPlaylist
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right),
                      onTap: _importingPlaylist ? null : _importPlaylist,
                    ),
                  ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
