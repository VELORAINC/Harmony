import 'dart:io';

import 'package:flutter/material.dart';

import 'package:xora/xora.dart';
import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/cari_playback_service.dart';
import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/shared/widgets/cached_artwork.dart';
import 'package:harmony/src/shared/utils/cover_color.dart';
import 'package:harmony/src/shared/widgets/playlist_actions.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, this.isCari = false});

  final bool isCari;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  Color _bg = const Color(0xFF121212);
  String? _coverPath;
  bool _showQueue = false;
  bool _isDragging = false;
  double _dragOffset = 0;
  bool get _isCari => widget.isCari && CariPlaybackService.instance.isActive;
  Color get _backgroundColor =>
      _isCari && CariPlaybackService.instance.isSpeaking
      ? const Color(0xFF4A0018)
      : _bg;
  Color get _fg =>
      _backgroundColor.computeLuminance() > 0.5 ? Colors.black : Colors.white;

  void _startDrag(DragStartDetails details) {
    setState(() => _isDragging = true);
  }

  void _updateDrag(DragUpdateDetails details) {
    setState(() {
      _dragOffset = (_dragOffset + details.delta.dy)
          .clamp(0, MediaQuery.of(context).size.height)
          .toDouble();
    });
  }

  void _endDrag(DragEndDetails details) {
    final shouldClose =
        _dragOffset > MediaQuery.of(context).size.height * 0.18 ||
        details.velocity.pixelsPerSecond.dy > 900;
    if (shouldClose) {
      Navigator.maybePop(context);
      return;
    }
    setState(() {
      _isDragging = false;
      _dragOffset = 0;
    });
  }

  void _cancelDrag() {
    setState(() {
      _isDragging = false;
      _dragOffset = 0;
    });
  }

  Future<void> _updateBg(LocalTrack? track, {Color? fallbackColor}) async {
    final path = track?.coverPath;
    if (path == _coverPath && _bg != const Color(0xFF121212)) return;
    _coverPath = path;
    final backgroundFallback =
        fallbackColor ??
        PlayerService.instance.currentPlaylistColor ??
        const Color(0xFF121212);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _coverPath == path) {
        setState(() => _bg = backgroundFallback);
      }
    });
    if (path != null && isLocalTrackPath(path)) {
      try {
        final ImageProvider<Object> provider = FileImage(File(path));
        final color = await coverBackgroundColor(provider);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _coverPath == path) setState(() => _bg = color);
        });
      } catch (_) {}
    }
  }

  String _fmt(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        PlayerService.instance,
        CariPlaybackService.instance,
        FavoritesStore.instance.paths,
      ]),
      builder: (context, _) {
        final player = PlayerService.instance;
        final cari = CariPlaybackService.instance;
        final track = player.currentTrack;
        final displayTrack = _isCari ? cari.currentTrack : track;
        if (!_isCari) {
          _updateBg(track);
        } else if (!cari.isSpeaking) {
          _updateBg(displayTrack, fallbackColor: const Color(0xFF121212));
        }
        final queue = _isCari ? cari.queue : player.queue;
        final currentQueueIndex = _isCari
            ? cari.currentQueueIndex
            : player.currentIndex;
        final topBar = XoraPlayerTopBar(
          title: _isCari
              ? 'Desde ${cari.djName}'
              : 'Desde ${player.currentPlaylistName}',
          backgroundColor: _backgroundColor,
          foregroundColor: _fg,
          onBack: () => Navigator.maybePop(context),
          onMore: () {},
        );

        return AnimatedContainer(
          duration: _isDragging
              ? Duration.zero
              : const Duration(milliseconds: 220),
          transform: Matrix4.translationValues(0, _dragOffset, 0),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: Scaffold(
              backgroundColor: _backgroundColor,
              appBar: PreferredSize(
                preferredSize: topBar.preferredSize,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: _startDrag,
                  onVerticalDragUpdate: _updateDrag,
                  onVerticalDragEnd: _endDrag,
                  onVerticalDragCancel: _cancelDrag,
                  child: topBar,
                ),
              ),
              body: SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 12,
                        ),
                        child: Column(
                          children: [
                            if (!_showQueue) ...[
                              Expanded(
                                flex: 5,
                                child: Center(
                                  child: AspectRatio(
                                    aspectRatio: 1,
                                    child: Container(
                                      decoration: const BoxDecoration(
                                        borderRadius: BorderRadius.all(
                                          Radius.circular(24),
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black38,
                                            blurRadius: 24,
                                            offset: Offset(0, 12),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(24),
                                        child: _isCari && cari.isSpeaking
                                            ? Image.asset(
                                                'assets/Logo-Cari.png',
                                                width: double.infinity,
                                                height: double.infinity,
                                                fit: BoxFit.cover,
                                              )
                                            : displayTrack != null
                                            ? CachedArtwork(
                                                path: displayTrack.coverPath,
                                                width: double.infinity,
                                                height: double.infinity,
                                                fallback: Container(
                                                  color: Colors.grey.shade800,
                                                  child: XoraIcon(
                                                    XoraIcons.musicNote,
                                                    size: 64,
                                                    color: _fg,
                                                  ),
                                                ),
                                              )
                                            : Container(
                                                color: Colors.grey.shade800,
                                                child: XoraIcon(
                                                  XoraIcons.musicNote,
                                                  size: 64,
                                                  color: _fg,
                                                ),
                                              ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 24),
                              Text(
                                _isCari && cari.isSpeaking
                                    ? 'CARI'
                                    : displayTrack?.title ?? 'No track',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _fg,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                cari.isSpeaking
                                    ? 'DJ CARI'
                                    : displayTrack?.artist ??
                                          (_isCari ? 'DJ CARI' : ''),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _fg.withValues(alpha: 0.7),
                                  fontSize: 16,
                                ),
                              ),
                            ],
                            if (_showQueue) ...[
                              Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Cola de reproducción (${queue.length})',
                                  style: TextStyle(
                                    color: _fg,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_showQueue) ...[
                              Expanded(
                                child: queue.isEmpty
                                    ? Center(
                                        child: Text(
                                          'No tracks in queue',
                                          style: TextStyle(
                                            color: _fg.withValues(alpha: 0.7),
                                          ),
                                        ),
                                      )
                                    : ReorderableListView.builder(
                                        itemCount: queue.length,
                                        onReorderItem: (oldIndex, newIndex) {
                                          if (!_isCari) {
                                            player.moveQueueItem(
                                              oldIndex,
                                              newIndex,
                                            );
                                          }
                                        },
                                        itemBuilder: (context, index) {
                                          final queuedTrack = queue[index];
                                          final isCurrent =
                                              index == currentQueueIndex;
                                          return Padding(
                                            key: ValueKey(
                                              '${trackPathKey(queuedTrack.path)}_$index',
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 4,
                                            ),
                                            child: Container(
                                              decoration: isCurrent
                                                  ? BoxDecoration(
                                                      color: _fg.withValues(
                                                        alpha: 0.1,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                    )
                                                  : null,
                                              padding: const EdgeInsets.all(6),
                                              child: Row(
                                                children: [
                                                  ClipRRect(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                    child: CachedArtwork(
                                                      path:
                                                          queuedTrack.coverPath,
                                                      width: 44,
                                                      height: 44,
                                                      fallback: Container(
                                                        width: 44,
                                                        height: 44,
                                                        color: Colors
                                                            .grey
                                                            .shade800,
                                                        child: XoraIcon(
                                                          XoraIcons.musicNote,
                                                          color: _fg,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          queuedTrack.title,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color: _fg
                                                                .withValues(
                                                                  alpha: 0.9,
                                                                ),
                                                            fontWeight:
                                                                isCurrent
                                                                ? FontWeight
                                                                      .bold
                                                                : FontWeight
                                                                      .w600,
                                                            fontSize: 13,
                                                          ),
                                                        ),
                                                        Text(
                                                          isCurrent
                                                              ? 'Reproduciendo · ${queuedTrack.artist}'
                                                              : queuedTrack
                                                                    .artist,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color: _fg
                                                                .withValues(
                                                                  alpha: 0.6,
                                                                ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  if (isCurrent)
                                                    Icon(
                                                      Icons.equalizer,
                                                      color: _fg,
                                                    )
                                                  else if (!_isCari)
                                                    ReorderableDragStartListener(
                                                      index: index,
                                                      child: XoraIcon(
                                                        XoraIcons.grip,
                                                        size: 20,
                                                        color: _fg,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            if (_isCari && !cari.isPlayingSongs) ...[
                              const SizedBox(height: 16),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: cari.isSpeaking ? null : 0,
                                  minHeight: 6,
                                  color: _fg,
                                  backgroundColor: _fg.withValues(alpha: 0.3),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ] else ...[
                              const SizedBox(height: 16),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 6,
                                  thumbShape: SliderComponentShape.noThumb,
                                  overlayShape: SliderComponentShape.noOverlay,
                                  activeTrackColor: _fg,
                                  inactiveTrackColor: _fg.withValues(
                                    alpha: 0.3,
                                  ),
                                ),
                                child: Slider(
                                  value: player.duration.inMilliseconds > 0
                                      ? player.position.inMilliseconds
                                            .clamp(
                                              0,
                                              player.duration.inMilliseconds,
                                            )
                                            .toDouble()
                                      : 0,
                                  max: player.duration.inMilliseconds > 0
                                      ? player.duration.inMilliseconds
                                            .toDouble()
                                      : 1,
                                  onChanged: (v) => player.seek(
                                    Duration(milliseconds: v.round()),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _fmt(player.position),
                                    style: TextStyle(
                                      color: _fg.withValues(alpha: 0.7),
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    _fmt(player.duration),
                                    style: TextStyle(
                                      color: _fg.withValues(alpha: 0.7),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconButton(
                                  icon: XoraIcon(
                                    XoraIcons.skipPrevious,
                                    color: _fg,
                                    size: 28,
                                  ),
                                  onPressed: _isCari
                                      ? cari.previous
                                      : player.previous,
                                ),
                                const SizedBox(width: 24),
                                GestureDetector(
                                  onTap: _isCari
                                      ? cari.togglePlayback
                                      : player.togglePlayPause,
                                  child: Container(
                                    width: 72,
                                    height: 72,
                                    decoration: BoxDecoration(
                                      color: _fg,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Center(
                                      child: XoraIcon(
                                        (_isCari
                                                ? cari.isPlaying
                                                : player.isPlaying)
                                            ? XoraIcons.pause
                                            : XoraIcons.playArrow,
                                        color: _backgroundColor,
                                        size: 28,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 24),
                                IconButton(
                                  icon: XoraIcon(
                                    XoraIcons.skipNext,
                                    color: _fg,
                                    size: 28,
                                  ),
                                  onPressed: _isCari ? cari.next : player.next,
                                ),
                              ],
                            ),
                            if (_isCari) ...[
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  IconButton(
                                    tooltip: 'Add to playlist',
                                    icon: XoraIcon(
                                      XoraIcons.plus,
                                      color: _fg,
                                      size: 28,
                                    ),
                                    onPressed: displayTrack == null
                                        ? null
                                        : () => showTrackPlaylistOptions(
                                            context,
                                            displayTrack,
                                          ),
                                  ),
                                  IconButton(
                                    tooltip: 'Add to favorites',
                                    icon: XoraIcon(
                                      displayTrack != null &&
                                              FavoritesStore.instance
                                                  .isFavorite(displayTrack)
                                          ? XoraIcons.favorite
                                          : XoraIcons.heart,
                                      color: _fg,
                                    ),
                                    onPressed: displayTrack == null
                                        ? null
                                        : () => LocalMusicService.instance
                                              .toggleFavorite(displayTrack),
                                  ),
                                  IconButton(
                                    tooltip: 'Repeat voice line',
                                    icon: cari.repeatCurrent
                                        ? Text(
                                            '1',
                                            style: TextStyle(
                                              color: _fg,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 18,
                                            ),
                                          )
                                        : XoraIcon(
                                            XoraIcons.repeat,
                                            color: _fg.withValues(alpha: 0.5),
                                          ),
                                    onPressed: cari.toggleRepeat,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                            ] else ...[
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  IconButton(
                                    tooltip: 'Add to playlist',
                                    icon: XoraIcon(
                                      XoraIcons.plus,
                                      color: _fg,
                                      size: 28,
                                    ),
                                    onPressed: track == null
                                        ? null
                                        : () => showTrackPlaylistOptions(
                                            context,
                                            track,
                                          ),
                                  ),
                                  IconButton(
                                    icon: XoraIcon(
                                      (track != null &&
                                              FavoritesStore
                                                  .instance
                                                  .paths
                                                  .value
                                                  .contains(track.path))
                                          ? XoraIcons.favorite
                                          : XoraIcons.heart,
                                      color: _fg,
                                    ),
                                    onPressed: () async {
                                      if (track != null) {
                                        await LocalMusicService.instance
                                            .toggleFavorite(track);
                                      }
                                    },
                                  ),
                                  IconButton(
                                    icon: XoraIcon(
                                      XoraIcons.shuffle,
                                      color: player.shuffle
                                          ? _fg
                                          : _fg.withValues(alpha: 0.5),
                                    ),
                                    onPressed: player.toggleShuffle,
                                  ),
                                  IconButton(
                                    icon: player.repeatCount > 0
                                        ? Text(
                                            '${player.repeatCount}',
                                            style: TextStyle(
                                              color: _fg,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 18,
                                            ),
                                          )
                                        : XoraIcon(
                                            XoraIcons.repeat,
                                            color: _fg.withValues(alpha: 0.5),
                                          ),
                                    onPressed: player.toggleRepeat,
                                  ),
                                  IconButton(
                                    tooltip: 'Queue',
                                    icon: XoraIcon(
                                      XoraIcons.queueMusic,
                                      color: _showQueue
                                          ? _fg
                                          : _fg.withValues(alpha: 0.5),
                                    ),
                                    onPressed: () => setState(
                                      () => _showQueue = !_showQueue,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class LyricsScreen extends StatelessWidget {
  const LyricsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              Row(
                children: [
                  IconButton(
                    icon: XoraIcon(XoraIcons.arrowBack, color: Colors.white),
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  const Expanded(
                    child: Text(
                      'Lyrics',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const Expanded(
                child: Center(
                  child: Text(
                    'Sorry, lyrics are not available yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 22),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
