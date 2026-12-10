import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'speaker_info.dart';

/// Interface counters from a speaker's /status/ifconfig page.
class IfaceStat {
  const IfaceStat(this.name, this.rxBytes, this.txBytes);
  final String name;
  final int rxBytes;
  final int txBytes;
  bool get isWifi => name.startsWith('ath') || name.startsWith('wlan');
  bool get isWired => name.startsWith('eth');
}

/// Reads the network interfaces out of the speaker's ifconfig output.
List<IfaceStat> parseIfconfig(String xml) {
  // The first interface sits right behind the <Command …> tag.
  final page = xml.replaceAll(RegExp(r'<Command[^>]*>'), '\n');
  final out = <IfaceStat>[];
  // Each interface block starts with "name   Link encap:…".
  final blocks = RegExp(
    r'^(\w+)\s+Link encap:(.*?)(?=^\w+\s+Link encap:|</Command>|\z)',
    multiLine: true,
    dotAll: true,
  );
  for (final m in blocks.allMatches(page)) {
    final name = m.group(1)!;
    if (name == 'lo') continue;
    final rx = RegExp(r'RX bytes:(\d+)').firstMatch(m.group(2)!);
    final tx = RegExp(r'TX bytes:(\d+)').firstMatch(m.group(2)!);
    if (rx == null || tx == null) continue;
    out.add(IfaceStat(name, int.parse(rx.group(1)!), int.parse(tx.group(1)!)));
  }
  return out;
}

/// One reading of a speaker's network counters.
class LinkSample {
  const LinkSample({
    required this.at,
    required this.ifaces,
    required this.latencyMs,
  });
  final DateTime at;
  final List<IfaceStat> ifaces;

  /// Time the speaker took to answer, in milliseconds.
  final int latencyMs;
}

/// What the speaker's two interfaces did between two samples.
class LinkRate {
  const LinkRate({
    required this.rxKbps,
    required this.txKbps,
    required this.medium,
  });
  final double rxKbps;
  final double txKbps;

  /// 'wired', 'wifi' or 'idle' (nothing moved to tell).
  final String medium;
}

LinkRate? linkRate(LinkSample a, LinkSample b) {
  final secs = b.at.difference(a.at).inMilliseconds / 1000;
  if (secs <= 0) return null;
  int sum(
    LinkSample s,
    bool Function(IfaceStat) f,
    int Function(IfaceStat) v,
  ) => s.ifaces.where(f).fold(0, (t, i) => t + v(i));
  int delta(bool Function(IfaceStat) f, int Function(IfaceStat) v) =>
      (sum(b, f, v) - sum(a, f, v)).clamp(0, 1 << 40);
  final wifi = delta((i) => i.isWifi, (i) => i.rxBytes + i.txBytes);
  final wired = delta((i) => i.isWired, (i) => i.rxBytes + i.txBytes);
  // The bridge (br0) repeats both, so count the real interfaces.
  final rx = delta((i) => i.isWifi || i.isWired, (i) => i.rxBytes);
  final tx = delta((i) => i.isWifi || i.isWired, (i) => i.txBytes);
  return LinkRate(
    rxKbps: rx * 8 / 1000 / secs,
    txKbps: tx * 8 / 1000 / secs,
    medium: wifi == 0 && wired == 0
        ? 'idle'
        : (wifi > wired ? 'wifi' : 'wired'),
  );
}

/// Firmware and hardware of a speaker, from /status/zp.
class ZpInfo {
  const ZpInfo({required this.software, required this.hardware});
  final String software;
  final String hardware;
}

ZpInfo? parseZpInfo(String page) {
  String? tag(String t) =>
      RegExp('<$t>([^<]*)</$t>').firstMatch(page)?.group(1);
  final sw = tag('SoftwareVersion');
  if (sw == null) return null;
  return ZpInfo(software: sw, hardware: tag('HardwareVersion') ?? '?');
}

/// What Spotify's status page says right now.
class SpotifyStatus {
  const SpotifyStatus({
    required this.indicator,
    required this.description,
    this.incidents = const [],
  });

  /// "none", "minor", "major" or "critical" (Statuspage's own words).
  final String indicator;
  final String description;

  /// Titles of incidents that are still open.
  final List<String> incidents;

  bool get ok => indicator == 'none';
}

/// Reads a Statuspage "summary.json" response.
SpotifyStatus? parseSpotifyStatus(Map<String, dynamic> json) {
  final status = json['status'];
  if (status is! Map) return null;
  final open = [
    for (final i in (json['incidents'] as List? ?? []).whereType<Map>())
      if (i['status'] != 'resolved' && i['status'] != 'completed')
        i['name'] as String? ?? 'Incident',
  ];
  return SpotifyStatus(
    indicator: status['indicator'] as String? ?? 'none',
    description: status['description'] as String? ?? '',
    incidents: open,
  );
}

/// Network readings for the Nerd interface. Replaceable in tests.
class NetworkProbe {
  const NetworkProbe();

  Future<LinkSample?> sample(String ip) async {
    final sw = Stopwatch()..start();
    try {
      final res = await http
          .get(Uri.http('$ip:1400', '/status/ifconfig'))
          .timeout(const Duration(seconds: 3));
      sw.stop();
      if (res.statusCode != 200) return null;
      return LinkSample(
        at: DateTime.now(),
        ifaces: parseIfconfig(res.body),
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (_) {
      return null;
    }
  }

  /// Model, firmware, connection type and Wi-Fi signal of a device.
  Future<SpeakerInfo> speakerInfo(SonosDevice d) => fetchSpeakerInfo(d);

  Future<ZpInfo?> info(String ip) async {
    try {
      final res = await http
          .get(Uri.http('$ip:1400', '/status/zp'))
          .timeout(const Duration(seconds: 3));
      return res.statusCode == 200 ? parseZpInfo(res.body) : null;
    } catch (_) {
      return null;
    }
  }

  /// Round trip to Spotify's API. The request is anonymous: Spotify answers
  /// with an error, which is fine, only the time matters. Null when unreachable.
  Future<int?> spotifyLatencyMs() async {
    final sw = Stopwatch()..start();
    try {
      await http
          .get(Uri.https('api.spotify.com', '/v1/'))
          .timeout(const Duration(seconds: 4));
      return sw.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }

  /// Spotify's own status page (spotify.statuspage.io).
  Future<SpotifyStatus?> spotifyStatus() async {
    try {
      final res = await http
          .get(Uri.https('spotify.statuspage.io', '/api/v2/summary.json'))
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      return parseSpotifyStatus(jsonDecode(res.body) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Time to open a connection to the internet (Cloudflare's DNS server, port
  /// 443). Nothing is sent. Null when offline.
  Future<int?> internetLatencyMs() async {
    final sw = Stopwatch()..start();
    try {
      final s = await Socket.connect(
        '1.1.1.1',
        443,
        timeout: const Duration(seconds: 3),
      );
      sw.stop();
      s.destroy();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }
}
