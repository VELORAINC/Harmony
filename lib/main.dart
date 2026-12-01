import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:audio_service/audio_service.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:xora/xora.dart';
import 'package:harmony/src/screens/one/home_screen.dart';
import 'package:harmony/src/screens/one/harmony_settings_screen.dart';
import 'package:harmony/src/screens/one/playlists_screen.dart';
import 'package:harmony/src/screens/one/player_screen.dart';
import 'package:harmony/src/screens/one/search_screen.dart';
import 'package:harmony/src/services/cari_playback_service.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/harmony_audio_handler.dart';
import 'package:harmony/src/services/harmony_settings_store.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/shared/widgets/mini_player.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await XoraThemeController.instance.init(defaultDark: true);
  await HarmonySettingsStore.instance.load();
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await [
      Permission.audio,
      Permission.photos,
      Permission.notification,
    ].request();
    final audioHandler = await AudioService.init(
      builder: HarmonyAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.velora.harmony.audio',
        androidNotificationChannelName: 'Music playback',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
        androidNotificationIcon: 'mipmap/ic_launcher',
      ),
    );
    PlayerService.instance.attachAudioHandler(audioHandler);
  }
  // Preload local music cache (Rust-backed metadata) without blocking UI.
  LocalMusicService.instance.scan();
  runApp(const HarmonyApp());
}

class HarmonyApp extends StatelessWidget {
  const HarmonyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: XoraThemeController.instance.mode,
      builder: (context, mode, _) {
        return MaterialApp(
          title: 'Harmony',
          debugShowCheckedModeBanner: false,
          theme: XoraTheme.light(brand: XoraBrand.harmony),
          darkTheme: XoraTheme.dark(brand: XoraBrand.harmony),
          themeMode: mode,
          home: HarmonyHome(
            dark: mode == ThemeMode.dark,
            onToggleTheme: () =>
                XoraThemeController.instance.setDark(mode != ThemeMode.dark),
          ),
        );
      },
    );
  }
}

class HarmonyHome extends StatefulWidget {
  const HarmonyHome({
    super.key,
    required this.dark,
    required this.onToggleTheme,
  });

  final bool dark;
  final VoidCallback onToggleTheme;

  @override
  State<HarmonyHome> createState() => _HarmonyHomeState();
}

class _HarmonyHomeState extends State<HarmonyHome> {
  int _index = 0;
  String _userName = 'User';
  final PageController _pageController = PageController();

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const HarmonySettingsScreen()),
    );
  }

  void _openCari() {
    unawaited(CariPlaybackService.instance.activate());
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        transitionDuration: const Duration(milliseconds: 420),
        reverseTransitionDuration: const Duration(milliseconds: 320),
        pageBuilder: (context, animation, secondaryAnimation) =>
            const PlayerScreen(isCari: true),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
                .animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                    reverseCurve: Curves.easeInCubic,
                  ),
                ),
            child: child,
          );
        },
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    XoraProfileStore.loadName().then((v) {
      if (v != null && v.trim().isNotEmpty && mounted) {
        setState(() => _userName = v);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      HomeScreen(userName: _userName),
      PlaylistsScreen(),
      SearchScreen(),
    ];
    return Scaffold(
      body: XoraResponsive(
        mobile: Stack(
          children: [
            XoraOne(
              topBar: OneTopBar(
                appName: _index == 1
                    ? 'Library'
                    : _index == 2
                    ? 'Search'
                    : 'Harmony',
                backgroundColor: null,
                avatarBorderColor: Colors.transparent,
                avatar: const XoraIcon(XoraIcons.gear),
                onAvatarTap: _openSettings,
              ),
              bottomBar: AnimatedBuilder(
                animation: HarmonySettingsStore.instance,
                builder: (context, _) => GestureDetector(
                  onHorizontalDragUpdate: (details) {
                    final pos = _pageController.position;
                    final newPixels = (pos.pixels - details.delta.dx).clamp(
                      pos.minScrollExtent,
                      pos.maxScrollExtent,
                    );
                    pos.jumpTo(newPixels);
                    final nearest = (newPixels / pos.viewportDimension)
                        .round()
                        .clamp(0, 2);
                    if (nearest != _index) setState(() => _index = nearest);
                  },
                  onHorizontalDragEnd: (_) {
                    final page = (_pageController.page ?? _index.toDouble())
                        .round()
                        .clamp(0, 2);
                    _pageController.animateToPage(
                      page,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                    );
                    setState(() => _index = page);
                  },
                  child: OneBottomBar(
                    selectedIndex: _index < 2 ? _index : _index + 1,
                    selectedColor: Theme.of(context).colorScheme.primary,
                    onTap: (i) {
                      if (i >= 4) {
                        _showCreatePlaylistDialog(context);
                      } else if (i == 2) {
                        _openCari();
                      } else {
                        final pageIndex = i > 2 ? i - 1 : i;
                        setState(() => _index = pageIndex);
                        _pageController.animateToPage(
                          pageIndex,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                        );
                      }
                    },
                    items: [
                      const OneBottomBarItem(
                        icon: XoraIcon(XoraIcons.home),
                        label: 'Home',
                      ),
                      const OneBottomBarItem(
                        icon: XoraIcon(XoraIcons.music),
                        label: 'Library',
                      ),
                      const OneBottomBarItem(
                        icon: ImageIcon(AssetImage('assets/Icon-Cari.png')),
                        label: 'Cari',
                      ),
                      const OneBottomBarItem(
                        icon: XoraIcon(XoraIcons.magnifyingGlass),
                        label: 'Search',
                      ),
                      if (HarmonySettingsStore.instance.showCreateButton)
                        const OneBottomBarItem(
                          icon: XoraIcon(XoraIcons.plus),
                          label: '+',
                        ),
                    ],
                  ),
                ),
              ),
              child: PageView(
                controller: _pageController,
                onPageChanged: (i) => setState(() => _index = i),
                children: pages,
              ),
            ),
            Positioned(
              left: 5,
              right: 5,
              bottom: 90,
              child: const MiniPlayer(),
            ),
          ],
        ),
        tablet: XoraSlate(
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  onPressed: _openSettings,
                  tooltip: 'Configuración',
                  icon: const XoraIcon(XoraIcons.gear),
                ),
              ),
              Expanded(child: pages[_index.clamp(0, pages.length - 1)]),
            ],
          ),
        ),
        desktop: XoraNexo(
          appName: 'Harmony',
          topItems: [
            NexoSidebarItem(
              label: 'Home',
              icon: XoraIcons.home,
              onTap: () => setState(() => _index = 0),
            ),
            // NexoSidebarItem(label: 'Search', icon: XoraIcons.magnifyingGlass, onTap: () => setState(() => _index = 3)),
            NexoSidebarItem(
              label: 'Search',
              icon: XoraIcons.magnifyingGlass,
              onTap: () => setState(() => _index = 2),
            ),
            NexoSidebarItem(
              label: 'Configuración',
              icon: XoraIcons.gear,
              onTap: _openSettings,
            ),
          ],
          sidebarSections: [
            NexoSidebarSection(
              title: 'Library',
              items: [
                NexoSidebarItem(
                  label: 'Playlists',
                  icon: XoraIcons.music,
                  onTap: () => setState(() => _index = 1),
                ),
              ],
            ),
          ],
          userName: 'User',
          userStatus: 'Premium',
          userInitials: 'U',
          rightPanel: const SizedBox.shrink(),
          appVersion: 'v0.0.1',

          child: pages[_index.clamp(0, pages.length - 1)],
        ),
      ),
    );
  }

  Future<void> _showCreatePlaylistDialog(BuildContext context) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    PlaylistsStore.instance.add(name);
  }
}
