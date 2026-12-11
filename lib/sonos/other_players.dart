import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'models.dart';

/// Speaker brands Sonso can control besides Sonos.
enum Brand { sonos, bluos, musiccast }

extension BrandName on Brand {
  String get label => switch (this) {
    Brand.sonos => 'Sonos',
    Brand.bluos => 'Bluesound (BluOS)',
    Brand.musiccast => 'Yamaha MusicCast',
  };
}

/// What a non-Sonos player is doing right now.
class PlayerStatus {
  const PlayerStatus({
    required this.playState,
    this.track,
    this.volume,
    this.muted,
  });
  final PlayState playState;
  final TrackInfo? track;

  /// 0 to 100, or null when the player didn't say.
  final int? volume;
  final bool? muted;
}

/// A speaker of another brand found on the network.
abstract class OtherPlayer {
  OtherPlayer(this.ip, this.name, this.client);
  final String ip;
  String name;
  final http.Client client;

  Brand get brand;

  /// A stable id for the app's room list.
  String get id => '${brand.name}:$ip';

  Future<PlayerStatus> status();
  Future<void> play();
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  Future<void> setVolume(int percent);
  Future<void> setMute(bool mute);

  Future<String> getText(Uri uri) async {
    final res = await client.get(uri).timeout(const Duration(seconds: 4));
    if (res.statusCode != 200) throw Exception('${res.statusCode} from $ip');
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  /// This player as a one-speaker room for the app.
  SonosGroup asGroup() => SonosGroup(
    id: id,
    coordinatorUuid: id,
    members: [SonosSpeaker(uuid: id, name: name, ip: ip, brand: brand)],
  );
}

// ---------------- Bluesound / BluOS ----------------

/// BluOS players answer on port 11000 with small XML documents.
class BluosPlayer extends OtherPlayer {
  BluosPlayer(super.ip, super.name, super.client);

  @override
  Brand get brand => Brand.bluos;

  Uri _u(String path, [Map<String, String>? q]) => Uri(
    scheme: 'http',
    host: ip,
    port: 11000,
    path: path,
    queryParameters: q,
  );

  static PlayerStatus parseStatus(String xml, String ip) {
    final root = XmlDocument.parse(xml).rootElement;
    String? t(String name) => root
        .findElements(name)
        .map((e) => e.innerText.trim())
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    final state = switch (t('state')) {
      'play' || 'stream' => PlayState.playing,
      'pause' => PlayState.paused,
      _ => PlayState.stopped,
    };
    final title = t('title1');
    final art = t('image');
    final vol = int.tryParse(t('volume') ?? '');
    return PlayerStatus(
      playState: state,
      track: title == null
          ? null
          : TrackInfo(
              title: title,
              artist: t('title2') ?? '',
              album: t('title3') ?? '',
              artUrl: art == null
                  ? null
                  : art.startsWith('/')
                  ? 'http://$ip:11000$art'
                  : art,
            ),
      volume: vol?.clamp(0, 100),
      muted: t('mute') == null ? null : t('mute') != '0',
    );
  }

  /// The player's name from `/SyncStatus`, or null if this isn't a BluOS player.
  static String? parseName(String xml) {
    final root = XmlDocument.parse(xml).rootElement;
    if (root.name.local != 'SyncStatus') return null;
    return root.getAttribute('name');
  }

  @override
  Future<PlayerStatus> status() async =>
      parseStatus(await getText(_u('/Status')), ip);
  @override
  Future<void> play() => getText(_u('/Play'));
  @override
  Future<void> pause() => getText(_u('/Pause'));
  @override
  Future<void> next() => getText(_u('/Skip'));
  @override
  Future<void> previous() => getText(_u('/Back'));
  @override
  Future<void> setVolume(int percent) =>
      getText(_u('/Volume', {'level': '${percent.clamp(0, 100)}'}));
  @override
  Future<void> setMute(bool mute) =>
      getText(_u('/Volume', {'mute': mute ? '1' : '0'}));
}

// ---------------- Yamaha MusicCast ----------------

/// MusicCast ("Yamaha Extended Control") speaks JSON over plain HTTP.
class MusicCastPlayer extends OtherPlayer {
  MusicCastPlayer(super.ip, super.name, super.client);

  @override
  Brand get brand => Brand.musiccast;

  Uri _u(String path, [Map<String, String>? q]) => Uri(
    scheme: 'http',
    host: ip,
    path: '/YamahaExtendedControl/v1$path',
    queryParameters: q,
  );

  Future<Map<String, dynamic>> _json(Uri u) async =>
      jsonDecode(await getText(u)) as Map<String, dynamic>;

  static PlayerStatus parseStatus(
    Map<String, dynamic> main,
    Map<String, dynamic> play,
    String ip,
  ) {
    final state = switch (play['playback']) {
      'play' => PlayState.playing,
      'pause' => PlayState.paused,
      _ => PlayState.stopped,
    };
    final maxVol = (main['max_volume'] as num?)?.toInt() ?? 100;
    final vol = (main['volume'] as num?)?.toInt();
    final title = play['track'] as String? ?? '';
    final art = play['albumart_url'] as String? ?? '';
    final input = main['input'] as String? ?? '';
    return PlayerStatus(
      playState: state,
      track: title.isEmpty && input.isEmpty
          ? null
          : TrackInfo(
              title: title.isEmpty ? input : title,
              artist: play['artist'] as String? ?? '',
              album: play['album'] as String? ?? '',
              artUrl: art.isEmpty
                  ? null
                  : art.startsWith('/')
                  ? 'http://$ip$art'
                  : art,
            ),
      volume: vol == null || maxVol <= 0
          ? null
          : (vol * 100 / maxVol).round().clamp(0, 100),
      muted: main['mute'] as bool?,
    );
  }

  @override
  Future<PlayerStatus> status() async {
    final main = await _json(_u('/main/getStatus'));
    Map<String, dynamic> play = const {};
    try {
      play = await _json(_u('/netusb/getPlayInfo'));
    } catch (_) {
      // Some inputs (HDMI, optical) have no network playback info.
    }
    return parseStatus(main, play, ip);
  }

  Future<void> _playback(String what) =>
      getText(_u('/netusb/setPlayback', {'playback': what}));

  @override
  Future<void> play() => _playback('play');
  @override
  Future<void> pause() => _playback('pause');
  @override
  Future<void> next() => _playback('next');
  @override
  Future<void> previous() => _playback('previous');

  int _max = 100;

  @override
  Future<void> setVolume(int percent) async {
    try {
      final m = await _json(_u('/main/getStatus'));
      _max = (m['max_volume'] as num?)?.toInt() ?? _max;
    } catch (_) {}
    await getText(
      _u('/main/setVolume', {'volume': '${(percent * _max / 100).round()}'}),
    );
  }

  @override
  Future<void> setMute(bool mute) =>
      getText(_u('/main/setMute', {'enable': '$mute'}));
}

// ---------------- Finding them ----------------

/// Works out whether the device at [ip] is a BluOS or MusicCast player.
/// Returns null for anything else (including Sonos).
Future<OtherPlayer?> probePlayer(String ip, http.Client client) async {
  Future<String?> tryGet(Uri u) async {
    try {
      final r = await client.get(u).timeout(const Duration(seconds: 2));
      return r.statusCode == 200 ? utf8.decode(r.bodyBytes) : null;
    } catch (_) {
      return null;
    }
  }

  final blu = await tryGet(Uri.parse('http://$ip:11000/SyncStatus'));
  if (blu != null) {
    try {
      final name = BluosPlayer.parseName(blu);
      if (name != null) return BluosPlayer(ip, name, client);
    } catch (_) {}
  }
  final yam = await tryGet(
    Uri.parse('http://$ip/YamahaExtendedControl/v1/system/getNetworkStatus'),
  );
  if (yam != null) {
    try {
      final j = jsonDecode(yam) as Map<String, dynamic>;
      final name = j['network_name'] as String?;
      if (j['response_code'] == 0 && name != null) {
        return MusicCastPlayer(ip, name, client);
      }
    } catch (_) {}
  }
  return null;
}

/// Finds addresses of UPnP media renderers with SSDP; BluOS and MusicCast
/// speakers announce themselves that way.
Future<Set<String>> discoverRenderers({
  Duration timeout = const Duration(seconds: 3),
}) async {
  final found = <String>{};
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.multicastHops = 4;
  final data = utf8.encode(
    'M-SEARCH * HTTP/1.1\r\n'
    'HOST: 239.255.255.250:1900\r\n'
    'MAN: "ssdp:discover"\r\n'
    'MX: 1\r\n'
    'ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n'
    '\r\n',
  );
  final sub = socket.listen((e) {
    if (e != RawSocketEvent.read) return;
    final dg = socket.receive();
    if (dg != null) found.add(dg.address.address);
  });
  for (var i = 0; i < 3; i++) {
    socket.send(data, InternetAddress('239.255.255.250'), 1900);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  await Future<void>.delayed(timeout);
  await sub.cancel();
  socket.close();
  return found;
}
