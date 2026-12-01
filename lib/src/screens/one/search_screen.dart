import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:xora/xora.dart';
import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/shared/widgets/cached_artwork.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.musicService});

  final LocalMusicService? musicService;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const _searchHistoryStorageKey = 'harmony_recent_searches';
  static const _maxRecentSearches = 30;

  final TextEditingController _controller = TextEditingController();
  late final LocalMusicService _musicService;
  List<LocalTrack> _tracks = [];
  List<String> _recentSearches = [];
  late final Future<void> _searchHistoryLoad;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _musicService = widget.musicService ?? LocalMusicService.instance;
    _musicService.libraryTracks.addListener(_onLibraryChanged);
    _searchHistoryLoad = _loadRecentSearches();
    _loadTracks();
  }

  @override
  void dispose() {
    _musicService.libraryTracks.removeListener(_onLibraryChanged);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadTracks() async {
    await _musicService.scan();
    _onLibraryChanged();
  }

  void _onLibraryChanged() {
    if (!mounted) return;
    setState(() {
      _tracks = _musicService.libraryTracks.value
          .where((track) => isLocalTrackPath(track.path))
          .toList();
      _loading = false;
    });
  }

  List<LocalTrack> _filteredTracks() {
    final query = _controller.text.trim().toLowerCase();
    if (query.isEmpty) return [];
    return _tracks.where((track) {
      return track.title.toLowerCase().contains(query) ||
          track.artist.toLowerCase().contains(query) ||
          track.album.toLowerCase().contains(query);
    }).toList();
  }

  Future<void> _loadRecentSearches() async {
    final preferences = await SharedPreferences.getInstance();
    final storedSearches = preferences.getStringList(_searchHistoryStorageKey);
    final recentSearches = <String>[];
    for (final search in storedSearches ?? const <String>[]) {
      final trimmedSearch = search.trim();
      if (trimmedSearch.isEmpty ||
          recentSearches.any(
            (recentSearch) =>
                recentSearch.toLowerCase() == trimmedSearch.toLowerCase(),
          )) {
        continue;
      }
      recentSearches.add(trimmedSearch);
      if (recentSearches.length == _maxRecentSearches) break;
    }
    if (!mounted) return;
    setState(() => _recentSearches = recentSearches);
  }

  Future<void> _recordSearch(String value) async {
    await _searchHistoryLoad;
    final search = value.trim();
    if (search.isEmpty) return;
    final recentSearches = [
      search,
      ..._recentSearches.where(
        (recentSearch) => recentSearch.toLowerCase() != search.toLowerCase(),
      ),
    ].take(_maxRecentSearches).toList();
    if (mounted) setState(() => _recentSearches = recentSearches);
    final preferences = await SharedPreferences.getInstance();
    await preferences.setStringList(_searchHistoryStorageKey, recentSearches);
  }

  void _searchFromHistory(String search) {
    _controller
      ..text = search
      ..selection = TextSelection.collapsed(offset: search.length);
    setState(() {});
  }

  Widget _buildRecentSearches(double bottomPadding) {
    if (_recentSearches.isEmpty) return const SizedBox.shrink();
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPadding),
      itemCount: _recentSearches.length,
      itemBuilder: (context, index) {
        final search = _recentSearches[index];
        return ListTile(
          leading: const Icon(Icons.history),
          title: Text(search),
          onTap: () => _searchFromHistory(search),
        );
      },
    );
  }

  Future<void> _addToPlaylist(LocalTrack track) async {
    final playlists = PlaylistsStore.instance.playlists.value
        .where((p) => p.name != 'Local')
        .toList();
    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return SimpleDialog(
          title: const Text('Add to playlist'),
          children: [
            for (final p in playlists)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, p.name),
                child: Text(p.name),
              ),
            SimpleDialogOption(
              onPressed: () async {
                final name = await _promptNewPlaylist(ctx);
                if (name != null && name.trim().isNotEmpty) {
                  PlaylistsStore.instance.add(name.trim());
                  if (ctx.mounted) Navigator.pop(ctx, name.trim());
                }
              },
              child: const Text('+ New playlist'),
            ),
          ],
        );
      },
    );
    if (selected != null) {
      final preparedTrack = await _musicService.prepareTrackForPlaylistAddition(
        track,
      );
      PlaylistsStore.instance.addTrack(selected, preparedTrack);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Added to $selected')));
      }
    }
  }

  Future<String?> _promptNewPlaylist(BuildContext context) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New playlist'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Widget _trackRow(LocalTrack track, List<LocalTrack> queue) {
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CachedArtwork(
          path: track.coverPath,
          width: 52,
          height: 52,
          fallback: Container(
            width: 52,
            height: 52,
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: const Center(child: XoraIcon(XoraIcons.musicNote)),
          ),
        ),
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
      subtitle: Text(
        track.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => PlayerService.instance.play(
        track,
        queue: queue,
        playlistName: 'Search',
      ),
      trailing: IconButton(
        tooltip: 'Add to playlist',
        icon: const XoraIcon(XoraIcons.plus, size: 20, hoverable: false),
        onPressed: () => _addToPlaylist(track),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _controller.text.trim();
    final tracks = _filteredTracks();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search local music',
              prefixIcon: const Padding(
                padding: EdgeInsets.all(12),
                child: XoraIcon(XoraIcons.search, size: 20, hoverable: false),
              ),
              suffixIcon: _controller.text.isNotEmpty
                  ? IconButton(
                      icon: const XoraIcon(
                        XoraIcons.xmark,
                        size: 18,
                        hoverable: false,
                      ),
                      onPressed: () {
                        _controller.clear();
                        setState(() {});
                      },
                    )
                  : null,
              filled: true,
              fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: _recordSearch,
          ),
        ),
        if (_loading && query.isNotEmpty) const LinearProgressIndicator(),
        Expanded(
          child: ListenableBuilder(
            listenable: PlayerService.instance,
            builder: (context, _) {
              final bottomPadding = PlayerService.instance.contentBottomPadding;
              if (query.isEmpty) return _buildRecentSearches(bottomPadding);
              if (_loading) return const SizedBox.shrink();
              if (tracks.isEmpty) {
                return Center(
                  child: Text(
                    _tracks.isEmpty
                        ? 'No local music found'
                        : 'No local tracks match your search',
                  ),
                );
              }
              return ListView.builder(
                padding: EdgeInsets.fromLTRB(16, 8, 16, bottomPadding),
                itemCount: tracks.length,
                itemBuilder: (context, index) =>
                    _trackRow(tracks[index], tracks),
              );
            },
          ),
        ),
      ],
    );
  }
}
