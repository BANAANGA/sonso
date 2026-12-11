import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// A newer Sonso release that can be installed over the running app.
class AppUpdate {
  const AppUpdate({required this.version, required this.url});
  final String version;

  /// The macOS zip or the Windows installer, whichever fits this computer.
  final String url;
}

/// The release file that updates this platform's app.
String get updateAssetSuffix => Platform.isWindows
    ? '-windows-setup.exe'
    : Platform.isLinux
    ? '-linux-x64.tar.gz'
    : '-macos.zip';

/// The folder Sonso runs from when it was installed from the Linux tarball or
/// the install script (a folder with `sonso`, `lib` and `data`) and the user
/// may write to it. Null for package installs (pacman, deb, rpm, AppImage).
String? linuxInstallDir() {
  if (!Platform.isLinux || Platform.environment.containsKey('APPIMAGE')) {
    return null;
  }
  final dir = File(Platform.resolvedExecutable).parent;
  if (!Directory('${dir.path}/lib').existsSync() ||
      !Directory('${dir.path}/data').existsSync()) {
    return null;
  }
  if (dir.path.startsWith('/usr') || dir.path.startsWith('/opt')) return null;
  try {
    final probe = File('${dir.path}/.write-test')..writeAsStringSync('');
    probe.deleteSync();
    return dir.path;
  } catch (_) {
    return null;
  }
}

/// Whether this install can update itself from inside the app.
bool get canSelfUpdate =>
    Platform.isWindows ||
    (Platform.isMacOS && runningBundle() != null) ||
    linuxInstallDir() != null;

/// True when [latest] ("0.11.0" or "v0.11.0") is newer than [current].
bool isNewerVersion(String latest, String current) {
  List<int> parts(String v) => [
    for (final p
        in v.replaceFirst(RegExp('^v'), '').split('+').first.split('.'))
      int.tryParse(p) ?? 0,
  ];
  final a = parts(latest), b = parts(current);
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Picks this platform's file out of a GitHub "latest release" response, if
/// the release is newer than [current].
AppUpdate? updateFromRelease(
  Map<String, dynamic> release,
  String current, {
  String? suffix,
}) {
  suffix ??= updateAssetSuffix;
  final tag = release['tag_name'] as String?;
  if (tag == null || !isNewerVersion(tag, current)) return null;
  for (final a in (release['assets'] as List? ?? []).whereType<Map>()) {
    final name = a['name'] as String? ?? '';
    final url = a['browser_download_url'] as String?;
    if (name.endsWith(suffix) && url != null) {
      return AppUpdate(version: tag.replaceFirst('v', ''), url: url);
    }
  }
  return null;
}

/// Looks for a newer release on GitHub. Null when up to date or offline.
Future<AppUpdate?> checkForUpdate(String current) async {
  try {
    final res = await http
        .get(
          Uri.https('api.github.com', '/repos/BANAANGA/sonso/releases/latest'),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    return updateFromRelease(
      jsonDecode(res.body) as Map<String, dynamic>,
      current,
    );
  } catch (_) {
    return null;
  }
}

/// The running app's bundle ("/Applications/Sonso.app"), or null when not
/// run from one (e.g. `flutter run`).
String? runningBundle() {
  final exe = Platform.resolvedExecutable; // …/Sonso.app/Contents/MacOS/sonso
  final i = exe.indexOf('.app/Contents/MacOS/');
  return i < 0 ? null : exe.substring(0, i + 4);
}

Future<void> _download(
  String url,
  File to,
  void Function(double?)? onProgress,
) async {
  final client = http.Client();
  try {
    final res = await client.send(http.Request('GET', Uri.parse(url)));
    if (res.statusCode != 200) throw 'Download failed (${res.statusCode}).';
    final sink = to.openWrite();
    var got = 0;
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      final total = res.contentLength;
      onProgress?.call(total == null || total == 0 ? null : got / total);
    }
    await sink.close();
  } finally {
    client.close();
  }
}

/// Downloads [update], installs it over the running app and starts the new
/// one. Does not return on success. Throws with a readable message.
///
/// The app downloads the file itself, so the system puts no "downloaded from
/// the internet" mark on it and no unidentified-developer warning appears.
Future<void> installUpdate(
  AppUpdate update, {
  void Function(double?)? onProgress,
}) async {
  final dir = await Directory.systemTemp.createTemp('sonso-update');
  if (Platform.isWindows) {
    final setup = File('${dir.path}\\Sonso-Setup.exe');
    await _download(update.url, setup, onProgress);
    // The installer closes Sonso, replaces it and starts the new version.
    await Process.start(setup.path, [
      '/SILENT',
      '/SUPPRESSMSGBOXES',
      '/CLOSEAPPLICATIONS',
      '/NORESTART',
    ], mode: ProcessStartMode.detached);
    exit(0);
  }

  if (Platform.isLinux) {
    final app = linuxInstallDir();
    if (app == null) throw 'This install is updated by your package manager.';
    final tar = File('${dir.path}/update.tar.gz');
    await _download(update.url, tar, onProgress);
    final out = Directory('${dir.path}/out')..createSync();
    final r = await Process.run('tar', ['-xzf', tar.path, '-C', out.path]);
    if (r.exitCode != 0 || !File('${out.path}/sonso').existsSync()) {
      throw 'Could not unpack the update.';
    }
    // Only the program files are replaced; settings live elsewhere in the
    // same folder and stay.
    await Process.start('/bin/sh', [
      '-c',
      'while kill -0 $pid 2>/dev/null; do sleep 0.2; done; '
          'rm -rf "\$1/lib" "\$1/data" "\$1/sonso" && cp -a "\$2/." "\$1/"; '
          'nohup "\$1/sonso" >/dev/null 2>&1 &',
      'sh',
      app,
      out.path,
    ], mode: ProcessStartMode.detached);
    exit(0);
  }

  final bundle = runningBundle();
  if (bundle == null) throw 'Sonso is not running from an app bundle.';
  if (FileSystemEntity.typeSync(bundle) != FileSystemEntityType.directory) {
    throw 'Could not find the installed app.';
  }
  final zip = File('${dir.path}/update.zip');
  await _download(update.url, zip, onProgress);
  final out = '${dir.path}/out';
  final unzip = await Process.run('/usr/bin/ditto', [
    '-x',
    '-k',
    zip.path,
    out,
  ]);
  if (unzip.exitCode != 0) throw 'Could not unpack the update.';
  final app = Directory(out)
      .listSync()
      .whereType<Directory>()
      .where((d) => d.path.endsWith('.app'))
      .firstOrNull;
  if (app == null) throw 'The update has no app inside.';

  // Wait for this process to quit, swap the bundles, start the new one.
  await Process.start('/bin/sh', [
    '-c',
    'while kill -0 $pid 2>/dev/null; do sleep 0.2; done; '
        'rm -rf "\$1" && mv "\$2" "\$1" && xattr -cr "\$1"; open "\$1"',
    'sh',
    bundle,
    app.path,
  ], mode: ProcessStartMode.detached);
  exit(0);
}
