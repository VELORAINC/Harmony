import 'package:flutter/material.dart';

import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:xora/xora.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/screens/one/local_screen.dart';
import 'package:harmony/src/screens/one/playlist_screen.dart';
import 'package:harmony/src/screens/one/favorites_screen.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/services/recent_tracks_service.dart';
import 'package:harmony/src/shared/widgets/cached_artwork.dart';
import 'package:harmony/src/shared/widgets/harmony_asset_cover.dart';
import 'package:harmony/src/shared/widgets/playlist_artwork.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.userName = 'User'});

  final String userName;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  @override
  bool get wantKeepAlive => true;
  late Future<List<LocalTrack>> _recommendedFuture;
  late Future<List<LocalTrack>> _newestFuture;
  List<LocalTrack>? _lastLibraryTracks;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastLibraryTracks = LocalMusicService.instance.libraryTracks.value;
    LocalMusicService.instance.libraryTracks.addListener(
      _onLocalLibraryChanged,
    );
    _loadHomeContent();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    LocalMusicService.instance.libraryTracks.removeListener(
      _onLocalLibraryChanged,
    );
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(() => _loadHomeContent(refresh: true));
    }
  }

  void _loadHomeContent({bool refresh = false}) {
    final tracks = refresh
        ? LocalMusicService.instance.refresh()
        : LocalMusicService.instance.scan();
    _recommendedFuture = _loadRecommended(tracks);
    _newestFuture = _loadNewest(tracks);
  }

  void _onLocalLibraryChanged() {
    final tracks = LocalMusicService.instance.libraryTracks.value;
    if (!mounted || identical(tracks, _lastLibraryTracks)) return;
    _lastLibraryTracks = tracks;
    setState(() {
      final source = Future<List<LocalTrack>>.value(tracks);
      _recommendedFuture = _loadRecommended(source);
      _newestFuture = _loadNewest(source);
    });
  }

  String _todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month}-${now.day}';
  }

  Future<List<LocalTrack>> _loadRecommended(
    Future<List<LocalTrack>> source,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final today = _todayKey();
    final all = await source;
    if (all.isEmpty) return [];

    final catalogPaths = all.map((track) => track.path).toList();
    final savedDate = prefs.getString('home_rec_date');
    final savedCatalogPaths =
        prefs.getStringList('home_rec_catalog_paths') ?? const [];
    final sameCatalog =
        savedCatalogPaths.length == catalogPaths.length &&
        savedCatalogPaths.toSet().containsAll(catalogPaths);
    if (savedDate == today && sameCatalog) {
      final paths = prefs.getStringList('home_rec_paths') ?? const [];
      final byPath = {for (final t in all) t.path: t};
      final out = <LocalTrack>[];
      for (final p in paths) {
        final t = byPath[p];
        if (t != null) out.add(t);
      }
      if (out.isNotEmpty) return out;
    }
    final seed =
        DateTime.now().year * 10000 +
        DateTime.now().month * 100 +
        DateTime.now().day;
    final rnd = Random(seed);
    final shuffled = List<LocalTrack>.from(all)..shuffle(rnd);
    final items = shuffled.take(20).toList();
    await prefs.setString('home_rec_date', today);
    await prefs.setStringList(
      'home_rec_paths',
      items.map((t) => t.path).toList(),
    );
    await prefs.setStringList('home_rec_catalog_paths', catalogPaths);
    return items;
  }

  Future<List<LocalTrack>> _loadNewest(Future<List<LocalTrack>> source) async =>
      sortTracksNewestFirst(await source).take(20).toList();

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: PlayerService.instance,
      builder: (context, _) => ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          PlayerService.instance.contentBottomPadding,
        ),
        children: [
          _section(context, 'Recommended for you today'),
          _recommendedSlide(),
          const SizedBox(height: 16),
          _section(context, 'Recently added'),
          _newestSlide(),
          const SizedBox(height: 16),
          _section(context, 'Your playlists'),
          _playlistsSlide(),
          const SizedBox(height: 16),
          _section(context, 'Recently played'),
          _recentSlide(),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _recommendedSlide() {
    return FutureBuilder<List<LocalTrack>>(
      future: _recommendedFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox(
            height: 150,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final items = snapshot.data ?? [];
        if (items.isEmpty) {
          return SizedBox(
            height: 150,
            child: Center(
              child: Text(
                'No recommendations',
                style: TextStyle(color: XoraColors.textSecondary),
              ),
            ),
          );
        }
        return SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final t = items[i];
              return GestureDetector(
                onTap: () => PlayerService.instance.play(t, queue: items),
                child: SizedBox(
                  width: 110,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: XoraArtwork(
                          path: t.coverPath,
                          width: double.infinity,
                          height: double.infinity,
                          borderRadius: BorderRadius.circular(12),
                          fallback: Container(
                            color: XoraColors.surfaceVariant,
                            child: const Center(
                              child: XoraIcon(XoraIcons.musicNote),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        t.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: XoraColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _newestSlide() {
    return FutureBuilder<List<LocalTrack>>(
      future: _newestFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox(
            height: 150,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final items = snapshot.data ?? [];
        if (items.isEmpty) {
          return SizedBox(
            height: 150,
            child: Center(
              child: Text(
                'No recent additions',
                style: TextStyle(color: XoraColors.textSecondary),
              ),
            ),
          );
        }
        final queue = items;
        return SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, i) {
              final t = items[i];
              return GestureDetector(
                onTap: () =>
                    PlayerService.instance.play(queue[i], queue: queue),
                child: SizedBox(
                  width: 110,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: CachedArtwork(
                          path: t.coverPath,
                          width: double.infinity,
                          height: double.infinity,
                          borderRadius: BorderRadius.circular(12),
                          fallback: Container(
                            color: XoraColors.surfaceVariant,
                            child: const Center(
                              child: XoraIcon(XoraIcons.musicNote),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        t.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: XoraColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _folderPlaylistSlide(
    BuildContext context,
    DeviceFolderPlaylist folder,
  ) {
    const color = Color(0xFF1ED760);
    final tracks = folder.tracks;
    final cover =
        folder.coverPath ?? (tracks.isEmpty ? null : tracks.first.coverPath);
    return GestureDetector(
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
              coverPath: cover,
              coverData: folder.coverData,
              canEditCover: true,
              onCoverChanged: (coverPath, coverData) =>
                  LocalMusicService.instance.updateFolderCover(
                    folder.path,
                    coverPath: coverPath,
                    coverData: coverData,
                  ),
              onTrackDismissed: (track) async =>
                  await LocalMusicService.instance.moveTrackToLocal(
                    track,
                    removeFromFolderPath: folder.path,
                  ) !=
                  null,
              tracks: tracks,
            ),
          ),
        );
      },
      child: SizedBox(
        width: 110,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: PlaylistArtwork(
                  path: cover,
                  data: folder.coverData,
                  backgroundColor: color,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              folder.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _playlistsSlide() {
    return ValueListenableBuilder<List<PlaylistEntry>>(
      valueListenable: PlaylistsStore.instance.playlists,
      builder: (context, playlists, _) {
        return ValueListenableBuilder<List<DeviceFolderPlaylist>>(
          valueListenable: LocalMusicService.instance.folderPlaylists,
          builder: (context, folders, _) {
            if (playlists.isEmpty && folders.isEmpty) {
              return SizedBox(
                height: 150,
                child: Center(
                  child: Text(
                    'No playlists',
                    style: TextStyle(color: XoraColors.textSecondary),
                  ),
                ),
              );
            }
            return SizedBox(
              height: 150,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: playlists.length + folders.length + 1,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return GestureDetector(
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const FavoritesScreen(),
                          ),
                        );
                      },
                      child: SizedBox(
                        width: 110,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: const HarmonyAssetCover(
                                  path: 'assets/Logo-Favoritos.png',
                                  backgroundColor: Color(0xFFFF4E6B),
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Favorites',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final playlistIndex = i - 1;
                  if (playlistIndex >= playlists.length) {
                    return _folderPlaylistSlide(
                      context,
                      folders[playlistIndex - playlists.length],
                    );
                  }
                  final entry = playlists[playlistIndex];
                  final tracks = PlaylistsStore.instance.tracksOf(entry.name);
                  final cover =
                      entry.coverPath ??
                      (tracks.isNotEmpty ? tracks.first.coverPath : null);
                  return GestureDetector(
                    onTap: () {
                      if (entry.name == 'Local') {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const LocalScreen(),
                          ),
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
                                (sum, track) => sum + track.durationMs,
                              ),
                            ),
                            backgroundColor: entry.color,
                            coverPath: cover,
                            coverData: entry.coverData,
                            canEditCover: true,
                            tracks: tracks,
                          ),
                        ),
                      );
                    },
                    child: SizedBox(
                      width: 110,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: entry.name == 'Local'
                                  ? const HarmonyAssetCover(
                                      path: 'assets/Logo-Local.png',
                                      backgroundColor: Color(0xFF8A9B68),
                                    )
                                  : PlaylistArtwork(
                                      path: cover,
                                      data: entry.coverData,
                                      backgroundColor: entry.color,
                                    ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            entry.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            );
          },
        );
      },
    );
  }

  Widget _recentSlide() {
    final items = RecentTracksService.instance.recentTracks.take(20).toList();
    if (items.isEmpty) {
      return SizedBox(
        height: 150,
        child: Center(
          child: Text(
            'No recent tracks',
            style: TextStyle(color: XoraColors.textSecondary),
          ),
        ),
      );
    }
    return SizedBox(
      height: 150,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final t = items[i];
          return GestureDetector(
            onTap: () => PlayerService.instance.play(t, queue: items),
            child: SizedBox(
              width: 110,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: XoraArtwork(
                      path: t.coverPath,
                      width: double.infinity,
                      height: double.infinity,
                      borderRadius: BorderRadius.circular(12),
                      fallback: Container(
                        color: XoraColors.surfaceVariant,
                        child: const Center(
                          child: XoraIcon(XoraIcons.musicNote),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    t.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: XoraColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
