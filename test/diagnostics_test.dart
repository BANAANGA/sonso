import 'package:flutter_test/flutter_test.dart';
import 'package:sonso/sonos/compat_report.dart';
import 'package:sonso/sonos/diagnostics.dart';

const _page = """<ZPSupportInfo><Command cmdline='/sbin/ifconfig'>ath0      Link encap:Ethernet  HWaddr 00:00:00:00:00:00
          RX packets:5 errors:0
          RX bytes:1000 (1.0 KiB)  TX bytes:500 (500.0 B)

br0       Link encap:Ethernet  HWaddr 00:00:00:00:00:00
          inet addr:10.0.0.2
          RX bytes:9000 (8.7 KiB)  TX bytes:4000 (3.9 KiB)

eth0      Link encap:Ethernet  HWaddr 00:00:00:00:00:00
          RX bytes:8000 (7.8 KiB)  TX bytes:3500 (3.4 KiB)

lo        Link encap:Local Loopback
          RX bytes:1 (1.0 B)  TX bytes:1 (1.0 B)
</Command></ZPSupportInfo>""";

void main() {
  test('finds streaming service numbers in favorites', () {
    expect(
      serviceTypes(
        '<desc>SA_RINCON2311_X_#Svc2311-0-Token</desc> SA_RINCON3079_',
      ),
      {'2311', '3079'},
    );
    expect(serviceTypes('nothing here'), isEmpty);
  });

  test('reads interface counters, skipping loopback', () {
    final i = parseIfconfig(_page);
    expect(i.map((e) => e.name), ['ath0', 'br0', 'eth0']);
    expect(i.last.rxBytes, 8000);
    expect(i.first.isWifi, isTrue);
  });

  test('works out the rate and the medium from two samples', () {
    final t = DateTime(2026);
    final a = LinkSample(at: t, ifaces: parseIfconfig(_page), latencyMs: 3);
    final moved = _page.replaceFirst('RX bytes:8000', 'RX bytes:48000');
    final b = LinkSample(
      at: t.add(const Duration(seconds: 2)),
      ifaces: parseIfconfig(moved),
      latencyMs: 4,
    );
    final r = linkRate(a, b)!;
    expect(r.medium, 'wired');
    expect(r.rxKbps, closeTo(160, 0.1)); // 40000 bytes in 2 s
    expect(linkRate(a, a), isNull);
  });

  test('reads firmware and hardware', () {
    final z = parseZpInfo(
      '<ZPInfo><SoftwareVersion>86.12-83150</SoftwareVersion>'
      '<HardwareVersion>1.2.3-2.2</HardwareVersion></ZPInfo>',
    )!;
    expect(z.software, '86.12-83150');
    expect(z.hardware, '1.2.3-2.2');
  });

  test('reads the Spotify status page, keeping only open incidents', () {
    final s = parseSpotifyStatus({
      'status': {'indicator': 'major', 'description': 'Partial outage'},
      'incidents': [
        {'name': 'Search is slow', 'status': 'investigating'},
        {'name': 'Old problem', 'status': 'resolved'},
      ],
    })!;
    expect(s.ok, isFalse);
    expect(s.incidents, ['Search is slow']);
    expect(
      parseSpotifyStatus({
        'status': {
          'indicator': 'none',
          'description': 'All Systems Operational',
        },
      })!.ok,
      isTrue,
    );
    expect(parseSpotifyStatus({}), isNull);
  });
}
