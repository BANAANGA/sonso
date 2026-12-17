import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Finds Sonos speakers on the local network. Returns their IP addresses.
///
/// First with SSDP (UPnP discovery). The speakers' answers to that can be
/// blocked, for example by Windows Firewall when Sonso was never allowed, so
/// when nothing answers it checks the local network on port 1400 instead.
Future<Set<String>> discoverSonos({
  Duration timeout = const Duration(seconds: 3),
}) async {
  final found = await searchSonos(timeout: timeout);
  if (found.isNotEmpty) return found;
  // One network at a time: checking many addresses at once over Wi-Fi
  // loses answers.
  for (final hosts in await neighbours()) {
    found.addAll(await scanForSonos(hosts));
    if (found.isNotEmpty) break;
  }
  return found;
}

/// Adapters of virtual machines, containers and VPNs: no speakers there.
final _virtual = RegExp(
  r'docker|^br-|veth|virbr|vEthernet|WSL|Hyper-V|VirtualBox|VMware|vmnet|'
  r'^tun|^tap|^wg|ZeroTier|Tailscale|Loopback',
  caseSensitive: false,
);

bool isVirtualAdapter(String name) => _virtual.hasMatch(name);

/// This device's IPv4 addresses on private networks.
/// Without virtual adapters, unless [all].
Future<List<InternetAddress>> localAddresses({bool all = false}) async {
  try {
    return [
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      ))
        if (all || !isVirtualAdapter(i.name))
          for (final a in i.addresses)
            if (isPrivate(a.address)) a,
    ];
  } catch (_) {
    return [];
  }
}

bool isPrivate(String ip) {
  final p = ip.split('.').map(int.tryParse).toList();
  if (p.length != 4 || p.contains(null)) return false;
  final [a!, b!, _, _] = p;
  return a == 10 || (a == 172 && b >= 16 && b <= 31) || (a == 192 && b == 168);
}

/// The other addresses on this device's networks, one list per network,
/// assuming the usual home network of 254 addresses. At most [maxNetworks].
Future<List<List<String>>> neighbours({int maxNetworks = 3}) async {
  final own = await localAddresses();
  final prefixes = <String>{
    for (final a in own) a.address.split('.').take(3).join('.'),
  }.take(maxNetworks);
  final mine = {for (final a in own) a.address};
  return [
    for (final p in prefixes)
      [
        for (var i = 1; i < 255; i++)
          if (!mine.contains('$p.$i')) '$p.$i',
      ],
  ];
}

/// Sends an SSDP search out of every network adapter and collects the
/// speakers that answer.
Future<Set<String>> searchSonos({
  Duration timeout = const Duration(seconds: 3),
}) async {
  final found = <String>{};
  // One socket per adapter: with only "any adapter", Windows sends the search
  // out of a single one, which may be a VPN or virtual adapter.
  final sockets = <RawDatagramSocket>[];
  for (final a in [
    InternetAddress.anyIPv4,
    ...await localAddresses(all: true),
  ]) {
    try {
      sockets.add(await RawDatagramSocket.bind(a, 0));
    } catch (_) {}
  }

  const search =
      'M-SEARCH * HTTP/1.1\r\n'
      'HOST: 239.255.255.250:1900\r\n'
      'MAN: "ssdp:discover"\r\n'
      'MX: 1\r\n'
      'ST: urn:schemas-upnp-org:device:ZonePlayer:1\r\n'
      '\r\n';
  final data = utf8.encode(search);
  final target = InternetAddress('239.255.255.250');

  final subs = [
    for (final socket in sockets)
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket.receive();
        if (dg == null) return;
        final text = utf8.decode(dg.data, allowMalformed: true);
        if (text.contains('Sonos') || text.contains('ZonePlayer')) {
          found.add(dg.address.address);
        }
      }, onError: (_) {}),
  ];
  for (final s in sockets) {
    s.multicastHops = 4;
  }

  // UDP is lossy: send the search a few times.
  for (var i = 0; i < 3; i++) {
    for (final s in sockets) {
      try {
        s.send(data, target, 1900);
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  await Future<void>.delayed(timeout);
  for (final s in subs) {
    await s.cancel();
  }
  for (final s in sockets) {
    s.close();
  }
  return found;
}

/// Which of [hosts] are Sonos speakers: tries to connect to [port] and reads
/// the device description of those that accept. Only connects out, so a
/// firewall that blocks incoming answers doesn't stop it.
Future<Set<String>> scanForSonos(
  Iterable<String> hosts, {
  int port = 1400,
  Duration connectTimeout = const Duration(milliseconds: 1500),
  int parallel = 128,
}) async {
  final queue = hosts.toList();
  final open = <String>[];
  Future<void> worker() async {
    while (queue.isNotEmpty) {
      final host = queue.removeLast();
      try {
        final s = await Socket.connect(host, port, timeout: connectTimeout);
        s.destroy();
        open.add(host);
      } catch (_) {}
    }
  }

  await Future.wait([for (var i = 0; i < parallel; i++) worker()]);

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  final found = <String>{};
  try {
    await Future.wait([
      for (final host in open)
        () async {
          try {
            final req = await client.get(
              host,
              port,
              '/xml/device_description.xml',
            );
            final res = await req.close().timeout(const Duration(seconds: 3));
            final body = await res
                .transform(utf8.decoder)
                .join()
                .timeout(const Duration(seconds: 3));
            if (body.contains('ZonePlayer') || body.contains('Sonos')) {
              found.add(host);
            }
          } catch (_) {}
        }(),
    ]);
  } finally {
    client.close(force: true);
  }
  return found;
}
