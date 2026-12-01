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

    test(
      'exposes only the current track through Android Auto browsing',
      () async {
        final handler = HarmonyAudioHandler();
        const track = LocalTrack(
          path: '/music/song.mp3',
          title: 'Canción',
          artist: 'Artista',
        );
        handler.updateMedia([track], 0);

        final rootChildren = await handler.getChildren(
          AudioService.browsableRootId,
        );
        expect(rootChildren, hasLength(1));
        expect(rootChildren.single.id, 'harmony_now_playing');
        expect(rootChildren.single.playable, isFalse);

        final nowPlaying = await handler.getChildren(rootChildren.single.id);
        expect(nowPlaying, hasLength(1));
        expect(nowPlaying.single.id, track.path);
        expect(nowPlaying.single.playable, isTrue);

        var playRequested = false;
        handler.onPlayRequested = () async => playRequested = true;
        await handler.playFromMediaId(track.path);
        expect(playRequested, isTrue);
      },
    );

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
