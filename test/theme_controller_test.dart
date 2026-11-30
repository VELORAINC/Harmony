import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xora/xora.dart';

void main() {
  test(
    'uses the configured default when no theme preference is saved',
    () async {
      SharedPreferences.setMockInitialValues({});

      await XoraThemeController.instance.init(defaultDark: true);

      expect(XoraThemeController.instance.mode.value, ThemeMode.dark);
    },
  );

  test('preserves a saved light theme over the configured default', () async {
    SharedPreferences.setMockInitialValues({'xora_theme_mode': false});

    await XoraThemeController.instance.init(defaultDark: true);

    expect(XoraThemeController.instance.mode.value, ThemeMode.light);
  });
}
