import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'app_updater.dart';

/// Looks for a newer release and offers to install it. With [manual] it also
/// says so when Sonso is already up to date or the check failed.
Future<void> runUpdateCheck(
  BuildContext Function() context,
  ScaffoldMessengerState? messenger, {
  bool manual = false,
}) async {
  final current = (await PackageInfo.fromPlatform()).version;
  if (manual) {
    messenger?.showSnackBar(const SnackBar(content: Text('Checking…')));
  }
  final update = await checkForUpdate(current);
  messenger?.hideCurrentSnackBar();
  if (update == null) {
    if (manual) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('Sonso is up to date.')),
      );
    }
    return;
  }
  final ctx = context();
  if (!ctx.mounted) return;
  final yes = await showDialog<bool>(
    context: ctx,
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
  if (yes != true) return;
  messenger?.showSnackBar(
    const SnackBar(
      content: Text('Downloading the update…'),
      duration: Duration(minutes: 2),
    ),
  );
  try {
    await installUpdate(update);
  } catch (e) {
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Update failed: $e')));
  }
}
