import 'package:flutter/material.dart';
import 'package:xora/xora.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/playlists_store.dart';

Future<void> showTrackPlaylistOptions(
  BuildContext context,
  LocalTrack track,
) async {
  final controller = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    builder: (ctx) {
      return SafeArea(
        child: ValueListenableBuilder<List<DeviceFolderPlaylist>>(
          valueListenable: LocalMusicService.instance.folderPlaylists,
          builder: (context, deviceFolders, _) =>
              ValueListenableBuilder<List<PlaylistEntry>>(
                valueListenable: PlaylistsStore.instance.playlists,
                builder: (context, allPlaylists, _) {
                  final playlists = allPlaylists
                      .where((p) => p.name != 'Local')
                      .toList();
                  final folders = deviceFolders
                      .where((folder) => folder.name != 'LOCAL')
                      .toList();
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        title: const Text('New playlist'),
                        leading: const XoraIcon(XoraIcons.plus),
                        onTap: () async {
                          Navigator.pop(ctx);
                          final name = await showDialog<String>(
                            context: context,
                            builder: (d) => AlertDialog(
                              title: const Text('New playlist'),
                              content: TextField(
                                controller: controller,
                                autofocus: true,
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(d),
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(d, controller.text.trim()),
                                  child: const Text('Create'),
                                ),
                              ],
                            ),
                          );
                          if (name == null || name.isEmpty) return;
                          PlaylistsStore.instance.add(name);
                          await _addTrackToPlaylist(name, track);
                        },
                      ),
                      ListTile(
                        title: const Text('Favorites'),
                        leading: const XoraIcon(XoraIcons.favorite),
                        onTap: () {
                          FavoritesStore.instance.add(track);
                          Navigator.pop(ctx);
                        },
                      ),
                      ...playlists.map(
                        (PlaylistEntry e) => ListTile(
                          title: Text(e.name),
                          onTap: () async {
                            Navigator.pop(ctx);
                            await _addTrackToPlaylist(e.name, track);
                          },
                        ),
                      ),
                      ...folders.map(
                        (folder) => ListTile(
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(folder.name),
                          onTap: () async {
                            Navigator.pop(ctx);
                            final added = await LocalMusicService.instance
                                .addTrackToDeviceFolder(track, folder.path);
                            if (!added && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Could not add to ${folder.name}',
                                  ),
                                ),
                              );
                            }
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
        ),
      );
    },
  );
}

Future<void> _addTrackToPlaylist(String name, LocalTrack track) async {
  final preparedTrack = await LocalMusicService.instance
      .prepareTrackForPlaylistAddition(track);
  PlaylistsStore.instance.addTrack(name, preparedTrack);
}
