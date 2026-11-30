import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundles the Favorites and Local cover images', () async {
    await expectLater(rootBundle.load('assets/Logo-Favoritos.png'), completes);
    await expectLater(rootBundle.load('assets/Logo-Local.png'), completes);
  });
}
