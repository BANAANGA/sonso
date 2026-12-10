import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'settings/app_settings.dart';

import 'package:package_info_plus/package_info_plus.dart';

import 'share/share_receiver.dart';
import 'sonos/sonos_controller.dart';
import 'spotify/spotify_auth.dart';
import 'spotify/spotify_links.dart';
import 'ui/classic/classic_home.dart';
import 'ui/home_page.dart';
import 'ui/modern/modern_home.dart';
import 'ui/s2/s2_home.dart';
import 'ui/nerd/nerd_home.dart';
import 'ui/orbit/orbit_home.dart';
import 'ui/sonsify/sonsify_home.dart';
import 'ui/play_link_sheet.dart';
import 'ui/themes.dart';
import 'update/app_updater.dart';

void main() {
  runApp(const SonsoApp());
}

class SonsoApp extends StatefulWidget {
  const SonsoApp({super.key});

  @override
  State<SonsoApp> createState() => _SonsoAppState();
}

class _SonsoAppState extends State<SonsoApp> {
  final controller = SonosController();
  final spotify = SpotifyAuth();
  final settings = AppSettings();
  final shares = ShareReceiver();
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<String>? _shareSub;

  @override
  void initState() {
    super.initState();
    controller.start();
    settings.addListener(_syncSettings);
    _startSettingsAndSpotify();
    _shareSub = shares.shares.listen(_onShared);
    shares.start();
    if (Platform.isMacOS || Platform.isWindows) _checkForUpdate();
  }

  /// macOS and Windows have no store to update from: look on GitHub and offer to install.
  Future<void> _checkForUpdate() async {
    await Future<void>.delayed(const Duration(seconds: 4));
    final current = (await PackageInfo.fromPlatform()).version;
    final update = await checkForUpdate(current);
    if (update == null || !mounted) return;
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update available'),
        content: Text('Sonso ${update.version} is ready. Install it now?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Update and restart'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    _messengerKey.currentState?.showSnackBar(
      const SnackBar(
        content: Text('Downloading the update…'),
        duration: Duration(minutes: 2),
      ),
    );
    try {
      await installUpdate(update);
    } catch (e) {
      _messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Update failed: $e')));
    }
  }

  void _syncSettings() {
    controller.showFavorites = settings.showFavorites;
    controller.showLinkPaste = settings.showLinkPaste;
  }

  Future<void> _startSettingsAndSpotify() async {
    await settings.load();
    spotify.restoreClientId(settings.spotifyClientId);
    await spotify.init();
  }

  /// "Share → Sonso" from the Spotify app: ask which group should play it.
  Future<void> _onShared(String text) async {
    final ref = await resolveSpotifyLink(text);
    if (ref == null) {
      _messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('That is not a Spotify link')),
      );
      return;
    }
    // Wait (briefly) for the first speaker search after a cold start.
    for (var i = 0; i < 50 && controller.groups.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    final context = _navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    await showPlayLinkSheet(context, controller, ref);
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    shares.dispose();
    controller.dispose();
    spotify.dispose();
    settings.removeListener(_syncSettings);
    settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final id = settings.theme;
        return MaterialApp(
          title: 'Sonso',
          debugShowCheckedModeBanner: false,
          navigatorKey: _navigatorKey,
          scaffoldMessengerKey: _messengerKey,
          theme: buildTheme(
            id,
            Brightness.light,
            accent: settings.accentColor,
            background: settings.backgroundColor,
          ),
          darkTheme: buildTheme(
            id,
            Brightness.dark,
            accent: settings.accentColor,
            background: settings.backgroundColor,
          ),
          themeMode: themeInfo[id]!.darkOnly
              ? ThemeMode.dark
              : settings.themeMode,
          // Every theme but the default brings its own interface.
          home: switch (id) {
            AppThemeId.spotify => SonsifyHome(
              controller: controller,
              spotify: spotify,
              settings: settings,
            ),
            AppThemeId.nerd => NerdHome(
              controller: controller,
              spotify: spotify,
              settings: settings,
            ),
            AppThemeId.orbit => OrbitHome(
              controller: controller,
              spotify: spotify,
              settings: settings,
            ),
            AppThemeId.sonosToday => ModernHome(
              controller: controller,
              spotify: spotify,
              settings: settings,
            ),
            AppThemeId.sonosS2 => S2Home(
              controller: controller,
              spotify: spotify,
              settings: settings,
            ),
            AppThemeId.sonosClassic => ClassicHome(
              controller: controller,
              spotify: spotify,
              settings: settings,
            ),
            AppThemeId.standard => HomePage(
              controller: controller,
              spotify: spotify,
              settings: settings,
            ),
          },
        );
      },
    );
  }
}
