import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// "Sonso 0.5.0 (build 8)", read from the installed app.
class AppVersionText extends StatelessWidget {
  const AppVersionText({super.key, this.style});
  final TextStyle? style;

  static Future<String> load() async {
    final info = await PackageInfo.fromPlatform();
    return 'Sonso ${info.version} (build ${info.buildNumber})';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: load(),
    builder: (context, snap) => Text(
      snap.data ?? 'Sonso',
      style:
          style ??
          Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}
