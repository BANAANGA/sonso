import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sonso/sonos/discovery.dart';

void main() {
  test('private addresses', () {
    expect(isPrivate('192.168.1.20'), isTrue);
    expect(isPrivate('10.0.0.5'), isTrue);
    expect(isPrivate('172.20.3.4'), isTrue);
    expect(isPrivate('172.32.3.4'), isFalse);
    expect(isPrivate('8.8.8.8'), isFalse);
    expect(isPrivate('169.254.1.1'), isFalse);
  });

  test('virtual adapters', () {
    for (final n in [
      'docker0',
      'br-bbb4dfb0cafe',
      'vEthernet (WSL (Hyper-V firewall))',
      'VirtualBox Host-Only Network',
      'VMware Network Adapter VMnet8',
      'tun0',
      'Tailscale',
    ]) {
      expect(isVirtualAdapter(n), isTrue, reason: n);
    }
    for (final n in ['wlan0', 'eth0', 'enp3s0', 'Wi-Fi', 'Ethernet', 'en0']) {
      expect(isVirtualAdapter(n), isFalse, reason: n);
    }
  });

  test('the scan finds a Sonos speaker and skips other web servers', () async {
    Future<HttpServer> serve(String body) async {
      final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      s.listen((r) {
        r.response.write(
          r.uri.path == '/xml/device_description.xml' ? body : '',
        );
        r.response.close();
      });
      return s;
    }

    final sonos = await serve(
      '<root><device><deviceType>urn:schemas-upnp-org:device:ZonePlayer:1'
      '</deviceType><manufacturer>Sonos, Inc.</manufacturer></device></root>',
    );
    final other = await serve('<html>router</html>');
    addTearDown(() async {
      await sonos.close(force: true);
      await other.close(force: true);
    });

    expect(await scanForSonos(['127.0.0.1', '127.0.0.2'], port: sonos.port), {
      '127.0.0.1',
    });
    expect(await scanForSonos(['127.0.0.1'], port: other.port), isEmpty);
  });
}
