import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'bluos.dart';
import 'models.dart';
import 'soundtouch.dart';

export 'bluos.dart';
export 'soundtouch.dart';

/// Speaker brands Sonso can control besides Sonos.
enum Brand { sonos, bluos, musiccast, soundtouch }

extension BrandName on Brand {
  String get label => switch (this) {
    Brand.sonos => 'Sonos',
    Brand.bluos => 'BluOS',
    Brand.musiccast => 'Yamaha MusicCast',
    Brand.soundtouch => 'Bose SoundTouch',
  };
}

/// What a non-Sonos player is doing right now.
class PlayerStatus {
  const PlayerStatus({
    required this.playState,
    this.track,
    this.volume,
    this.muted,
    this.shuffle,
    this.repeat,
  });
  final PlayState playState;
  final TrackInfo? track;

  /// 0 to 100, or null when the player didn't say.
  final int? volume;
  final bool? muted;
  final bool? shuffle;
  final bool? repeat;
}

/// A line in a player's own music menu: something to open ([browseKey]), to
/// play ([play]), both, or just a heading.
class PlayerMusicItem {
  const PlayerMusicItem({
    required this.title,
    this.subtitle = '',
    this.artUrl,
    this.browseKey,
    this.play,
    this.actions = const [],
  });
  final String title;
  final String subtitle;
  final String? artUrl;
  final String? browseKey;

  /// What to hand to [OtherPlayer.start].
  final String? play;

  /// More things to do with it, such as "Add to queue".
  final List<({String label, String action})> actions;

  bool get isHeading => browseKey == null && play == null;
}

class PlayerMusicPage {
  const PlayerMusicPage({required this.items, this.searchKey, this.nextKey});
  final List<PlayerMusicItem> items;

  /// Set when this page can be searched.
  final String? searchKey;

  /// Set when there is more to load.
  final String? nextKey;
}

typedef BassRange = ({int value, int min, int max});

/// A speaker of another brand found on the network.
abstract class OtherPlayer {
  OtherPlayer(this.ip, this.name, this.client);
  final String ip;
  String name;
  final http.Client client;

  Brand get brand;

  /// The IP address, with the port when it isn't the usual one.
  String get address => ip;

  /// A stable id for the app's room list.
  String get id => '${brand.name}:$address';

  Future<PlayerStatus> status();

  /// Calls [onChange] when the player reports a change by itself. Does
  /// nothing for brands that have to be asked.
  void listen(void Function() onChange) {}

  /// Makes the next [status] ask the player again.
  void reload() {}
  void close() {}

  Future<void> play();
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  Future<void> setVolume(int percent);
  Future<void> setMute(bool mute);

  // What follows is optional; not every brand can do it.

  Future<void> seek(Duration to) async {}

  bool get canShuffle => false;
  Future<void> setShuffle(bool on) async {}
  Future<void> setRepeat(bool on) async {}

  Future<List<TrackInfo>> queue() async => const [];
  Future<void> playQueueItem(int index) async {}

  /// The player's own music menu. Without [key], the top of it.
  bool get canBrowse => false;
  Future<PlayerMusicPage> browse([String? key]) async =>
      const PlayerMusicPage(items: []);
  Future<PlayerMusicPage> search(String key, String words) async =>
      const PlayerMusicPage(items: []);
  Future<void> start(String action) async {}

  /// Null when the bass can't be changed.
  Future<BassRange?> bass() async => null;
  Future<void> setBass(int value) async {}

  /// Ids of the players that play along with this one.
  bool get canGroup => false;
  List<String> get followers => const [];
  Future<void> addFollowers(List<OtherPlayer> players) async {}
  Future<void> removeFollowers(List<OtherPlayer> players) async {}

  /// Takes this player out of the group it leads.
  Future<void> leaveOwnGroup(List<OtherPlayer> followers) =>
      removeFollowers(followers);

  Future<String> getText(Uri uri, {Duration? timeout}) async {
    final res = await client
        .get(uri)
        .timeout(timeout ?? const Duration(seconds: 4));
    if (res.statusCode != 200) throw Exception('${res.statusCode} from $ip');
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  SonosSpeaker get speaker =>
      SonosSpeaker(uuid: id, name: name, ip: ip, brand: brand);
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

/// A quick look whether anything answers at [uri].
Future<String?> probeText(Uri uri, http.Client client) async {
  try {
    final r = await client.get(uri).timeout(const Duration(seconds: 2));
    if (r.statusCode != 200) return null;
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  } catch (_) {
    return null;
  }
}

Future<MusicCastPlayer?> _probeMusicCast(String ip, http.Client client) async {
  final text = await probeText(
    Uri.parse('http://$ip/YamahaExtendedControl/v1/system/getNetworkStatus'),
    client,
  );
  if (text == null) return null;
  try {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final name = j['network_name'] as String?;
    if (j['response_code'] != 0 || name == null) return null;
    return MusicCastPlayer(ip, name, client);
  } catch (_) {
    return null;
  }
}

/// Works out which brand answers at [address] (`ip`, or `ip:port` for BluOS).
/// Returns null for anything else, including Sonos.
Future<OtherPlayer?> probePlayer(String address, http.Client client) async {
  if (address.contains(':')) return probeBluos(address, client);
  final found = await Future.wait<OtherPlayer?>([
    probeBluos(address, client),
    _probeMusicCast(address, client),
    probeSoundTouch(address, client),
  ]);
  return found.nonNulls.firstOrNull;
}

/// Addresses that may be speakers of another brand: BluOS players announce
/// themselves with LSDP, MusicCast and SoundTouch as UPnP media renderers.
Future<Set<String>> discoverRenderers() async {
  final found = await Future.wait([
    for (final search in [_discoverUpnp, Lsdp.discover])
      search().catchError((Object _) => <String>{}),
  ]);
  return {...found[0], ...found[1]};
}

Future<Set<String>> _discoverUpnp({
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
