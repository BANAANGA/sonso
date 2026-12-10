import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../sonos/compat_report.dart';
import '../sonos/sonos_controller.dart';

/// Asks every speaker a set of read-only questions and shows the answers as
/// a report that can be copied and shared (no addresses or names in it).
class CompatReportPage extends StatefulWidget {
  const CompatReportPage({super.key, required this.controller});
  final SonosController controller;

  @override
  State<CompatReportPage> createState() => _CompatReportPageState();
}

class _CompatReportPageState extends State<CompatReportPage> {
  String? _report;

  @override
  void initState() {
    super.initState();
    buildCompatReport(widget.controller.devices).then((r) {
      if (mounted) setState(() => _report = r);
    });
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Compatibility report'),
        actions: [
          if (report != null)
            IconButton(
              tooltip: 'Copy',
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: report));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Copied')));
              },
            ),
        ],
      ),
      body: report == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Read-only checks of every speaker. Nothing is changed, '
                  'and the report has no IP or MAC addresses, serial numbers '
                  'or room names, so it is safe to share.',
                ),
                const SizedBox(height: 12),
                SelectableText(
                  report,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontFamilyFallback: [
                      'Menlo',
                      'Consolas',
                      'DejaVu Sans Mono',
                    ],
                    fontSize: 12,
                  ),
                ),
              ],
            ),
    );
  }
}
