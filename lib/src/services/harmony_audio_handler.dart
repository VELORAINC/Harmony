import 'package:audio_service/audio_service.dart';

import 'package:harmony/src/models/local_track.dart';

class HarmonyAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  static const _nowPlayingMediaId = 'harmony_now_playing';
  Future<void> Function()? onPlayRequested;
  Future<void> Function()? onPauseRequested;
  Future<void> Function()? onNextRequested;
  Future<void> Function()? onPreviousRequested;
  Future<void> Function(Duration position)? onSeekRequested;

  void updateMedia(List<LocalTrack> tracks, int currentIndex) {
    final items = tracks.map(mediaItemFor).toList();
    queue.add(items);
    if (currentIndex >= 0 && currentIndex < items.length) {
      mediaItem.add(items[currentIndex]);
    }
  }

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    if (parentMediaId == AudioService.browsableRootId) {
      return const [
        MediaItem(
          id: _nowPlayingMediaId,
          title: 'Reproduciendo',
          playable: false,
        ),
      ];
    }
    if (parentMediaId == _nowPlayingMediaId) {
      final currentItem = mediaItem.value;
      return currentItem == null ? [] : [currentItem];
    }
    return [];
  }

  @override
  Future<MediaItem?> getMediaItem(String mediaId) async {
    if (mediaId == _nowPlayingMediaId) {
      return const MediaItem(
        id: _nowPlayingMediaId,
        title: 'Reproduciendo',
        playable: false,
      );
    }
    final currentItem = mediaItem.value;
    return currentItem?.id == mediaId ? currentItem : null;
  }

  void updatePlaybackState({
    required bool playing,
    required Duration position,
    required int queueIndex,
  }) {
    playbackState.add(
      PlaybackState(
        controls: [
          MediaControl.skipToPrevious,
          playing ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {MediaAction.seek},
        androidCompactActionIndices: const [0, 1, 2],
        processingState: AudioProcessingState.ready,
        playing: playing,
        updatePosition: position,
        bufferedPosition: position,
        speed: 1,
        queueIndex: queueIndex,
      ),
    );
  }

  static MediaItem mediaItemFor(LocalTrack track) {
    final coverPath = track.coverPath?.trim();
    final Uri? artUri;
    if (coverPath == null || coverPath.isEmpty) {
      artUri = null;
    } else if (isLocalTrackPath(coverPath)) {
      artUri = Uri.file(coverPath);
    } else {
      artUri = null;
    }

    return MediaItem(
      id: track.path,
      title: track.title,
      artist: track.artist,
      album: track.album,
      duration: track.durationMs > 0
          ? Duration(milliseconds: track.durationMs)
          : null,
      artUri: artUri,
    );
  }

  @override
  Future<void> play() async => onPlayRequested?.call();

  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    if (mediaItem.value?.id == mediaId) await play();
  }

  @override
  Future<void> pause() async => onPauseRequested?.call();

  @override
  Future<void> stop() async {
    await onPauseRequested?.call();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) async => onSeekRequested?.call(position);

  @override
  Future<void> skipToNext() async => onNextRequested?.call();

  @override
  Future<void> skipToPrevious() async => onPreviousRequested?.call();
}
