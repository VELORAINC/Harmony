import 'package:audio_service/audio_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/harmony_audio_handler.dart';

void main() {
  group('HarmonyAudioHandler', () {
    test('publishes the current track and queue metadata', () async {
      final handler = HarmonyAudioHandler();
      const tracks = [
        LocalTrack(
          path: '/music/song.mp3',
          title: 'Canción',
          artist: 'Artista',
          album: 'Álbum',
          durationMs: 120000,
          coverPath: '/music/cover.jpg',
        ),
      ];

      handler.updateMedia(tracks, 0);

      final mediaItem = await handler.mediaItem.first;
      expect(mediaItem?.id, '/music/song.mp3');
      expect(mediaItem?.title, 'Canción');
      expect(mediaItem?.artist, 'Artista');
      expect(mediaItem?.album, 'Álbum');
      expect(mediaItem?.duration, const Duration(minutes: 2));
      expect(mediaItem?.artUri, Uri.file('/music/cover.jpg'));
      expect((await handler.queue.first).length, 1);
    });

    test('publishes playback state and notification controls', () {
      final handler = HarmonyAudioHandler();

      handler.updatePlaybackState(
        playing: true,
        position: const Duration(seconds: 15),
        queueIndex: 2,
      );

      final state = handler.playbackState.value;
      expect(state.playing, isTrue);
      expect(state.updatePosition, const Duration(seconds: 15));
      expect(state.queueIndex, 2);
      expect(state.controls, hasLength(3));
      expect(state.controls[1].action, MediaAction.pause);
    });
  });
}
