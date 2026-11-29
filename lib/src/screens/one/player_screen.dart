import 'dart:io';

import 'package:flutter/material.dart';

import 'package:xora/xora.dart';
import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/shared/widgets/cached_artwork.dart';
import 'package:harmony/src/shared/utils/cover_color.dart';
import 'package:harmony/src/services/webview_player_service.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  Color _bg = const Color(0xFF121212);
  String? _coverPath;
  bool _showQueue = false;
  bool _muted = true;
  Color get _fg => _bg.computeLuminance() > 0.5 ? Colors.black : Colors.white;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WebViewPlayerService.instance.onMutedChanged = (m) {
      if (mounted) setState(() => _muted = m);
    };
    _muted = WebViewPlayerService.instance.muted;
  }

  Future<void> _updateBg(LocalTrack? track) async {
    final path = track?.coverPath;
    if (path == _coverPath && _bg != const Color(0xFF121212)) return;
    _coverPath = path;
    final fallbackColor =
        PlayerService.instance.currentPlaylistColor ?? const Color(0xFF121212);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _bg = fallbackColor);
    });
    if (path != null && path.isNotEmpty) {
      try {
        final ImageProvider<Object> provider;
        if (path.startsWith('http')) {
          provider = NetworkImage(path);
        } else {
          provider = FileImage(File(path));
        }
        final color = await coverBackgroundColor(provider);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _bg = color);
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
      listenable: PlayerService.instance,
      builder: (context, _) {
        final player = PlayerService.instance;
        final track = player.currentTrack;
        _updateBg(track);
        final queue = player.queue;
        final startIndex = (player.currentIndex + 1).clamp(0, queue.length);
        final upcoming = queue.sublist(startIndex);

        return Scaffold(
          backgroundColor: _bg,
          appBar: XoraPlayerTopBar(
            title: 'Desde ${player.currentPlaylistName}',
            backgroundColor: _bg,
            foregroundColor: _fg,
            onBack: () => Navigator.maybePop(context),
            onMore: () {},
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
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
                              child: track != null
                                  ? CachedArtwork(
                                      path: track.coverPath,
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
                      track?.title ?? 'No track',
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
                      track?.artist ?? '',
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
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: CachedArtwork(
                            path: track?.coverPath,
                            width: 52,
                            height: 52,
                            fallback: Container(
                              width: 52,
                              height: 52,
                              color: Colors.grey.shade800,
                              child: XoraIcon(XoraIcons.musicNote, color: _fg),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track?.title ?? 'No track',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _fg,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                track?.artist ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: _fg.withValues(alpha: 0.7),
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_showQueue) ...[
                    Expanded(
                      child: ReorderableListView.builder(
                        itemCount: upcoming.length,
                        onReorderItem: (oldIndex, newIndex) =>
                            player.moveQueueItem(
                              startIndex + oldIndex,
                              startIndex + newIndex,
                            ),
                        itemBuilder: (context, index) {
                          final t = upcoming[index];
                          return Padding(
                            key: ValueKey('${t.path}_${startIndex + index}'),
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: CachedArtwork(
                                    path: t.coverPath,
                                    width: 44,
                                    height: 44,
                                    fallback: Container(
                                      width: 44,
                                      height: 44,
                                      color: Colors.grey.shade800,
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
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        t.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: _fg.withValues(alpha: 0.9),
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                      Text(
                                        t.artist,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: _fg.withValues(alpha: 0.6),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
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
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 16),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 6,
                      thumbShape: SliderComponentShape.noThumb,
                      overlayShape: SliderComponentShape.noOverlay,
                      activeTrackColor: _fg,
                      inactiveTrackColor: _fg.withValues(alpha: 0.3),
                    ),
                    child: Slider(
                      value: player.duration.inMilliseconds > 0
                          ? player.position.inMilliseconds
                                .clamp(0, player.duration.inMilliseconds)
                                .toDouble()
                          : 0,
                      max: player.duration.inMilliseconds > 0
                          ? player.duration.inMilliseconds.toDouble()
                          : 1,
                      onChanged: (v) =>
                          player.seek(Duration(milliseconds: v.round())),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
                        onPressed: player.previous,
                      ),
                      const SizedBox(width: 24),
                      GestureDetector(
                        onTap: player.togglePlayPause,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: _fg,
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: XoraIcon(
                              player.isPlaying
                                  ? XoraIcons.pause
                                  : XoraIcons.playArrow,
                              color: _bg,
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
                        onPressed: player.next,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton(
                        icon: XoraIcon(
                          (track != null &&
                                  FavoritesStore.instance.paths.value.contains(
                                    track.path,
                                  ))
                              ? XoraIcons.favorite
                              : XoraIcons.heart,
                          color: _fg,
                        ),
                        onPressed: () {
                          if (track != null)
                            FavoritesStore.instance.toggle(track);
                        },
                      ),
                      IconButton(
                        icon: XoraIcon(
                          player.shuffleMode == 2
                              ? XoraIcons.wandMagicSparkles
                              : XoraIcons.shuffle,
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
                        icon: XoraIcon(
                          _muted ? XoraIcons.volumeXmark : XoraIcons.volumeHigh,
                          color: _muted ? _fg.withValues(alpha: 0.5) : _fg,
                        ),
                        onPressed: () {
                          final newMuted = !_muted;
                          setState(() => _muted = newMuted);
                          if (newMuted) {
                            WebViewPlayerService.instance.setMuted(true);
                          } else {
                            WebViewPlayerService.instance.setMuted(false);
                            WebViewPlayerService.instance.unmute();
                          }
                        },
                      ),
                      IconButton(
                        icon: XoraIcon(
                          XoraIcons.queueMusic,
                          color: _showQueue ? _fg : _fg.withValues(alpha: 0.5),
                        ),
                        onPressed: () =>
                            setState(() => _showQueue = !_showQueue),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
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
