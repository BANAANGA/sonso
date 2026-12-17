import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../settings/app_settings.dart';
import '../../sonos/diagnostics.dart';
import '../../sonos/models.dart';
import '../../sonos/speaker_info.dart';
import '../../sonos/sonos_controller.dart';
import '../../spotify/spotify_api.dart';
import '../../spotify/spotify_auth.dart';
import '../home_page.dart';
import '../music_sources.dart';
import '../player_common.dart';
import '../settings_page.dart';

const _mono = TextStyle(
  fontFamily: 'monospace',
  fontFamilyFallback: ['Menlo', 'Consolas', 'DejaVu Sans Mono', 'Courier New'],
  height: 1.35,
);

/// The Nerd interface: a terminal-style dashboard. Next to what is playing it
/// shows what the speakers' network is doing: link type, latency, live
/// throughput (about the stream's bitrate while music plays), firmware, and
/// the internet connection.
class NerdHome extends StatefulWidget {
  const NerdHome({
    super.key,
    required this.controller,
    this.spotify,
    this.settings,
    this.spotifyApi,
    this.probe = const NetworkProbe(),
    this.pollEvery = const Duration(seconds: 3),
  });
  final SonosController controller;
  final SpotifyAuth? spotify;
  final AppSettings? settings;
  final SpotifyApi? spotifyApi;

  /// Where the network readings come from (replaceable for tests).
  final NetworkProbe probe;
  final Duration pollEvery;

  @override
  State<NerdHome> createState() => _NerdHomeState();
}

class _Reading {
  /// The last half minute or so of readings. Speakers fetch music in bursts,
  /// so only an average over a while says something about the bitrate.
  final samples = <LinkSample>[];
  LinkSample? get last => samples.lastOrNull;
  LinkRate? rate;
  ZpInfo? zp;
  SpeakerInfo? info;
  int? latencyMs;
  final rxHistory = <double>[];
}

class _NerdHomeState extends State<NerdHome> {
  final _active = ActiveRoom();
  final _readings = <String, _Reading>{};
  final _netHistory = <int>[];
  bool _netUp = true;
  final _spotifyHistory = <int>[];
  bool _spotifyUp = true;
  SpotifyStatus? _spotifyStatus;
  Timer? _timer;
  SpotifySession? _session;
  bool _polling = false;

  SonosController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    final auth = widget.spotify;
    if (auth != null) {
      _session = SpotifySession(auth, api: widget.spotifyApi);
    }
    c.loadFavorites();
    _poll();
    _timer = Timer.periodic(widget.pollEvery, (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _session?.dispose();
    _active.dispose();
    super.dispose();
  }

  int _tick = 0;

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final groups = List<SonosGroup>.of(c.groups);
      await Future.wait([
        for (final g in groups) _readGroup(g),
        // The internet is checked less often than the speakers.
        if (_tick % 3 == 0) _readInternet(),
        if (_tick % 3 == 0) _readSpotifyLatency(),
        // The status page changes slowly: about once a minute.
        if (_tick % 20 == 0) _readSpotifyStatus(),
      ]);
      _tick++;
      if (mounted) setState(() {});
    } finally {
      _polling = false;
    }
  }

  Future<void> _readGroup(SonosGroup g) async {
    final ip = g.coordinator.ip;
    final r = _readings.putIfAbsent(g.coordinatorUuid, _Reading.new);
    final sample = await widget.probe.sample(ip);
    r.zp ??= await widget.probe.info(ip);
    // Signal and channel change slowly: refresh them every few polls.
    if (r.info == null || _tick % 10 == 0) {
      final dev =
          c.devices.where((d) => d.ip == ip).firstOrNull ??
          SonosDevice(
            uuid: g.coordinatorUuid,
            room: g.coordinator.name,
            ip: ip,
            role: 'Room',
          );
      r.info = await widget.probe.speakerInfo(dev);
    }
    if (sample == null) {
      r.latencyMs = null;
      return;
    }
    final prev = r.last;
    r.samples.add(sample);
    if (r.samples.length > 11) r.samples.removeAt(0);
    r.latencyMs = sample.latencyMs;
    if (prev != null) {
      r.rate = linkRate(r.samples.first, sample);
      r.rxHistory.add(linkRate(prev, sample)?.rxKbps ?? 0);
      if (r.rxHistory.length > 24) r.rxHistory.removeAt(0);
    }
  }

  Future<void> _readSpotifyLatency() async {
    final ms = await widget.probe.spotifyLatencyMs();
    _spotifyUp = ms != null;
    if (ms != null) {
      _spotifyHistory.add(ms);
      if (_spotifyHistory.length > 24) _spotifyHistory.removeAt(0);
    }
  }

  Future<void> _readSpotifyStatus() async {
    // Keep the last answer when the page can't be reached.
    _spotifyStatus = await widget.probe.spotifyStatus() ?? _spotifyStatus;
  }

  Future<void> _readInternet() async {
    final ms = await widget.probe.internetLatencyMs();
    _netUp = ms != null;
    if (ms != null) {
      _netHistory.add(ms);
      if (_netHistory.length > 24) _netHistory.removeAt(0);
    }
  }

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => SettingsPage(
        settings: widget.settings!,
        spotify: widget.spotify,
        controller: widget.controller,
      ),
    ),
  );

  void _music() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.85,
      child: MusicSources(
        controller: c,
        group: () => _active.resolve(c)!,
        session: _session,
        header: r'$ play --room selected',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([c, _active]),
      builder: (context, _) {
        final active = _active.resolve(c);
        return Scaffold(
          body: SafeArea(
            child: DefaultTextStyle.merge(
              style: _mono.copyWith(color: theme.colorScheme.primary),
              child: Column(
                children: [
                  _Header(
                    controller: c,
                    netUp: _netUp,
                    netHistory: _netHistory,
                    spotifyUp: _spotifyUp,
                    spotifyHistory: _spotifyHistory,
                    spotifyStatus: _spotifyStatus,
                    onMusic: c.groups.isEmpty ? null : _music,
                    onSettings: widget.settings == null ? null : _openSettings,
                  ),
                  Expanded(
                    child: c.groups.isEmpty
                        ? NoSpeakersView(controller: c)
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                            children: [
                              for (final g in c.groups)
                                _Panel(
                                  controller: c,
                                  group: g,
                                  reading: _readings[g.coordinatorUuid],
                                  selected:
                                      g.coordinatorUuid ==
                                      active?.coordinatorUuid,
                                  onSelect: () =>
                                      _active.value = g.coordinatorUuid,
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

const _blocks = '▁▂▃▄▅▆▇█';

/// A tiny bar graph of [values], scaled to the biggest one.
String spark(List<num> values, {num? max}) {
  if (values.isEmpty) return '';
  final list = [for (final v in values) v.toDouble()];
  final top = (max ?? list.fold<double>(0, (a, b) => a > b ? a : b)).toDouble();
  return [
    for (final v in list)
      _blocks[top <= 0
          ? 0
          : ((v / top) * (_blocks.length - 1)).round().clamp(
              0,
              _blocks.length - 1,
            )],
  ].join();
}

String _kbps(double? v) {
  if (v == null) return '--';
  return v >= 1000
      ? '${(v / 1000).toStringAsFixed(1)} Mbit/s'
      : '${v.round()} kbit/s';
}

class _Header extends StatelessWidget {
  const _Header({
    required this.controller,
    required this.netUp,
    required this.netHistory,
    required this.spotifyUp,
    required this.spotifyHistory,
    required this.spotifyStatus,
    this.onMusic,
    this.onSettings,
  });
  final SonosController controller;
  final bool netUp;
  final List<int> netHistory;
  final bool spotifyUp;
  final List<int> spotifyHistory;
  final SpotifyStatus? spotifyStatus;
  final VoidCallback? onMusic;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final last = netHistory.isEmpty ? null : netHistory.last;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  r'sonso@lan:~$ status',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Text(
                  netUp
                      ? 'inet  1.1.1.1:443  ${last ?? '--'} ms  '
                            '${spark(netHistory, max: 200)}'
                      : 'inet  OFFLINE',
                  style: TextStyle(
                    color: netUp ? muted : theme.colorScheme.error,
                    fontSize: 12,
                  ),
                ),
                Text(
                  spotifyUp
                      ? 'spotify api  ${spotifyHistory.isEmpty ? '--' : spotifyHistory.last} ms  '
                            '${spark(spotifyHistory, max: 400)}'
                      : 'spotify api  UNREACHABLE',
                  style: TextStyle(
                    color: spotifyUp ? muted : theme.colorScheme.error,
                    fontSize: 12,
                  ),
                ),
                if (spotifyStatus != null)
                  Text(
                    'spotify status  ${spotifyStatus!.ok ? 'OK' : spotifyStatus!.indicator.toUpperCase()}'
                    '  ${spotifyStatus!.description}'
                    '${spotifyStatus!.incidents.isEmpty ? '' : '\n  ! ${spotifyStatus!.incidents.join('\n  ! ')}'}',
                    style: TextStyle(
                      color: spotifyStatus!.ok
                          ? muted
                          : theme.colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          if (controller.canGroupAll)
            TextButton(
              onPressed: controller.busy ? null : controller.toggleGroupAll,
              child: Text(
                controller.allGrouped ? '[ ungroup ]' : '[ group all ]',
              ),
            ),
          TextButton(onPressed: onMusic, child: const Text('[ music ]')),
          if (onSettings != null)
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: onSettings,
            ),
        ],
      ),
    );
  }
}

/// One room as a bordered terminal box.
class _Panel extends StatelessWidget {
  const _Panel({
    required this.controller,
    required this.group,
    required this.reading,
    required this.selected,
    required this.onSelect,
  });
  final SonosController controller;
  final SonosGroup group;
  final _Reading? reading;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final state = controller.stateOf(group);
    final playing = isPlaying(state);
    final t = state.track;
    final r = reading;
    final single = group.members.length == 1;
    final vol = single
        ? (state.volumes[group.coordinator.uuid] ?? state.groupVolume)
        : state.groupVolume;
    final filled = (vol.clamp(0, 100) / 5).round();
    final src = switch (t?.kind) {
      TrackKind.tv => 'tv (HDMI/optical)',
      TrackKind.lineIn => 'line-in',
      _ =>
        t == null
            ? '--'
            : t.queueNumber != null
            ? 'queue #${t.queueNumber}'
            : 'stream',
    };

    Widget row(String key, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(key, style: TextStyle(color: muted, fontSize: 13)),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(fontSize: 13, color: color),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    final medium = r?.rate?.medium;
    final link = r?.last == null
        ? 'no answer'
        : '${medium == 'lan' ? r!.info?.connection ?? 'active' : medium ?? 'idle'}'
              '  lan ${r!.latencyMs ?? '--'} ms';
    return GestureDetector(
      onTap: onSelect,
      child: Container(
        margin: const EdgeInsets.only(top: 12),
        decoration: BoxDecoration(
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: selected ? scheme.primary : scheme.surfaceContainerHighest,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      group.label,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: selected ? scheme.onPrimary : scheme.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    playing
                        ? '[PLAYING]'
                        : state.playState == PlayState.paused
                        ? '[PAUSED]'
                        : '[IDLE]',
                    style: TextStyle(
                      fontSize: 12,
                      color: selected ? scheme.onPrimary : muted,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  row(
                    'track',
                    t?.title.isNotEmpty == true ? t!.title : '--',
                    color: scheme.onSurface,
                  ),
                  row(
                    'artist',
                    [
                      if (t?.artist.isNotEmpty == true) t!.artist,
                      if (t?.album.isNotEmpty == true) t!.album,
                    ].join(' · '),
                  ),
                  row('source', src),
                  row('volume', '${'█' * filled}${'░' * (20 - filled)} $vol'),
                  const Divider(height: 14),
                  row('link', link),
                  row('signal', _signal(r?.info)),
                  row(
                    'rx',
                    '${_kbps(r?.rate?.rxKbps)}'
                        '${playing && t?.kind == TrackKind.music ? '  (≈ stream bitrate)' : ''}'
                        '  ${spark(r?.rxHistory ?? const [])}',
                  ),
                  row('tx', _kbps(r?.rate?.txKbps)),
                  row(
                    'device',
                    r?.zp == null
                        ? '--'
                        : 'fw ${r!.zp!.software} · hw ${r.zp!.hardware}',
                  ),
                  row(
                    'nodes',
                    '${group.members.length} speaker'
                        '${single ? '' : 's'}'
                        '${single ? '' : ': ${group.members.map((m) => m.name).join(', ')}'}',
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: Wrap(
                children: [
                  _Cmd('<<', 'Previous', () => controller.previous(group)),
                  _Cmd(
                    playing ? 'pause' : 'play',
                    playing ? 'Pause' : 'Play',
                    () => controller.togglePlay(group),
                  ),
                  _Cmd('>>', 'Next', () => controller.next(group)),
                  _Cmd(
                    'shuffle:${state.shuffle ? 'on' : 'off'}',
                    'Shuffle',
                    canChangePlayMode(controller, group)
                        ? () => controller.setPlayMode(
                            group,
                            shuffle: !state.shuffle,
                          )
                        : null,
                  ),
                  _Cmd(
                    'repeat:${state.repeat ? 'on' : 'off'}',
                    'Repeat the queue',
                    canChangePlayMode(controller, group)
                        ? () => controller.setPlayMode(
                            group,
                            repeat: !state.repeat,
                          )
                        : null,
                  ),
                  _Cmd(
                    'queue',
                    'Queue',
                    () => showQueueSheet(context, controller, group),
                  ),
                  _Cmd(
                    controller.groupMuted(group) ? 'unmute' : 'mute',
                    'Mute',
                    () => controller.toggleMuteGroup(group),
                  ),
                  if (!single)
                    _Cmd(
                      'sync',
                      'Same volume for all speakers',
                      () => controller.syncVolumes(group),
                    ),
                  _Cmd('vol-', 'Volume down', () => _step(-5)),
                  _Cmd('vol+', 'Volume up', () => _step(5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// "Strong (47) · ch 11 · noise -101 dBm", or "wired".
  String _signal(SpeakerInfo? i) {
    if (i == null) return '--';
    final wired = i.connection?.toLowerCase().contains('ethernet') == true;
    final peer = i.bestPeerSignal;
    final parts = <String>[
      if (wired) 'wired (Ethernet)',
      if (!wired && peer != null) '${signalLabel(peer)} ($peer)',
      if (i.wifiChannel != null) 'ch ${i.wifiChannel}',
      if (i.noiseFloorDbm != null) 'noise ${i.noiseFloorDbm} dBm',
      if (i.connection != null && !wired) i.connection!,
    ];
    if (parts.isEmpty) {
      return i.radioStatsUnavailable ? 'not reported by this speaker' : '--';
    }
    return parts.join(' · ');
  }

  void _step(int by) {
    final s = controller.stateOf(group);
    final single = group.members.length == 1;
    final cur = single
        ? (s.volumes[group.coordinator.uuid] ?? s.groupVolume)
        : s.groupVolume;
    final next = (cur + by).clamp(0, 100);
    if (single) {
      controller.setSpeakerVolume(group, group.coordinator, next);
    } else {
      controller.beginGroupVolumeChange(group);
      controller.setGroupVolume(group, next);
    }
  }
}

class _Cmd extends StatelessWidget {
  const _Cmd(this.label, this.tooltip, this.onTap);
  final String label;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(36, 36),
        padding: const EdgeInsets.symmetric(horizontal: 5),
      ),
      child: Text('[$label]', style: _mono.copyWith(fontSize: 12)),
    ),
  );
}
