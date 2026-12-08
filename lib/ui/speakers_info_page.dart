import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../sonos/sonos_controller.dart';
import '../sonos/speaker_info.dart';
import 'app_version.dart';

/// Network and hardware details for every Sonos device, hidden ones included.
class SpeakersInfoPage extends StatefulWidget {
  const SpeakersInfoPage({super.key, required this.controller, this.loadInfos});
  final SonosController controller;

  /// Replaces reading the real speakers (tests and demo screenshots).
  final Future<List<SpeakerInfo>> Function()? loadInfos;

  @override
  State<SpeakersInfoPage> createState() => _SpeakersInfoPageState();
}

class _SpeakersInfoPageState extends State<SpeakersInfoPage> {
  List<SpeakerInfo> _infos = [];
  bool _loading = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final infos =
        await widget.loadInfos?.call() ??
        await Future.wait(widget.controller.devices.map(fetchSpeakerInfo));
    if (!mounted) return;
    setState(() {
      _infos = infos;
      _loading = false;
    });
  }

  /// Names a peer MAC from the radio table, e.g. "Living Room (Sub)".
  String _peerName(String mac) {
    for (final i in _infos) {
      final own = i.mac ?? macFromUuid(i.device.uuid);
      if (own != null && sameDeviceMac(own, mac)) return _deviceTitle(i);
    }
    return mac;
  }

  String _deviceTitle(SpeakerInfo i) => i.device.role == 'Room'
      ? i.device.room
      : '${i.device.room} (${i.displayName ?? i.model ?? i.device.role})';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Speaker info'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: LayoutBuilder(
                builder: (context, box) {
                  // 8px margin plus room for system bars and camera cutouts: Android 15+
                  // draws apps edge to edge, behind the navigation bar.
                  final pad =
                      const EdgeInsets.all(8) + MediaQuery.paddingOf(context);
                  final columns = (box.maxWidth / 440).floor().clamp(1, 4);
                  final width =
                      (box.maxWidth - pad.horizontal - (columns - 1) * 12) /
                      columns;
                  return SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: pad,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                          child: Text(
                            'Sonos does not report signal strength to your router. '
                            'The signal values below are between your Sonos '
                            'devices (as in the Sonos network matrix): higher is better.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        Wrap(
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            for (final i in _infos)
                              SizedBox(
                                width: width,
                                child: _InfoCard(
                                  info: i,
                                  title: _deviceTitle(i),
                                  peerName: _peerName,
                                ),
                              ),
                          ],
                        ),
                        const Padding(
                          padding: EdgeInsets.fromLTRB(8, 20, 8, 8),
                          child: Center(child: AppVersionText()),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.info,
    required this.title,
    required this.peerName,
  });
  final SpeakerInfo info;
  final String title;
  final String Function(String mac) peerName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final i = info;
    final best = i.bestPeerSignal;
    final band = i.frequencyMhz == null
        ? ''
        : i.frequencyMhz! < 3000
        ? ' (2.4 GHz)'
        : ' (5 GHz)';
    final peers = i.peers.where((p) => p.best > 0).toList()
      ..sort((a, b) => b.best.compareTo(a.best));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  i.error != null ? Icons.speaker_outlined : Icons.speaker,
                  color: i.error != null ? theme.colorScheme.error : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        [
                          i.model ?? 'Unknown model',
                          if (i.modelNumber != null) i.modelNumber!,
                          if (i.device.role != 'Room') i.device.role,
                        ].join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (best != null) _SignalChip(value: best),
              ],
            ),
            if (i.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  i.error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            _Row('IP address', i.device.ip, copy: true),
            _Row('MAC address', i.mac, copy: true),
            _Row(
              'Connection',
              [i.connection, i.wifiMode].whereType<String>().join(' · '),
            ),
            if (i.radioStatsUnavailable)
              _Row(
                'Wi-Fi radio',
                'Second Wi-Fi chip (${i.activeInterface}). Sonos does not report '
                    'its channel, band or signal.',
              ),
            _Row(
              'Wi-Fi channel',
              i.wifiChannel == null ? null : '${i.wifiChannel}$band',
            ),
            _Row(
              'Noise floor',
              i.noiseFloorDbm == null ? null : '${i.noiseFloorDbm} dBm',
            ),
            _Row('Serial', i.serial, copy: true),
            _Row('Firmware', i.softwareVersion),
            _Row('Hardware', i.hardwareVersion),
            if (peers.isEmpty && i.error == null && !i.radioStatsUnavailable)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'No signal to other Sonos devices reported.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            if (peers.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Signal to other Sonos devices',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              for (final p in peers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      _SignalIcon(value: p.best),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          peerName(p.mac),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${p.from} / ${p.to}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 48,
                        child: Text(
                          signalLabel(p.best),
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.copy = false});
  final String label;
  final String? value;
  final bool copy;

  @override
  Widget build(BuildContext context) {
    if (value == null || value!.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value!,
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (copy) const Icon(Icons.copy, size: 14),
        ],
      ),
    );
    if (!copy) return row;
    return InkWell(
      onTap: () {
        Clipboard.setData(ClipboardData(text: value!));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Copied $label'),
            duration: const Duration(seconds: 1),
          ),
        );
      },
      child: row,
    );
  }
}

class _SignalIcon extends StatelessWidget {
  const _SignalIcon({required this.value});
  final int value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (icon, color) = value >= 40
        ? (Icons.signal_wifi_4_bar, Colors.green)
        : value >= 25
        ? (Icons.network_wifi_3_bar, Colors.lightGreen)
        : value >= 10
        ? (Icons.network_wifi_2_bar, Colors.orange)
        : (Icons.network_wifi_1_bar, scheme.error);
    return Icon(icon, size: 18, color: color);
  }
}

class _SignalChip extends StatelessWidget {
  const _SignalChip({required this.value});
  final int value;

  @override
  Widget build(BuildContext context) => Chip(
    avatar: _SignalIcon(value: value),
    label: Text(signalLabel(value)),
    visualDensity: VisualDensity.compact,
  );
}
