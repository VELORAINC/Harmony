import 'package:flutter/material.dart';

import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/screens/one/local_screen.dart';
import 'package:harmony/src/screens/one/playlist_screen.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/screens/one/favorites_screen.dart';
import 'package:harmony/src/shared/widgets/harmony_asset_cover.dart';
import 'package:harmony/src/shared/widgets/playlist_artwork.dart';

class _LibraryPlaylistItem {
  const _LibraryPlaylistItem.playlist(this.playlist) : folder = null;

  const _LibraryPlaylistItem.folder(this.folder) : playlist = null;

  final PlaylistEntry? playlist;
  final DeviceFolderPlaylist? folder;

  String get name => playlist?.name ?? folder!.name;
}

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

  Future<void> _createPlaylist(BuildContext context) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('New playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    PlaylistsStore.instance.add(name.trim());
  }

  Widget _buildCreatePlaylistTile(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return GestureDetector(
      onTap: () => _createPlaylist(context),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          color: color,
          child: const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add, size: 40),
              SizedBox(height: 8),
              Text('New playlist'),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, PlaylistEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete playlist'),
        content: Text('Delete "${entry.name}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) PlaylistsStore.instance.remove(entry.name);
  }

  Widget _buildFolderTile(
    BuildContext context,
    DeviceFolderPlaylist folder,
    double iconSize,
  ) {
    const color = Color(0xFF1ED760);
    final tracks = folder.tracks;
    final coverPath =
        folder.coverPath ?? (tracks.isEmpty ? null : tracks.first.coverPath);
    return GestureDetector(
      key: ValueKey('library-folder-${folder.name}'),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PlaylistScreen(
              title: folder.name,
              totalDuration: Duration(
                milliseconds: tracks.fold<int>(
                  0,
                  (sum, track) => sum + track.durationMs,
                ),
              ),
              backgroundColor: color,
              coverPath: coverPath,
              coverData: folder.coverData,
              canEditCover: true,
              onCoverChanged: (coverPath, coverData) =>
                  LocalMusicService.instance.updateFolderCover(
                    folder.path,
                    coverPath: coverPath,
                    coverData: coverData,
                  ),
              tracks: tracks,
            ),
          ),
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          color: color,
          child: PlaylistArtwork(
            path: coverPath,
            data: folder.coverData,
            backgroundColor: color,
            iconSize: iconSize,
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistTile(
    BuildContext context,
    PlaylistEntry entry,
    double iconSize,
  ) {
    final tracks = PlaylistsStore.instance.tracksOf(entry.name);
    return GestureDetector(
      key: ValueKey('library-playlist-${entry.name}'),
      onLongPress: entry.name == 'Local'
          ? null
          : () => _confirmDelete(context, entry),
      onTap: () {
        if (entry.name == 'Local') {
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const LocalScreen()));
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => PlaylistScreen(
              title: entry.name,
              totalDuration: Duration(
                milliseconds: tracks.fold<int>(
                  0,
                  (sum, track) => sum + track.durationMs,
                ),
              ),
              backgroundColor: entry.color,
              coverPath:
                  entry.coverPath ??
                  (tracks.isEmpty ? null : tracks.first.coverPath),
              coverData: entry.coverData,
              canEditCover: true,
              tracks: tracks,
            ),
          ),
        );
      },
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Container(
          color: entry.color,
          child: entry.name == 'Local'
              ? const HarmonyAssetCover(
                  path: 'assets/Logo-Local.png',
                  backgroundColor: Color(0xFF8A9B68),
                )
              : PlaylistArtwork(
                  path:
                      entry.coverPath ??
                      (tracks.isEmpty ? null : tracks.first.coverPath),
                  data: entry.coverData,
                  backgroundColor: entry.color,
                  iconSize: iconSize,
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<PlaylistEntry>>(
      valueListenable: PlaylistsStore.instance.playlists,
      builder: (context, playlists, _) {
        return ValueListenableBuilder<List<DeviceFolderPlaylist>>(
          valueListenable: LocalMusicService.instance.folderPlaylists,
          builder: (context, folders, _) {
            final localPlaylist = playlists.firstWhere(
              (entry) => entry.name == 'Local',
              orElse: () =>
                  const PlaylistEntry(name: 'Local', color: Color(0xFF1ED760)),
            );
            final otherItems =
                <_LibraryPlaylistItem>[
                  for (final entry in playlists)
                    if (entry.name != 'Local')
                      _LibraryPlaylistItem.playlist(entry),
                  for (final folder in folders)
                    _LibraryPlaylistItem.folder(folder),
                ]..sort(
                  (a, b) =>
                      a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                );
            final totalItems = otherItems.length + 3;
            final crossAxisCount = totalItems <= 9 ? 2 : 3;
            final iconSize = crossAxisCount == 2 ? 40.0 : 28.0;
            return GridView.builder(
              padding: const EdgeInsets.all(16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: crossAxisCount,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1,
              ),
              itemCount: totalItems,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return GestureDetector(
                    key: const ValueKey('library-favorites'),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const FavoritesScreen(),
                        ),
                      );
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: const HarmonyAssetCover(
                        path: 'assets/Logo-Favoritos.png',
                        backgroundColor: Color(0xFFFF4E6B),
                      ),
                    ),
                  );
                }
                if (index == 1) {
                  return _buildPlaylistTile(context, localPlaylist, iconSize);
                }
                final itemIndex = index - 2;
                if (itemIndex == otherItems.length) {
                  return _buildCreatePlaylistTile(context);
                }
                final item = otherItems[itemIndex];
                if (item.folder != null) {
                  return _buildFolderTile(context, item.folder!, iconSize);
                }
                return _buildPlaylistTile(context, item.playlist!, iconSize);
              },
            );
          },
        );
      },
    );
  }
}
