import 'package:flutter/material.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/screens/one/playlist_screen.dart';
import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/shared/widgets/harmony_asset_cover.dart';

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<LocalTrack>>(
      valueListenable: FavoritesStore.instance.tracks,
      builder: (context, favorites, _) {
        return PlaylistScreen(
          title: 'Favorites',
          backgroundColor: const Color(0xFFFF4E6B),
          cover: const HarmonyAssetCover(
            path: 'assets/Logo-Favoritos.png',
            backgroundColor: Color(0xFFFF4E6B),
          ),
          totalDuration: Duration(
            milliseconds: favorites.fold<int>(0, (s, t) => s + t.durationMs),
          ),
          tracks: favorites,
          showAppBar: true,
          showMiniPlayer: true,
          isFavoritesPlaylist: true,
        );
      },
    );
  }
}
