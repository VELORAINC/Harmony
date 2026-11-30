import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:harmony/src/screens/one/search_screen.dart';
import 'package:harmony/src/services/local_music_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('search filters tracks from the local library', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('harmony_local_search_');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });
    await File('${root.path}/Blue.mp3').writeAsBytes([0]);
    await File('${root.path}/Green.mp3').writeAsBytes([0]);
    final musicService = LocalMusicService.forTesting([root.path]);
    await musicService.scan();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SearchScreen(musicService: musicService)),
      ),
    );
    await tester.pump();

    expect(find.text('Blue'), findsOneWidget);
    expect(find.text('Green'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'green');
    await tester.pump();

    expect(find.text('Green'), findsOneWidget);
    expect(find.text('Blue'), findsNothing);
  });
}
