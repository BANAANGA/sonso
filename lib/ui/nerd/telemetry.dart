import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../sonos/diagnostics.dart';
import '../../sonos/models.dart';
import '../../sonos/sonos_controller.dart';
import '../../sonos/speaker_info.dart';

/// What is known about the network of one room (its coordinator).
class RoomReading {
  /// The last half minute or so of readings. Speakers fetch music in bursts,
  /// so only an average over a while says something about the bitrate.
  final samples = <LinkSample>[];
  LinkSample? get last => samples.lastOrNull;
  LinkRate? rate;
  ZpInfo? zp;
  SpeakerInfo? info;
  int? latencyMs;

  /// Download speed between two readings, newest last.
  final rxHistory = <double>[];

  /// Upload speed between two readings, newest last.
  final txHistory = <double>[];

  /// Response times, newest last.
  final latencyHistory = <int>[];
}

/// Reads, every [pollEvery], how the speakers' network is doing, plus the
/// internet connection and Spotify. The Nerd themes show it.
class Telemetry extends ChangeNotifier {
  Telemetry({
    required this.controller,
    this.probe = const NetworkProbe(),
    this.pollEvery = const Duration(seconds: 3),
    this.withSound = false,
  });
  final SonosController controller;
  final NetworkProbe probe;
  final Duration pollEvery;

  /// Also keep the rooms' bass, treble and loudness up to date.
  final bool withSound;

  final readings = <String, RoomReading>{};
  final netHistory = <int>[];
  bool netUp = true;
  final spotifyHistory = <int>[];
  bool spotifyUp = true;
  SpotifyStatus? spotifyStatus;

  Timer? _timer;
  bool _polling = false;
  bool _disposed = false;
  int _tick = 0;

  static const _keep = 24;

  RoomReading? of(SonosGroup g) => readings[g.coordinatorUuid];

  void start() {
    poll();
    _timer = Timer.periodic(pollEvery, (_) => poll());
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    if (_polling || _disposed) return;
    _polling = true;
    try {
      final c = controller;
      final groups = List<SonosGroup>.of(c.groups);
      await Future.wait([
        for (final g in groups) _readGroup(g),
        // The internet is checked less often than the speakers.
        if (_tick % 3 == 0) _readInternet(),
        if (_tick % 3 == 0) _readSpotifyLatency(),
        // The status page changes slowly: about once a minute.
        if (_tick % 20 == 0) _readSpotifyStatus(),
        if (withSound && _tick % 20 == 0)
          c.loadEq([for (final g in groups) g.coordinator]),
      ]);
      _tick++;
      if (!_disposed) notifyListeners();
    } finally {
      _polling = false;
    }
  }

  static void _push<T>(List<T> list, T value) {
    list.add(value);
    if (list.length > _keep) list.removeAt(0);
  }

  Future<void> _readGroup(SonosGroup g) async {
    final c = controller;
    final ip = g.coordinator.ip;
    final r = readings.putIfAbsent(g.coordinatorUuid, RoomReading.new);
    final sample = await probe.sample(ip);
    r.zp ??= await probe.info(ip);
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
      r.info = await probe.speakerInfo(dev);
    }
    if (sample == null) {
      r.latencyMs = null;
      return;
    }
    final prev = r.last;
    r.samples.add(sample);
    if (r.samples.length > 11) r.samples.removeAt(0);
    r.latencyMs = sample.latencyMs;
    _push(r.latencyHistory, sample.latencyMs);
    if (prev != null) {
      r.rate = linkRate(r.samples.first, sample);
      final step = linkRate(prev, sample);
      _push(r.rxHistory, step?.rxKbps ?? 0);
      _push(r.txHistory, step?.txKbps ?? 0);
    }
  }

  Future<void> _readSpotifyLatency() async {
    final ms = await probe.spotifyLatencyMs();
    spotifyUp = ms != null;
    if (ms != null) _push(spotifyHistory, ms);
  }

  Future<void> _readSpotifyStatus() async {
    // Keep the last answer when the page can't be reached.
    spotifyStatus = await probe.spotifyStatus() ?? spotifyStatus;
  }

  Future<void> _readInternet() async {
    final ms = await probe.internetLatencyMs();
    netUp = ms != null;
    if (ms != null) _push(netHistory, ms);
  }
}

/// "320 kbit/s" or "1.4 Mbit/s".
String formatKbps(double? v) {
  if (v == null) return '--';
  return v >= 1000
      ? '${(v / 1000).toStringAsFixed(1)} Mbit/s'
      : '${v.round()} kbit/s';
}
