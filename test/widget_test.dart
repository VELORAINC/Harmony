import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:xora/xora.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/shared/widgets/harmony_asset_cover.dart';

void main() {
  test('only local file paths are accepted for tracks', () {
    expect(isLocalTrackPath('/music/song.mp3'), isTrue);
    expect(isLocalTrackPath(r'C:\Music\song.mp3'), isTrue);
    expect(isLocalTrackPath('https://example.com/song.mp3'), isFalse);
    expect(isLocalTrackPath(''), isFalse);
  });

  testWidgets('missing cover assets show the placeholder icon', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 100,
          height: 100,
          child: HarmonyAssetCover(
            path: 'assets/missing-cover.png',
            backgroundColor: Color(0xFF000000),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(XoraIcon), findsOneWidget);
  });
}
