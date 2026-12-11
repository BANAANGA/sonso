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

  test('uses the bridge when the real interfaces count nothing', () {
    final t = DateTime(2026);
    LinkSample at(int s, int rx, {int wifi = 0}) => LinkSample(
      at: t.add(Duration(seconds: s)),
      latencyMs: 3,
      ifaces: [
        IfaceStat('ath0', wifi, 0),
        IfaceStat('br0', rx, 500),
        const IfaceStat('eth0', 0, 0),
      ],
    );
    final r = linkRate(at(0, 1000), at(2, 41000))!;
    expect(r.rxKbps, closeTo(160, 0.1));
    expect(r.medium, 'lan');
    expect(linkRate(at(0, 1000), at(2, 1000))!.medium, 'idle');
    // Never counted twice when both do count.
    final both = linkRate(at(0, 0), at(2, 40000, wifi: 40000))!;
    expect(both.rxKbps, closeTo(160, 0.1));
    expect(both.medium, 'wifi');
    // The counter wraps at 32 bits, and starts over after a restart.
    expect(
      linkRate(at(0, (1 << 32) - 10000), at(2, 30000))!.rxKbps,
      closeTo(160, 0.1),
    );
    expect(linkRate(at(0, 900000), at(2, 10))!.rxKbps, 0);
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
