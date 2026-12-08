import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Finds Sonos speakers on the local network with SSDP (UPnP discovery).
/// Returns the IP addresses of the speakers that answered.
Future<Set<String>> discoverSonos({
  Duration timeout = const Duration(seconds: 3),
}) async {
  final found = <String>{};
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.multicastHops = 4;

  const search =
      'M-SEARCH * HTTP/1.1\r\n'
      'HOST: 239.255.255.250:1900\r\n'
      'MAN: "ssdp:discover"\r\n'
      'MX: 1\r\n'
      'ST: urn:schemas-upnp-org:device:ZonePlayer:1\r\n'
      '\r\n';
  final data = utf8.encode(search);
  final target = InternetAddress('239.255.255.250');

  final sub = socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final dg = socket.receive();
    if (dg == null) return;
    final text = utf8.decode(dg.data, allowMalformed: true);
    if (text.contains('Sonos') || text.contains('ZonePlayer')) {
      found.add(dg.address.address);
    }
  });

  // UDP is lossy: send the search a few times.
  for (var i = 0; i < 3; i++) {
    socket.send(data, target, 1900);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  await Future<void>.delayed(timeout);
  await sub.cancel();
  socket.close();
  return found;
}
