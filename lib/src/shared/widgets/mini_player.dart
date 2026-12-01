import 'package:xora/xora.dart';
import 'package:flutter/material.dart';

import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/services/cari_playback_service.dart';
import 'package:harmony/src/screens/one/player_screen.dart';
import 'package:harmony/src/shared/widgets/cached_artwork.dart';
import 'package:harmony/src/shared/widgets/playlist_actions.dart';

class MiniPlayer extends StatefulWidget {
  const MiniPlayer({super.key});

  @override
  State<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<MiniPlayer> {
  final PlayerService _player = PlayerService.instance;
  final CariPlaybackService _cari = CariPlaybackService.instance;
  double _dragOffset = 0;
  bool _dismissed = false;
  String? _dismissedContentKey;

  @override
  void initState() {
    super.initState();
    _player.addListener(_onPlayerChanged);
    _cari.addListener(_onPlayerChanged);
  }

  @override
  void dispose() {
    _player.removeListener(_onPlayerChanged);
    _cari.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    final contentKey = _cari.isActive ? 'cari' : _player.currentTrack?.path;
    if (_dismissed && contentKey != _dismissedContentKey) {
      setState(() {
        _dismissed = false;
        _dismissedContentKey = null;
      });
    }
  }

  void _updateDrag(DragUpdateDetails details) {
    final height = MediaQuery.of(context).size.height;
    setState(() {
      _dragOffset = (_dragOffset + details.delta.dy)
          .clamp(-height, height)
          .toDouble();
    });
  }

  void _endDrag(DragEndDetails details) {
    final height = MediaQuery.of(context).size.height;
    final velocity = details.velocity.pixelsPerSecond.dy;
    final shouldDismiss =
        _dragOffset > height * 0.12 || (velocity > 700 && _dragOffset >= 0);
    final shouldExpand =
        _dragOffset < -height * 0.12 || (velocity < -700 && _dragOffset <= 0);

    if (shouldDismiss) {
      setState(() {
        _dismissed = true;
        _dismissedContentKey = _cari.isActive
            ? 'cari'
            : _player.currentTrack?.path;
        _dragOffset = 0;
      });
      if (_cari.isActive) _cari.deactivate();
      return;
    }
    setState(() => _dragOffset = 0);
    if (shouldExpand) _openPlayer();
  }

  void _cancelDrag() => setState(() => _dragOffset = 0);

  void _openPlayer() {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (context, animation, secondaryAnimation) =>
            PlayerScreen(isCari: _cari.isActive),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_player, _cari]),
      builder: (context, _) {
        final track = _player.currentTrack;
        final cariActive = _cari.isActive;
        final isCari = cariActive && _cari.isSpeaking;
        if (track == null && !isCari) return const SizedBox.shrink();
        return IgnorePointer(
          ignoring: _dismissed,
          child: AnimatedSlide(
            offset: _dismissed ? const Offset(0, 3) : Offset.zero,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInCubic,
            child: Transform.translate(
              offset: Offset(0, _dragOffset),
              child: GestureDetector(
                onTap: _openPlayer,
                onVerticalDragUpdate: _updateDrag,
                onVerticalDragEnd: _endDrag,
                onVerticalDragCancel: _cancelDrag,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 12,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: SizedBox(
                        width: double.infinity,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.surface,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: Theme.of(context).colorScheme.outline,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x14000000),
                                blurRadius: 12,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Hero(
                                      tag: PlayerScreen.artworkHeroTag,
                                      child: isCari
                                          ? ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                              child: Image.asset(
                                                'assets/Logo-Cari.png',
                                                width: 40,
                                                height: 40,
                                                fit: BoxFit.cover,
                                              ),
                                            )
                                          : CachedArtwork(
                                              path: track!.coverPath,
                                              width: 40,
                                              height: 40,
                                              borderRadius:
                                                  BorderRadius.circular(9),
                                              fallback: Container(
                                                width: 40,
                                                height: 40,
                                                color: Colors.grey.shade300,
                                                child: const XoraIcon(
                                                  XoraIcons.musicNote,
                                                ),
                                              ),
                                            ),
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            isCari ? 'CARI' : track!.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 12,
                                            ),
                                          ),
                                          Text(
                                            isCari ? 'DJ CARI' : track!.artist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 8),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                width: 1,
                                height: 28,
                                color: Theme.of(context).colorScheme.outline,
                              ),
                              const SizedBox(width: 4),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!cariActive)
                                    Hero(
                                      tag: PlayerScreen.addHeroTag,
                                      child: IconButton(
                                        constraints:
                                            const BoxConstraints.tightFor(
                                              width: 36,
                                              height: 36,
                                            ),
                                        padding: EdgeInsets.zero,
                                        visualDensity: VisualDensity.compact,
                                        icon: const XoraIcon(XoraIcons.plus),
                                        onPressed: () =>
                                            showTrackPlaylistOptions(
                                              context,
                                              track!,
                                            ),
                                      ),
                                    ),
                                  Hero(
                                    tag: PlayerScreen.playHeroTag,
                                    child: IconButton(
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 36,
                                            height: 36,
                                          ),
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      icon: XoraIcon(
                                        (cariActive
                                                ? _cari.isPlaying
                                                : _player.isPlaying)
                                            ? XoraIcons.pause
                                            : XoraIcons.playArrow,
                                      ),
                                      onPressed: cariActive
                                          ? _cari.togglePlayback
                                          : _player.togglePlay,
                                    ),
                                  ),
                                  Hero(
                                    tag: PlayerScreen.nextHeroTag,
                                    child: IconButton(
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 36,
                                            height: 36,
                                          ),
                                      padding: EdgeInsets.zero,
                                      visualDensity: VisualDensity.compact,
                                      icon: const XoraIcon(XoraIcons.skipNext),
                                      onPressed: cariActive
                                          ? _cari.next
                                          : _player.next,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
