import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:xora/xora.dart';

import 'package:harmony/src/screens/one/equalizer_screen.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/player_service.dart';

class HarmonySettingsScreen extends StatefulWidget {
  const HarmonySettingsScreen({super.key});

  @override
  State<HarmonySettingsScreen> createState() => _HarmonySettingsScreenState();
}

class _HarmonySettingsScreenState extends State<HarmonySettingsScreen> {
  PermissionStatus? _notificationStatus;
  int _trackCount = LocalMusicService.instance.libraryTracks.value.length;
  bool _refreshingLibrary = false;

  bool get _supportsSystemPermissions =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  String get _deviceName {
    if (kIsWeb) return 'Navegador web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'Android',
      TargetPlatform.iOS => 'iOS',
      TargetPlatform.linux => 'Linux',
      TargetPlatform.macOS => 'macOS',
      TargetPlatform.windows => 'Windows',
      TargetPlatform.fuchsia => 'Fuchsia',
    };
  }

  String _equalizerPresetName(String preset) => switch (preset) {
    'flat' => 'Plano',
    'bass' => 'Graves',
    'pop' => 'Pop',
    'rock' => 'Rock',
    'vocal' => 'Voces',
    'classical' => 'Clásica',
    _ => 'Desactivado',
  };

  @override
  void initState() {
    super.initState();
    LocalMusicService.instance.libraryTracks.addListener(_onLibraryChanged);
    _loadNotificationStatus();
  }

  @override
  void dispose() {
    LocalMusicService.instance.libraryTracks.removeListener(_onLibraryChanged);
    super.dispose();
  }

  void _onLibraryChanged() {
    if (!mounted) return;
    setState(() {
      _trackCount = LocalMusicService.instance.libraryTracks.value.length;
    });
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
      setState(() => _trackCount = tracks.length);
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
            const ListTile(
              title: Text('Temporizador de apagado'),
              subtitle: Text('La reproducción se pausará al terminar.'),
            ),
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

  String _sleepTimerLabel(PlayerService player) {
    final remaining = player.sleepTimerRemaining;
    if (remaining == null) return 'Desactivado';
    final minutes = remaining.inMinutes;
    final seconds = remaining.inSeconds % 60;
    return 'Pausa en $minutes:${seconds.toString().padLeft(2, '0')}';
  }

  Widget _section(String title, List<Widget> tiles) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var index = 0; index < tiles.length; index++) ...[
                  if (index > 0) const Divider(height: 1, indent: 56),
                  tiles[index],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _notificationDescription() {
    if (!_supportsSystemPermissions) {
      return 'Gestionadas por el sistema en $_deviceName';
    }
    final status = _notificationStatus;
    if (status == null) {
      return 'Comprueba los permisos del sistema';
    }
    if (status.isGranted || status == PermissionStatus.provisional) {
      return 'Permitidas en este dispositivo';
    }
    if (status.isPermanentlyDenied) {
      return 'Bloqueadas en los ajustes del sistema';
    }
    return 'Desactivadas en este dispositivo';
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerService.instance;
    final canManagePermissions = _supportsSystemPermissions;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.tune_rounded, size: 22),
            SizedBox(width: 10),
            Text('Configuración'),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _section('Sonido y reproducción', [
            AnimatedBuilder(
              animation: player,
              builder: (context, _) => ListTile(
                leading: const Icon(Icons.equalizer_rounded),
                title: const Text('Ecualizador'),
                subtitle: Text(
                  player.supportsEqualizer
                      ? 'Perfil: ${_equalizerPresetName(player.equalizerPreset)}'
                      : 'Disponible en Android',
                ),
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
                        const Icon(Icons.compare_arrows_rounded, size: 22),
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
              builder: (context, _) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.speed_rounded, size: 22),
                        SizedBox(width: 16),
                        Text(
                          'Velocidad de reproducción',
                          style: TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final speed in const [0.75, 1.0, 1.25, 1.5])
                          ChoiceChip(
                            label: Text('${speed}x'),
                            selected: player.playbackSpeed == speed,
                            onSelected: (_) => player.setPlaybackSpeed(speed),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            AnimatedBuilder(
              animation: player,
              builder: (context, _) => ListTile(
                leading: const Icon(Icons.bedtime_outlined),
                title: const Text('Temporizador de apagado'),
                subtitle: Text(_sleepTimerLabel(player)),
                trailing: const Icon(Icons.chevron_right),
                onTap: _chooseSleepTimer,
              ),
            ),
          ]),
          _section('Notificaciones', [
            ListTile(
              leading: const Icon(Icons.notifications_outlined),
              title: const Text('Notificaciones de reproducción'),
              subtitle: Text(_notificationDescription()),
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
          _section('Reproducción', [
            AnimatedBuilder(
              animation: player,
              builder: (context, _) {
                const shuffleModes = [
                  'Desactivado',
                  'Aleatorio',
                  'Aleatorio inteligente',
                ];
                return ListTile(
                  leading: const Icon(Icons.shuffle),
                  title: const Text('Modo aleatorio'),
                  subtitle: Text(shuffleModes[player.shuffleMode]),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: player.toggleShuffle,
                );
              },
            ),
            AnimatedBuilder(
              animation: player,
              builder: (context, _) {
                const repeatModes = [
                  'Desactivada',
                  'Una repetición',
                  'Dos repeticiones',
                ];
                return ListTile(
                  leading: const Icon(Icons.repeat),
                  title: const Text('Repetición'),
                  subtitle: Text(repeatModes[player.repeatCount]),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: player.toggleRepeat,
                );
              },
            ),
          ]),
          _section('Aplicación', [
            ValueListenableBuilder<ThemeMode>(
              valueListenable: XoraThemeController.instance.mode,
              builder: (context, mode, _) => SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('Tema oscuro'),
                subtitle: const Text('Usar la apariencia oscura de Harmony'),
                value: mode == ThemeMode.dark,
                onChanged: XoraThemeController.instance.setDark,
              ),
            ),
          ]),
          _section('Aplicaciones y dispositivos', [
            ListTile(
              leading: const Icon(Icons.devices_outlined),
              title: const Text('Dispositivo actual'),
              subtitle: Text(_deviceName),
            ),
            ListTile(
              leading: const Icon(Icons.graphic_eq),
              title: const Text('Controles multimedia del sistema'),
              subtitle: Text(
                defaultTargetPlatform == TargetPlatform.android && !kIsWeb
                    ? 'Disponibles en notificaciones y pantalla de bloqueo'
                    : 'Disponibilidad según el sistema operativo',
              ),
            ),
            ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('Permisos de Harmony'),
              subtitle: const Text('Gestionar permisos desde el sistema'),
              trailing: const Icon(Icons.open_in_new),
              onTap: canManagePermissions ? _openSystemSettings : null,
            ),
          ]),
          _section('Almacenamiento y datos', [
            ListTile(
              leading: const Icon(Icons.library_music_outlined),
              title: const Text('Biblioteca local'),
              subtitle: Text('$_trackCount canciones encontradas'),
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
              subtitle: Text('Versión 0.0.1'),
            ),
          ]),
        ],
      ),
    );
  }
}
