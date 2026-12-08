import 'package:material_ui/material_ui.dart';

import 'sonos/sonos_controller.dart';
import 'spotify/spotify_auth.dart';
import 'ui/home_page.dart';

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

  @override
  void initState() {
    super.initState();
    controller.start();
    spotify.init();
  }

  @override
  void dispose() {
    controller.dispose();
    spotify.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2E7D6B);
    return MaterialApp(
      title: 'Sonso',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, brightness: Brightness.dark),
      home: HomePage(controller: controller, spotify: spotify),
    );
  }
}
