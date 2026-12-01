import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:xora/xora.dart';

import 'package:harmony/src/screens/one/equalizer_screen.dart';
import 'package:harmony/src/screens/one/content_settings_screen.dart';
import 'package:harmony/src/screens/one/devices_settings_screen.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/player_service.dart';

class HarmonySettingsScreen extends StatefulWidget {
  const HarmonySettingsScreen({super.key});

  @override
  State<HarmonySettingsScreen> createState() => _HarmonySettingsScreenState();
}

class _HarmonySettingsScreenState extends State<HarmonySettingsScreen> {
  PermissionStatus? _notificationStatus;
  bool _refreshingLibrary = false;

  bool get _supportsSystemPermissions =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _loadNotificationStatus();
  }

  Future<void> _loadNotificationStatus() async {
    if (!_supportsSystemPermissions) return;
    try {
      final status = await Permission.notification.status;
      if (mounted) setState(() => _notificationStatus = status);
    } catch (_) {
      if (mounted) setState(() => _notificationStatus = null);
    }
  }

  Future<void> _manageNotifications() async {
    if (!_supportsSystemPermissions) return;
    try {
      final current =
          _notificationStatus ?? await Permission.notification.status;
      if (current.isGranted || current == PermissionStatus.provisional) {
        await openAppSettings();
      } else {
        final status = await Permission.notification.request();
        if (status.isPermanentlyDenied) await openAppSettings();
      }
      await _loadNotificationStatus();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo consultar el permiso.')),
        );
      }
    }
  }

  Future<void> _openSystemSettings() async {
    if (!_supportsSystemPermissions) return;
    final opened = await openAppSettings();
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudieron abrir los ajustes del sistema.'),
        ),
      );
    }
  }

  Future<void> _refreshLibrary() async {
    setState(() => _refreshingLibrary = true);
    try {
      final tracks = await LocalMusicService.instance.refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Biblioteca actualizada: ${tracks.length} canciones.'),
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo actualizar la biblioteca.')),
        );
      }
    } finally {
      if (mounted) setState(() => _refreshingLibrary = false);
    }
  }

  Future<void> _chooseSleepTimer() async {
    final minutes = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Temporizador')),
            for (final option in const [0, 15, 30, 45, 60])
              ListTile(
                leading: Icon(
                  option == 0 ? Icons.timer_off_outlined : Icons.timer_outlined,
                ),
                title: Text(option == 0 ? 'Desactivar' : '$option minutos'),
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (minutes == null) return;
    PlayerService.instance.setSleepTimer(
      minutes == 0 ? null : Duration(minutes: minutes),
    );
  }

  Widget _section(String title, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.only(bottom: XoraSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: XoraSpacing.sm),
            child: Text(
              title,
              style: XoraTypography.subtitle.copyWith(
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          XoraCard(child: Column(children: tiles)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerService.instance;
    final canManagePermissions = _supportsSystemPermissions;
    return Scaffold(
      body: Column(
        children: [
          const XoraBackTopBar(title: 'Configuración'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(XoraSpacing.lg),
              children: [
                _section('Sonido y reproducción', [
                  AnimatedBuilder(
                    animation: player,
                    builder: (context, _) => ListTile(
                      leading: const Icon(Icons.equalizer_rounded),
                      title: const Text('Ecualizador'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const EqualizerScreen(),
                        ),
                      ),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: player,
                    builder: (context, _) => Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.compare_arrows_rounded,
                                size: 22,
                              ),
                              const SizedBox(width: 16),
                              const Expanded(
                                child: Text(
                                  'Crossfade',
                                  style: TextStyle(fontWeight: FontWeight.w500),
                                ),
                              ),
                              Text(
                                player.crossfadeSeconds == 0
                                    ? 'Desactivado'
                                    : '${player.crossfadeSeconds} s',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                          Slider(
                            value: player.crossfadeSeconds.toDouble(),
                            min: 0,
                            max: 12,
                            divisions: 6,
                            label: player.crossfadeSeconds == 0
                                ? 'Desactivado'
                                : '${player.crossfadeSeconds} s',
                            onChanged: (value) =>
                                player.setCrossfadeSeconds(value.round()),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AnimatedBuilder(
                    animation: player,
                    builder: (context, _) => ListTile(
                      leading: const Icon(Icons.bedtime_outlined),
                      title: const Text('Temporizador'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _chooseSleepTimer,
                    ),
                  ),
                ]),
                _section('Notificaciones', [
                  ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: const Text('Notificaciones'),
                    trailing: canManagePermissions
                        ? TextButton(
                            onPressed: _manageNotifications,
                            child: Text(
                              _notificationStatus?.isGranted == true
                                  ? 'Gestionar'
                                  : 'Activar',
                            ),
                          )
                        : const Icon(Icons.info_outline),
                    onTap: canManagePermissions ? _manageNotifications : null,
                  ),
                ]),
                _section('Aplicación', [
                  ValueListenableBuilder<ThemeMode>(
                    valueListenable: XoraThemeController.instance.mode,
                    builder: (context, mode, _) => SwitchListTile(
                      secondary: const Icon(Icons.dark_mode_outlined),
                      title: const Text('Tema oscuro'),
                      value: mode == ThemeMode.dark,
                      onChanged: XoraThemeController.instance.setDark,
                    ),
                  ),
                ]),
                _section('Aplicaciones y dispositivos', [
                  ListTile(
                    leading: const Icon(Icons.devices_outlined),
                    title: const Text('Dispositivos'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DevicesSettingsScreen(),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.tune_rounded),
                    title: const Text('Contenido'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ContentSettingsScreen(),
                      ),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.admin_panel_settings_outlined),
                    title: const Text('Permisos'),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: canManagePermissions ? _openSystemSettings : null,
                  ),
                ]),
                _section('Almacenamiento y datos', [
                  ListTile(
                    leading: const Icon(Icons.library_music_outlined),
                    title: const Text('Biblioteca local'),
                    trailing: _refreshingLibrary
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh),
                    onTap: _refreshingLibrary ? null : _refreshLibrary,
                  ),
                ]),
                _section('Acerca de', [
                  const ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('Harmony'),
                  ),
                ]),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
