import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/services/download_service.dart';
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
    this.onDownload,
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
  final VoidCallback? onDownload;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  String? _coverPath;
  String? _coverData;
  String? _colorSource;
  Color? _backgroundColor;

  String get title => widget.title;
  Widget? get cover => widget.cover;
  Duration get totalDuration => widget.totalDuration;
  List<LocalTrack>? get tracks => widget.tracks;
  bool get showAppBar => widget.showAppBar;
  bool get showMiniPlayer => widget.showMiniPlayer;
  Color? get backgroundColor => _backgroundColor;
  VoidCallback? get onShuffle => widget.onShuffle;
  VoidCallback? get onDownload => widget.onDownload;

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
      } else if (path!.startsWith('http')) {
        provider = NetworkImage(path);
      } else {
        provider = FileImage(File(path));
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
        withData: true,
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
        final directory = await getApplicationSupportDirectory();
        final coversDirectory = Directory(
          p.join(directory.path, 'playlist_covers'),
        );
        await coversDirectory.create(recursive: true);
        final extension =
            file.extension ?? p.extension(file.name).replaceFirst('.', '');
        final safeTitle = title.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final name = '${safeTitle}_${DateTime.now().microsecondsSinceEpoch}';
        final destination = File(
          p.join(
            coversDirectory.path,
            extension.isEmpty ? name : '$name.$extension',
          ),
        );
        if (file.path != null) {
          await File(file.path!).copy(destination.path);
        } else if (file.bytes != null) {
          await destination.writeAsBytes(file.bytes!);
        } else {
          throw StateError('Could not read the file bytes.');
        }
        path = destination.path;
      }

      await PlaylistsStore.instance.updateCover(
        title,
        coverPath: path,
        coverData: data,
      );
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
    if (tracks != null) return sortTracksAlphabetically(tracks!);
    return List.generate(
      20,
      (i) => LocalTrack(
        path: '',
        title: 'Track ${i + 1}',
        artist: 'Artist ${i + 1}',
      ),
    );
  }

  Future<void> _showAddToPlaylist(LocalTrack track) async {
    final controller = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: ValueListenableBuilder<List<PlaylistEntry>>(
          valueListenable: PlaylistsStore.instance.playlists,
          builder: (context, allPlaylists, _) {
            final destinations = allPlaylists
                .where(
                  (playlist) =>
                      playlist.name != title && playlist.name != 'Local',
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
                    const ListTile(title: Text('Add to playlist')),
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: const Text('New playlist'),
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        final name = await showDialog<String>(
                          context: this.context,
                          builder: (dialogContext) => AlertDialog(
                            title: const Text('New playlist'),
                            content: TextField(
                              controller: controller,
                              autofocus: true,
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(
                                  dialogContext,
                                  controller.text.trim(),
                                ),
                                child: const Text('Create'),
                              ),
                            ],
                          ),
                        );
                        if (name == null || name.isEmpty) return;
                        PlaylistsStore.instance.add(name);
                        PlaylistsStore.instance.addTrack(name, track);
                        _showAddedMessage(name);
                      },
                    ),
                    if (title != 'Favorites')
                      ListTile(
                        leading: const Icon(Icons.favorite),
                        title: const Text('Favorites'),
                        onTap: () {
                          FavoritesStore.instance.add(track);
                          Navigator.of(sheetContext).pop();
                          _showAddedMessage('Favorites');
                        },
                      ),
                    ...destinations.map(
                      (playlist) => ListTile(
                        title: Text(playlist.name),
                        onTap: () {
                          PlaylistsStore.instance.addTrack(
                            playlist.name,
                            track,
                          );
                          Navigator.of(sheetContext).pop();
                          _showAddedMessage(playlist.name);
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
    );
    controller.dispose();
  }

  void _showAddedMessage(String playlistName) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Added to $playlistName')));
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

    return CustomScrollView(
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
                          if (widget.canEditCover)
                            Positioned(
                              right: 12,
                              bottom: 12,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black54,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Icon(
                                    Icons.edit,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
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
                        final mode = PlayerService.instance.shuffleMode;
                        final icon = mode == 2
                            ? XoraIcons.wandMagicSparkles
                            : XoraIcons.shuffle;
                        final color = mode == 0 ? _mutedColor : _textColor;
                        return _CircleButton(
                          icon: icon,
                          color: color,
                          onPressed: () =>
                              PlayerService.instance.toggleShuffle(),
                        );
                      },
                    ),
                    const SizedBox(width: 12),
                    _PlayPill(
                      color: backgroundColor,
                      onPressed: rows.isEmpty
                          ? null
                          : () => PlayerService.instance.play(
                              rows.first,
                              queue: rows,
                              playlistName: title,
                              playlistColor: backgroundColor,
                            ),
                    ),
                    const SizedBox(width: 12),
                    _DownloadButton(
                      tracks: rows,
                      textColor: _textColor,
                      onDownload: onDownload,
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
            itemBuilder: (context, index) => _TrackRow(
              track: rows[index],
              isReal: tracks != null,
              textColor: _textColor,
              mutedColor: _mutedColor,
              onAddToPlaylist: () => _showAddToPlaylist(rows[index]),
              onTap: () {
                if (tracks != null) {
                  PlayerService.instance.play(
                    rows[index],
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
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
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
                    onPressed: () => FavoritesStore.instance.toggle(track),
                  );
                },
              ),
            if (isReal)
              IconButton(
                tooltip: 'Add to another playlist',
                visualDensity: VisualDensity.compact,
                icon: XoraIcon(XoraIcons.plus, color: textColor, size: 20),
                onPressed: onAddToPlaylist,
              ),
            XoraIcon(XoraIcons.moreHoriz, color: mutedColor, size: 22),
          ],
        ),
      ),
    );
  }
}

class _DownloadButton extends StatefulWidget {
  const _DownloadButton({
    required this.tracks,
    required this.textColor,
    this.onDownload,
  });

  final List<LocalTrack> tracks;
  final Color textColor;
  final VoidCallback? onDownload;

  @override
  State<_DownloadButton> createState() => _DownloadButtonState();
}

class _DownloadButtonState extends State<_DownloadButton> {
  bool _downloading = false;
  bool? _downloaded;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final d = await DownloadService.instance.isDownloaded(widget.tracks);
    if (mounted) setState(() => _downloaded = d);
  }

  Future<void> _start() async {
    if (widget.onDownload != null) {
      widget.onDownload!();
      return;
    }
    setState(() => _downloading = true);
    final n = await DownloadService.instance.downloadPlaylist(widget.tracks);
    if (!mounted) return;
    setState(() => _downloading = false);
    await _refresh();
    if (mounted) {
      final err = DownloadService.instance.lastError;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            n == 0 ? (err ?? 'Download failed') : 'Downloaded $n tracks',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_downloading) {
      return Material(
        color: Colors.white12,
        shape: const CircleBorder(),
        child: const SizedBox(
          width: 52,
          height: 52,
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
          ),
        ),
      );
    }
    final downloaded = _downloaded == true;
    return _CircleButton(
      icon: downloaded ? XoraIcons.check : XoraIcons.download,
      color: downloaded ? Colors.white : widget.textColor,
      onPressed: downloaded ? null : _start,
    );
  }
}

class _CircleButton extends StatelessWidget {
  const _CircleButton({required this.icon, this.onPressed, this.color});

  final dynamic icon;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Material(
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
