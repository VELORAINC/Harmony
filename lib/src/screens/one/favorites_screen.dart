import 'package:flutter/material.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/screens/one/playlist_screen.dart';
import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/services/youtube_search_service.dart';
import 'package:harmony/src/shared/widgets/harmony_asset_cover.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  Duration? _totalDuration;

  @override
  void initState() {
    super.initState();
    FavoritesStore.instance.tracks.addListener(_recompute);
    _recompute();
  }

  @override
  void dispose() {
    FavoritesStore.instance.tracks.removeListener(_recompute);
    super.dispose();
  }

  Future<void> _recompute() async {
    final favorites = FavoritesStore.instance.tracks.value;
    final futures = favorites.map((t) async {
      if (t.durationMs > 0) return t.durationMs;
      final id = _extractId(t.path);
      if (id != null) {
        final sec = await YouTubeSearchService.instance.fetchDuration(id);
        return sec * 1000;
      }
      return 0;
    }).toList();
    final results = await Future.wait(futures);
    final totalMs = results.fold<int>(0, (s, v) => s + v);
    if (mounted)
      setState(() => _totalDuration = Duration(milliseconds: totalMs));
  }

  String? _extractId(String path) {
    try {
      final uri = Uri.parse(path);
      if (uri.host.contains('youtube.com')) {
        if (uri.pathSegments.contains('embed')) return uri.pathSegments.last;
        return uri.queryParameters['v'];
      }
    } catch (_) {}
    return null;
  }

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
          totalDuration:
              _totalDuration ??
              Duration(
                milliseconds: favorites.fold<int>(
                  0,
                  (s, t) => s + t.durationMs,
                ),
              ),
          tracks: favorites,
          showAppBar: true,
          showMiniPlayer: true,
        );
      },
    );
  }
}
