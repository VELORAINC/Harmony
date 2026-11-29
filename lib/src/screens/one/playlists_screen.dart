import 'package:flutter/material.dart';

import 'package:harmony/src/screens/one/local_screen.dart';
import 'package:harmony/src/screens/one/playlist_screen.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/screens/one/favorites_screen.dart';
import 'package:harmony/src/shared/widgets/harmony_asset_cover.dart';
import 'package:harmony/src/shared/widgets/playlist_artwork.dart';

class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key});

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

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<PlaylistEntry>>(
      valueListenable: PlaylistsStore.instance.playlists,
      builder: (context, playlists, _) {
        final totalItems = playlists.length + 1;
        final crossAxisCount = totalItems <= 4 ? 2 : 3;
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
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const FavoritesScreen()),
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
            final entry = playlists[index - 1];
            final tracks = PlaylistsStore.instance.tracksOf(entry.name);
            return GestureDetector(
              onLongPress: entry.name == 'Local'
                  ? null
                  : () => _confirmDelete(context, entry),
              onTap: () {
                if (entry.name == 'Local') {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LocalScreen()),
                  );
                  return;
                }
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => PlaylistScreen(
                      title: entry.name,
                      totalDuration: Duration(
                        milliseconds: tracks.fold<int>(
                          0,
                          (s, t) => s + t.durationMs,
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
          },
        );
      },
    );
  }
}
