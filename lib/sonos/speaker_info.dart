import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'models.dart';

/// Signal between this device and another Sonos device, as reported by the
/// speaker's radio (the numbers behind the Sonos app's network matrix).
/// Higher is better; 0 means the devices don't hear each other directly.
class PeerSignal {
  const PeerSignal({required this.mac, required this.from, required this.to});
  final String mac;
  final int from; // how well this device hears the peer
  final int to; // how well the peer hears this device

  int get best => from > to ? from : to;
}

/// Hardware and network details for one device.
class SpeakerInfo {
  SpeakerInfo({required this.device});

  final SonosDevice device;
  String? model;
  String? modelNumber;
  String? displayName;
  String? mac;
  String? serial;
  String? softwareVersion;
  String? hardwareVersion;

  /// 'WiFi', 'Ethernet', 'Home Theater', ... as Sonos reports it.
  String? connection;
  String? wifiMode;
  int? wifiChannel;
  int? frequencyMhz;
  int? noiseFloorDbm;
  List<PeerSignal> peers = [];
  String? error;

  /// Network interface that carries the speaker's traffic (e.g. ath0, apcli0).
  String? activeInterface;

  /// True when the speaker talks to the network through a radio that Sonos's
  /// status page does not describe (e.g. the Beam's second Wi-Fi chip). Then
  /// channel, noise floor and peer signals are not available.
  bool radioStatsUnavailable = false;

  /// Strongest signal to another Sonos device, if any.
  int? get bestPeerSignal {
    final values = peers.map((p) => p.best).where((v) => v > 0);
    return values.isEmpty ? null : values.reduce((a, b) => a > b ? a : b);
  }
}

/// Rough quality label for a Sonos peer signal value.
String signalLabel(int v) => v >= 40
    ? 'Strong'
    : v >= 25
        ? 'Good'
        : v >= 10
            ? 'Weak'
            : 'Poor';

/// True when two MAC addresses belong to the same device. Sonos radios report
/// variants of the device MAC (first byte or last byte changed), so only the
/// middle four bytes are compared.
bool sameDeviceMac(String a, String b) {
  List<String> parts(String m) => m.toUpperCase().split(RegExp('[:-]'));
  final pa = parts(a), pb = parts(b);
  if (pa.length < 6 || pb.length < 6) return false;
  for (var i = 1; i <= 4; i++) {
    if (pa[i] != pb[i]) return false;
  }
  return true;
}

/// The MAC address encoded in a Sonos UUID (RINCON_02AABB11223301400).
String? macFromUuid(String uuid) {
  final m = RegExp(r'RINCON_([0-9A-Fa-f]{12})').firstMatch(uuid);
  if (m == null) return null;
  final hex = m.group(1)!.toUpperCase();
  return [for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2)].join(':');
}

final http.Client _client = http.Client();

Future<String?> _get(String ip, String path) async {
  try {
    final res = await _client
        .get(Uri.parse('http://$ip:1400$path'))
        .timeout(const Duration(seconds: 4));
    return res.statusCode == 200 ? res.body : null;
  } catch (_) {
    return null;
  }
}

/// Reads model, MAC, firmware and radio details from a device's own pages.
/// Only reads; never changes anything on the speaker.
Future<SpeakerInfo> fetchSpeakerInfo(SonosDevice device) async {
  final info = SpeakerInfo(device: device);
  final pages = await Future.wait([
    _get(device.ip, '/xml/device_description.xml'),
    _get(device.ip, '/status/wireless'),
    _get(device.ip, '/status/proc/ath_rincon/status'),
    _get(device.ip, '/status/ifconfig'),
  ]);
  if (pages.every((p) => p == null)) {
    info.error = 'Not reachable';
    info.mac = macFromUuid(device.uuid);
    return info;
  }
  if (pages[0] != null) parseDeviceDescription(pages[0]!, info);
  if (pages[1] != null) parseWireless(pages[1]!, info);
  if (pages[2] != null) parseRadioStatus(pages[2]!, info);
  if (pages[3] != null) parseInterfaces(pages[3]!, info);
  info.mac ??= macFromUuid(device.uuid);
  return info;
}

String? _first(XmlDocument doc, String local) => doc.descendants
    .whereType<XmlElement>()
    .where((e) => e.localName == local)
    .map((e) => e.innerText.trim())
    .where((t) => t.isNotEmpty)
    .firstOrNull;

void parseDeviceDescription(String xml, SpeakerInfo info) {
  try {
    final doc = XmlDocument.parse(xml);
    info.model = _first(doc, 'modelName')?.replaceFirst('Sonos ', '');
    info.modelNumber = _first(doc, 'modelNumber');
    info.displayName = _first(doc, 'displayName');
    info.mac = _first(doc, 'MACAddress');
    info.serial = _first(doc, 'serialNum');
    info.softwareVersion = _first(doc, 'softwareVersion');
    info.hardwareVersion = _first(doc, 'hardwareVersion');
  } catch (_) {}
}

void parseWireless(String xml, SpeakerInfo info) {
  try {
    final doc = XmlDocument.parse(xml);
    info.connection = _first(doc, 'ConnectionTypeString');
    final mode = _first(doc, 'WifiModeString');
    info.wifiMode = switch (mode) {
      null => null,
      'STATION_MODE' => 'Connected to your router',
      _ when mode.contains('SATELLITE') => 'Linked to home theater',
      _ when mode.contains('SONOSNET') => 'SonosNet',
      _ => mode,
    };
  } catch (_) {}
}

void parseRadioStatus(String text, SpeakerInfo info) {
  final home = RegExp(r'Home channel is (\d+)\s+IEEE channel: (\d+)')
      .firstMatch(text);
  if (home != null) {
    info.frequencyMhz = int.parse(home.group(1)!);
    info.wifiChannel = int.parse(home.group(2)!);
  }
  final floors = RegExp(r'Noise Floor:\s*(-?\d+) dBm')
      .allMatches(text)
      .map((m) => int.parse(m.group(1)!))
      .where((v) => v < 0)
      .toList();
  if (floors.isNotEmpty) {
    info.noiseFloorDbm = floors.reduce((a, b) => a > b ? a : b);
  }
  info.peers = [
    for (final m in RegExp(
            r'Node ([0-9A-Fa-f:]{17}) - FROM (\d+)(?:\s+\d+)* : TO (\d+)')
        .allMatches(text))
      PeerSignal(
        mac: m.group(1)!,
        from: int.parse(m.group(2)!),
        to: int.parse(m.group(3)!),
      ),
  ];
}

/// Finds which interface carries traffic. Sonos speakers bridge several
/// interfaces into br0; the busiest non-bridge one is the real link.
void parseInterfaces(String text, SpeakerInfo info) {
  final plain = text.replaceAll(RegExp(r'<[^>]*>'), ' ');
  final blocks = RegExp(r'^\s*(\w+)\s+Link encap[\s\S]*?(?=^\s*\w+\s+Link encap|\Z)',
          multiLine: true)
      .allMatches(plain);
  String? busiest;
  var most = 0;
  for (final b in blocks) {
    final name = b.group(1)!;
    if (name == 'br0' || name == 'lo') continue;
    final rx = int.tryParse(
            RegExp(r'RX bytes:(\d+)').firstMatch(b.group(0)!)?.group(1) ?? '') ??
        0;
    if (rx > most) {
      most = rx;
      busiest = name;
    }
  }
  info.activeInterface = busiest;
  // ath* is the radio described by /status/proc/ath_rincon/status; eth* is
  // a cable. Anything else (apcli*, ra*, wlan*) is a radio we can't read.
  if (busiest != null &&
      !busiest.startsWith('ath') &&
      !busiest.startsWith('eth')) {
    info.radioStatsUnavailable = true;
    info.wifiChannel = null;
    info.frequencyMhz = null;
    info.noiseFloorDbm = null;
    info.peers = [];
  }
  if (busiest != null && busiest.startsWith('eth')) {
    info.connection = 'Ethernet (cable)';
  }
}
