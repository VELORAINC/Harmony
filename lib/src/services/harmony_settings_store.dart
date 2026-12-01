import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HarmonySettingsStore extends ChangeNotifier {
  HarmonySettingsStore._();

  static final instance = HarmonySettingsStore._();

  static const _showCreateButtonKey = 'settings_show_create_button';
  static const _movingArtworkKey = 'settings_moving_artwork';
  static const _gaplessPlaybackKey = 'settings_gapless_playback';
  static const _autoplayKey = 'settings_autoplay';
  static const _normalizeVolumeKey = 'settings_normalize_volume';
  static const _androidAutoEnabledKey = 'settings_android_auto_enabled';
  static const _androidAutoArtworkKey = 'settings_android_auto_artwork';
  static const _androidAutoResumeKey = 'settings_android_auto_resume';

  bool _showCreateButton = true;
  bool _movingArtwork = false;
  bool _gaplessPlayback = false;
  bool _autoplay = false;
  bool _normalizeVolume = false;
  bool _androidAutoEnabled = true;
  bool _androidAutoArtwork = true;
  bool _androidAutoResume = false;

  bool get showCreateButton => _showCreateButton;
  bool get movingArtwork => _movingArtwork;
  bool get gaplessPlayback => _gaplessPlayback;
  bool get autoplay => _autoplay;
  bool get normalizeVolume => _normalizeVolume;
  bool get androidAutoEnabled => _androidAutoEnabled;
  bool get androidAutoArtwork => _androidAutoArtwork;
  bool get androidAutoResume => _androidAutoResume;

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    _showCreateButton = preferences.getBool(_showCreateButtonKey) ?? true;
    _movingArtwork = preferences.getBool(_movingArtworkKey) ?? false;
    _gaplessPlayback = preferences.getBool(_gaplessPlaybackKey) ?? false;
    _autoplay = preferences.getBool(_autoplayKey) ?? false;
    _normalizeVolume = preferences.getBool(_normalizeVolumeKey) ?? false;
    _androidAutoEnabled = preferences.getBool(_androidAutoEnabledKey) ?? true;
    _androidAutoArtwork = preferences.getBool(_androidAutoArtworkKey) ?? true;
    _androidAutoResume = preferences.getBool(_androidAutoResumeKey) ?? false;
    notifyListeners();
  }

  Future<void> setShowCreateButton(bool value) =>
      _saveBool(_showCreateButtonKey, value, () => _showCreateButton = value);

  Future<void> setMovingArtwork(bool value) =>
      _saveBool(_movingArtworkKey, value, () => _movingArtwork = value);

  Future<void> setGaplessPlayback(bool value) =>
      _saveBool(_gaplessPlaybackKey, value, () => _gaplessPlayback = value);

  Future<void> setAutoplay(bool value) =>
      _saveBool(_autoplayKey, value, () => _autoplay = value);

  Future<void> setNormalizeVolume(bool value) =>
      _saveBool(_normalizeVolumeKey, value, () => _normalizeVolume = value);

  Future<void> setAndroidAutoEnabled(bool value) => _saveBool(
    _androidAutoEnabledKey,
    value,
    () => _androidAutoEnabled = value,
  );

  Future<void> setAndroidAutoArtwork(bool value) => _saveBool(
    _androidAutoArtworkKey,
    value,
    () => _androidAutoArtwork = value,
  );

  Future<void> setAndroidAutoResume(bool value) =>
      _saveBool(_androidAutoResumeKey, value, () => _androidAutoResume = value);

  Future<void> _saveBool(String key, bool value, VoidCallback update) async {
    update();
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(key, value);
  }
}
