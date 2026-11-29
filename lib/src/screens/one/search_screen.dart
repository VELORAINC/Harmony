import 'package:flutter/material.dart';

import 'package:xora/xora.dart';
import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/models/yt_track.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/services/youtube_search_service.dart';
import 'package:harmony/src/services/search_history_service.dart';
import 'package:harmony/src/shared/widgets/cached_artwork.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  List<YtTrack> _results = [];
  List<YtTrack> _recent = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    final r = await SearchHistoryService.instance.load();
    if (mounted) setState(() => _recent = r);
  }

  Future<void> _search(String q) async {
    if (q.trim().isEmpty) return;
    setState(() => _loading = true);
    final res = await YouTubeSearchService.instance.search(q, limit: 40);
    if (!mounted) return;
    setState(() {
      _results = res;
      _loading = false;
    });
  }

  Future<void> _play(YtTrack t) async {
    final track = LocalTrack(
      path: 'https://www.youtube.com/watch?v=${t.id}',
      title: t.title,
      artist: t.artist,
      album: '',
      durationMs: t.durationSeconds * 1000,
      coverPath: t.thumbnailUrl,
    );
    PlayerService.instance.play(track, playlistName: 'Search');
    await SearchHistoryService.instance.add(t);
    await _loadRecent();
  }

  Future<void> _addToPlaylist(YtTrack t) async {
    final track = LocalTrack(
      path: 'https://www.youtube.com/watch?v=${t.id}',
      title: t.title,
      artist: t.artist,
      album: '',
      durationMs: t.durationSeconds * 1000,
      coverPath: t.thumbnailUrl,
    );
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
      PlaylistsStore.instance.addTrack(selected, track);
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

  Widget _trackRow(YtTrack t, {bool recent = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Row(
        children: [
          GestureDetector(
            onTap: () => _play(t),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CachedArtwork(
                    path: t.thumbnailUrl,
                    width: 52,
                    height: 52,
                    fallback: Container(
                      width: 52,
                      height: 52,
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                      child: const Center(child: XoraIcon(XoraIcons.musicNote)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: MediaQuery.of(context).size.width * 0.45,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        t.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          IconButton(
            icon: const XoraIcon(XoraIcons.plus, size: 20, hoverable: false),
            onPressed: () => _addToPlaylist(t),
          ),
          if (recent)
            IconButton(
              icon: const XoraIcon(XoraIcons.xmark, size: 20, hoverable: false),
              onPressed: () async {
                await SearchHistoryService.instance.remove(t.id);
                await _loadRecent();
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showRecent = _results.isEmpty && !_loading;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            onSubmitted: _search,
            decoration: InputDecoration(
              hintText: 'Search YouTube',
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
                        setState(() {
                          _results = [];
                        });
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
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        Expanded(
          child: showRecent
              ? (_recent.isEmpty
                    ? Center(
                        child: Text(
                          YouTubeSearchService.instance.lastError != null
                              ? 'Error: ${YouTubeSearchService.instance.lastError}'
                              : 'No recent searches',
                        ),
                      )
                    : ListView.builder(
                        itemCount: _recent.length,
                        itemBuilder: (context, index) =>
                            _trackRow(_recent[index], recent: true),
                      ))
              : ListView.builder(
                  itemCount: _results.length,
                  itemBuilder: (context, index) => _trackRow(_results[index]),
                ),
        ),
      ],
    );
  }
}
