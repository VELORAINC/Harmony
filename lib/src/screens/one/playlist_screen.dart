import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/shared/utils/cover_color.dart';
import 'package:xora/xora.dart';
import 'package:harmony/src/shared/widgets/mini_player.dart';
import 'package:harmony/src/shared/widgets/playlist_artwork.dart';

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({
    super.key,
    required this.title,
    this.cover,
    this.coverPath,
    this.coverData,
    this.totalDuration = Duration.zero,
    this.tracks,
    this.showAppBar = true,
    this.showMiniPlayer = true,
    this.canEditCover = false,
    this.backgroundColor,
    this.onShuffle,
    this.onCoverChanged,
    this.onTrackDismissed,
    this.onTrackQueuedNext,
    this.isFavoritesPlaylist = false,
  });

  final String title;
  final Widget? cover;
  final String? coverPath;
  final String? coverData;
  final Duration totalDuration;

  /// Real tracks. When null, placeholder rows are shown.
  final List<LocalTrack>? tracks;
  final bool showAppBar;
  final bool showMiniPlayer;
  final bool canEditCover;
  final Color? backgroundColor;
  final VoidCallback? onShuffle;
  final Future<void> Function(String? coverPath, String? coverData)?
  onCoverChanged;
  final Future<bool> Function(LocalTrack track)? onTrackDismissed;
  final Future<bool> Function(LocalTrack track)? onTrackQueuedNext;
  final bool isFavoritesPlaylist;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  String? _coverPath;
  String? _coverData;
  String? _colorSource;
  Color? _backgroundColor;
  final Set<String> _dismissedTrackKeys = {};

  String get title => widget.title;
  Widget? get cover => widget.cover;
  Duration get totalDuration => widget.totalDuration;
  List<LocalTrack>? get tracks => widget.tracks;
  bool get showAppBar => widget.showAppBar;
  bool get showMiniPlayer => widget.showMiniPlayer;
  Color? get backgroundColor => _backgroundColor;
  VoidCallback? get onShuffle => widget.onShuffle;

  String? get _displayCoverPath {
    if (_coverPath != null) return _coverPath;
    if (cover != null && _coverData == null) return null;
    if (tracks != null && tracks!.isNotEmpty) return tracks!.first.coverPath;
    return null;
  }

  Color get _textColor =>
      backgroundColor == null || backgroundColor!.computeLuminance() > 0.5
      ? Colors.black87
      : Colors.white;
  Color get _mutedColor =>
      backgroundColor == null || backgroundColor!.computeLuminance() > 0.5
      ? Colors.black54
      : const Color(0xB3FFFFFF);

  @override
  void initState() {
    super.initState();
    _coverPath = widget.coverPath;
    _coverData = widget.coverData;
    _backgroundColor = widget.backgroundColor;
    _refreshBackgroundColor();
  }

  @override
  void didUpdateWidget(covariant PlaylistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverPath != widget.coverPath ||
        oldWidget.coverData != widget.coverData ||
        oldWidget.backgroundColor != widget.backgroundColor ||
        oldWidget.tracks != widget.tracks) {
      _coverPath = widget.coverPath;
      _coverData = widget.coverData;
      _backgroundColor = widget.backgroundColor;
      _colorSource = null;
      _refreshBackgroundColor();
    }
  }

  Future<void> _refreshBackgroundColor() async {
    final data = _coverData;
    final path = _displayCoverPath;
    final source = data != null && data.isNotEmpty
        ? 'data:${data.hashCode}'
        : path;
    if (source == null || source.isEmpty || source == _colorSource) return;
    _colorSource = source;

    try {
      final ImageProvider<Object> provider;
      if (data != null && data.isNotEmpty) {
        provider = MemoryImage(base64Decode(data));
      } else if (isLocalTrackPath(path!)) {
        provider = FileImage(File(path));
      } else {
        return;
      }
      final color = await coverBackgroundColor(provider);
      if (!mounted || _colorSource != source) return;
      setState(() => _backgroundColor = color);
    } catch (_) {}
  }

  Future<void> _pickCover() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: kIsWeb,
      );
      final file = result?.files.isNotEmpty == true
          ? result!.files.first
          : null;
      if (file == null) return;
      String? path;
      String? data;
      if (kIsWeb) {
        final bytes = file.bytes;
        if (bytes == null) throw StateError('Could not read the file bytes.');
        data = base64Encode(bytes);
      } else {
        path = file.path;
        if (path == null || path.isEmpty || !await File(path).exists()) {
          throw StateError('The selected image path is unavailable.');
        }
      }

      final onCoverChanged = widget.onCoverChanged;
      if (onCoverChanged != null) {
        await onCoverChanged(path, data);
      } else {
        await PlaylistsStore.instance.updateCover(
          title,
          coverPath: path,
          coverData: data,
        );
      }
      if (!mounted) return;
      setState(() {
        _coverPath = path;
        _coverData = data;
        _colorSource = null;
      });
      await _refreshBackgroundColor();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not change the cover.')),
        );
      }
    }
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    if (h > 0) return '${h}h ${m}m';
    return '${m}m';
  }

  List<LocalTrack> get _rows {
    if (tracks != null) {
      return sortTracksAlphabetically(
        tracks!.where(
          (track) => !_dismissedTrackKeys.contains(trackPathKey(track.path)),
        ),
      );
    }
    return List.generate(
      20,
      (i) => LocalTrack(
        path: '',
        title: 'Track ${i + 1}',
        artist: 'Artist ${i + 1}',
      ),
    );
  }

  bool get _isLocalPlaylist => title.toLowerCase() == 'local';

  Future<void> _handleTrackDismissed(LocalTrack track) async {
    final pathKey = trackPathKey(track.path);
    setState(() => _dismissedTrackKeys.add(pathKey));

    var removed = false;
    try {
      final callback = widget.onTrackDismissed;
      if (callback != null) {
        removed = await callback(track);
      } else {
        final isFavorites = widget.isFavoritesPlaylist;
        final movedTrack = await LocalMusicService.instance.moveTrackToLocal(
          track,
          preserveFavoriteMembership: !isFavorites,
        );
        if (movedTrack != null) {
          if (isFavorites) {
            FavoritesStore.instance.remove(movedTrack);
          } else {
            PlaylistsStore.instance.removeTrack(title, movedTrack.path);
          }
          removed = true;
        }
      }
    } catch (_) {}

    if (!mounted || removed) return;
    setState(() => _dismissedTrackKeys.remove(pathKey));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not move this track to Local')),
    );
  }

  Future<void> _handleTrackQueuedNext(LocalTrack track) async {
    final callback = widget.onTrackQueuedNext;
    final queued = callback == null
        ? await PlayerService.instance.addNext(track)
        : await callback(track);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          queued
              ? 'Added to play next'
              : 'Could not add this track to the queue',
        ),
      ),
    );
  }

  Future<void> _showAddToPlaylist(LocalTrack track) async {
    await _showAddTracksToPlaylist([track]);
  }

  Future<void> _showAddAllToPlaylist(List<LocalTrack> playlistTracks) async {
    if (playlistTracks.isEmpty) return;
    await _showAddTracksToPlaylist(playlistTracks);
  }

  Future<void> _showAddTracksToPlaylist(List<LocalTrack> tracksToAdd) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ValueListenableBuilder<List<DeviceFolderPlaylist>>(
          valueListenable: LocalMusicService.instance.folderPlaylists,
          builder: (context, deviceFolders, _) =>
              ValueListenableBuilder<List<PlaylistEntry>>(
                valueListenable: PlaylistsStore.instance.playlists,
                builder: (context, allPlaylists, _) {
                  final destinations = allPlaylists
                      .where(
                        (playlist) =>
                            playlist.name != title && playlist.name != 'Local',
                      )
                      .toList();
                  final folderDestinations = deviceFolders
                      .where(
                        (folder) =>
                            folder.name != title && folder.name != 'LOCAL',
                      )
                      .toList();
                  return ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.65,
                    ),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            title: Text(
                              tracksToAdd.length == 1
                                  ? 'Add to playlist'
                                  : 'Add all to playlist',
                            ),
                          ),
                          ListTile(
                            leading: const Icon(Icons.add),
                            title: const Text('New playlist'),
                            onTap: () async {
                              Navigator.of(sheetContext).pop();
                              var playlistName = '';
                              String? name;
                              name = await showDialog<String>(
                                context: this.context,
                                builder: (dialogContext) => AlertDialog(
                                  title: const Text('New playlist'),
                                  content: TextField(
                                    autofocus: true,
                                    onChanged: (value) => playlistName = value,
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(dialogContext),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(
                                        dialogContext,
                                        playlistName.trim(),
                                      ),
                                      child: const Text('Create'),
                                    ),
                                  ],
                                ),
                              );
                              if (name == null || name.isEmpty) return;
                              PlaylistsStore.instance.add(name);
                              await _addTracksToPlaylist(name, tracksToAdd);
                            },
                          ),
                          if (tracksToAdd.length == 1 && title != 'Favorites')
                            ListTile(
                              leading: const Icon(Icons.favorite),
                              title: const Text('Favorites'),
                              onTap: () {
                                FavoritesStore.instance.add(tracksToAdd.first);
                                Navigator.of(sheetContext).pop();
                                _showAddedMessage('Favorites');
                              },
                            ),
                          ...destinations.map(
                            (playlist) => ListTile(
                              title: Text(playlist.name),
                              onTap: () {
                                Navigator.of(sheetContext).pop();
                                _addTracksToPlaylist(
                                  playlist.name,
                                  tracksToAdd,
                                );
                              },
                            ),
                          ),
                          ...folderDestinations.map(
                            (folder) => ListTile(
                              leading: const Icon(Icons.folder_outlined),
                              title: Text(folder.name),
                              subtitle: Text('${folder.tracks.length} songs'),
                              onTap: () async {
                                Navigator.of(sheetContext).pop();
                                var addedCount = 0;
                                for (final track in tracksToAdd) {
                                  if (await LocalMusicService.instance
                                      .addTrackToDeviceFolder(
                                        track,
                                        folder.path,
                                      )) {
                                    addedCount++;
                                  }
                                }
                                if (!mounted) return;
                                if (addedCount > 0) {
                                  _showAddedMessage(folder.name, addedCount);
                                } else {
                                  ScaffoldMessenger.of(this.context)
                                      .showSnackBar(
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
                      ),
                    ),
                  );
                },
              ),
        ),
      ),
    );
  }

  Future<void> _addTracksToPlaylist(
    String playlistName,
    List<LocalTrack> tracksToAdd,
  ) async {
    final preparedTracks = <LocalTrack>[];
    for (final track in tracksToAdd) {
      preparedTracks.add(
        await LocalMusicService.instance.prepareTrackForPlaylistAddition(track),
      );
    }
    if (!mounted) return;
    PlaylistsStore.instance.addTracks(playlistName, preparedTracks);
    _showAddedMessage(playlistName, preparedTracks.length);
  }

  void _showAddedMessage(String playlistName, [int trackCount = 1]) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          trackCount == 1
              ? 'Added to $playlistName'
              : 'Added $trackCount tracks to $playlistName',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final body = Container(color: backgroundColor, child: _buildBody(context));
    final stacked = Stack(
      children: [
        body,
        if (showMiniPlayer)
          const Positioned(
            left: 12,
            right: 12,
            bottom: 20,
            child: MiniPlayer(),
          ),
      ],
    );
    if (!showAppBar) return stacked;
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: showAppBar
          ? XoraMusicTopBar(
              title: title,
              backgroundColor: backgroundColor ?? Colors.transparent,
              foregroundColor: _textColor,
              onBack: () => Navigator.of(context).maybePop(),
              onQr: () {},
              onMore: () {},
            )
          : null,
      body: stacked,
    );
  }

  Widget _buildBody(BuildContext context) {
    final rows = _rows;
    final coverSize = (MediaQuery.sizeOf(context).width * 0.6).clamp(
      160.0,
      260.0,
    );

    return ListenableBuilder(
      listenable: PlayerService.instance,
      builder: (context, _) => CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: coverSize,
                    height: coverSize,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black38,
                          blurRadius: 24,
                          offset: Offset(0, 12),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: GestureDetector(
                        onLongPress: widget.canEditCover ? _pickCover : null,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (cover != null && _coverData == null)
                              cover!
                            else
                              PlaylistArtwork(
                                path: _displayCoverPath,
                                data: _coverData,
                                backgroundColor:
                                    widget.backgroundColor ?? Colors.black26,
                                iconSize: 64,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    '$title · ${_formatDuration(totalDuration)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ListenableBuilder(
                        listenable: PlayerService.instance,
                        builder: (context, _) {
                          final player = PlayerService.instance;
                          final color = player.shuffle
                              ? _textColor
                              : _mutedColor;
                          return _CircleButton(
                            icon: XoraIcons.shuffle,
                            color: color,
                            onPressed: player.toggleShuffle,
                          );
                        },
                      ),
                      const SizedBox(width: 12),
                      _PlayPill(
                        color: backgroundColor,
                        onPressed: rows.isEmpty
                            ? null
                            : () => PlayerService.instance.playPlaylist(
                                rows,
                                playlistName: title,
                                playlistColor: backgroundColor,
                              ),
                      ),
                      const SizedBox(width: 12),
                      _CircleButton(
                        tooltip: 'Add all to another playlist',
                        icon: XoraIcons.plus,
                        color: _textColor,
                        onPressed: tracks == null || rows.isEmpty
                            ? null
                            : () => _showAddAllToPlaylist(rows),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (rows.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  'No tracks',
                  style: TextStyle(color: _mutedColor, fontSize: 15),
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final track = rows[index];
                final row = _TrackRow(
                  track: track,
                  isReal: tracks != null,
                  textColor: _textColor,
                  mutedColor: _mutedColor,
                  onAddToPlaylist: () => _showAddToPlaylist(track),
                  onTap: () {
                    if (tracks != null) {
                      PlayerService.instance.play(
                        track,
                        queue: rows,
                        playlistName: title,
                        playlistColor: backgroundColor,
                      );
                    } else {
                      PlayerService.instance.playQueue(
                        rows,
                        index,
                        playlistName: title,
                        playlistColor: backgroundColor,
                      );
                    }
                  },
                );
                if (tracks == null) return row;
                return Dismissible(
                  key: ValueKey('playlist-track-${trackPathKey(track.path)}'),
                  direction: _isLocalPlaylist
                      ? DismissDirection.startToEnd
                      : DismissDirection.horizontal,
                  confirmDismiss: (direction) async {
                    if (direction != DismissDirection.startToEnd) return true;
                    await _handleTrackQueuedNext(track);
                    return false;
                  },
                  background: Container(
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    color: Colors.green,
                    child: const Icon(Icons.queue_music, color: Colors.white),
                  ),
                  secondaryBackground: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    color: Colors.redAccent,
                    child: const Icon(
                      Icons.move_to_inbox_outlined,
                      color: Colors.white,
                    ),
                  ),
                  onDismissed: (_) => unawaited(_handleTrackDismissed(track)),
                  child: row,
                );
              },
            ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: PlayerService.instance.contentBottomPadding,
            ),
          ),
        ],
      ),
    );
  }
}

class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.track,
    required this.isReal,
    required this.onTap,
    required this.onAddToPlaylist,
    required this.textColor,
    required this.mutedColor,
  });

  final LocalTrack track;
  final bool isReal;
  final VoidCallback onTap;
  final VoidCallback onAddToPlaylist;
  final Color textColor;
  final Color mutedColor;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: XoraArtwork(
                path: track.coverPath,
                width: 48,
                height: 48,
                fallback: Container(
                  width: 48,
                  height: 48,
                  color: Colors.white24,
                  child: XoraIcon(XoraIcons.musicNote, color: textColor),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: mutedColor, fontSize: 13),
                  ),
                ],
              ),
            ),
            if (isReal)
              ValueListenableBuilder<Set<String>>(
                valueListenable: FavoritesStore.instance.paths,
                builder: (context, favs, _) {
                  final fav = favs.contains(track.path);
                  return IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: XoraIcon(
                      fav ? XoraIcons.favorite : XoraIcons.heart,
                      color: fav ? textColor : mutedColor,
                      size: 20,
                    ),
                    onPressed: () =>
                        LocalMusicService.instance.toggleFavorite(track),
                  );
                },
              ),
            if (isReal)
              IconButton(
                tooltip: 'Add to another playlist',
                visualDensity: VisualDensity.compact,
                icon: XoraIcon(XoraIcons.plus, color: mutedColor, size: 20),
                onPressed: onAddToPlaylist,
              ),
          ],
        ),
      ),
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({
    required this.icon,
    this.onPressed,
    this.color,
    this.tooltip,
  });

  final dynamic icon;
  final VoidCallback? onPressed;
  final Color? color;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.white12,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 52,
          height: 52,
          child: Center(
            child: XoraIcon(icon, color: color ?? Colors.white, size: 24),
          ),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

class _PlayPill extends StatelessWidget {
  const _PlayPill({this.onPressed, this.color});

  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final fg = color ?? Colors.black;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              XoraIcon(XoraIcons.playArrow, color: fg, size: 26),
              const SizedBox(width: 4),
              Text(
                'Play',
                style: TextStyle(
                  color: fg,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
