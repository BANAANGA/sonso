import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'models.dart';
import 'other_players.dart';

/// Bose SoundTouch speakers: XML over HTTP on port 8090, on the local network
/// only. Bose published this API when it closed the SoundTouch cloud service.
class SoundTouchPlayer extends OtherPlayer {
  SoundTouchPlayer(super.ip, super.name, super.client, this.deviceId);

  static const port = 8090;

  /// The speaker's MAC address; groups ("zones") are made with it.
  final String deviceId;

  @override
  Brand get brand => Brand.soundtouch;
  @override
  bool get canShuffle => true;
  @override
  bool get canGroup => true;
  @override
  bool get canBrowse => true;

  Uri _u(String path) => Uri(scheme: 'http', host: ip, port: port, path: path);

  Future<void> _post(String path, String xml) async {
    final res = await client
        .post(_u(path), headers: {'Content-Type': 'text/xml'}, body: xml)
        .timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) throw Exception('${res.statusCode} from $ip');
  }

  static String _xml(XmlElement e) => e.toXmlString();
  static XmlElement _el(
    String name, [
    Map<String, String> attributes = const {},
    List<XmlNode> children = const [],
  ]) => XmlElement(XmlName(name), [
    for (final a in attributes.entries) XmlAttribute(XmlName(a.key), a.value),
  ], children);

  Future<void> _key(String key) async {
    for (final state in ['press', 'release']) {
      await _post(
        '/key',
        _xml(_el('key', {'state': state, 'sender': 'Gabbo'}, [XmlText(key)])),
      );
    }
  }

  // ---------------- Status ----------------

  static String? _text(XmlElement e, String name) {
    final t = e.findElements(name).firstOrNull?.innerText.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static String? _source(String xml) =>
      XmlDocument.parse(xml).rootElement.getAttribute('source');

  static PlayerStatus parseStatus(String playing, String volume) {
    final p = XmlDocument.parse(playing).rootElement;
    final v = XmlDocument.parse(volume).rootElement;
    final source = p.getAttribute('source') ?? '';
    final content = p.findElements('ContentItem').firstOrNull;
    final account = content?.getAttribute('sourceAccount') ?? '';
    final title =
        _text(p, 'track') ??
        _text(p, 'stationName') ??
        (content == null ? null : _text(content, 'itemName')) ??
        _sourceName(source, account);
    final off = source == 'STANDBY' || source == 'INVALID_SOURCE';
    final art = p.findElements('art').firstOrNull;
    final artUrl = art?.innerText.trim() ?? '';
    // Not in the document, but speakers report <time total="180">32</time>.
    final time = p.findElements('time').firstOrNull;
    final total = int.tryParse(time?.getAttribute('total') ?? '') ?? 0;
    final at = int.tryParse(time?.innerText.trim() ?? '');
    final kind = switch (source) {
      'PRODUCT' => TrackKind.tv,
      'AUX' => TrackKind.lineIn,
      _ => TrackKind.music,
    };
    final shuffle = _text(p, 'shuffleSetting');
    final repeat = _text(p, 'repeatSetting');
    final vol = int.tryParse(
      _text(v, 'targetvolume') ?? _text(v, 'actualvolume') ?? '',
    );
    return PlayerStatus(
      playState: off
          ? PlayState.stopped
          : switch (_text(p, 'playStatus')) {
              'PLAY_STATE' => PlayState.playing,
              'BUFFERING_STATE' => PlayState.transitioning,
              'PAUSE_STATE' => PlayState.paused,
              // The TV and AUX inputs have no play state of their own.
              null when kind != TrackKind.music => PlayState.playing,
              _ => PlayState.stopped,
            },
      track: off
          ? null
          : TrackInfo(
              title: title,
              artist: _text(p, 'artist') ?? '',
              album: _text(p, 'album') ?? '',
              artUrl: artUrl.startsWith('http') ? artUrl : null,
              kind: kind,
              position: total > 0 && at != null ? Duration(seconds: at) : null,
              duration: total > 0 ? Duration(seconds: total) : null,
            ),
      volume: vol?.clamp(0, 100),
      muted: switch (_text(v, 'muteenabled')) {
        null => null,
        final m => m == 'true',
      },
      shuffle: shuffle == null ? null : shuffle != 'SHUFFLE_OFF',
      repeat: repeat == null ? null : repeat != 'REPEAT_OFF',
    );
  }

  static String _sourceName(String source, String account) => switch (source) {
    'PRODUCT' => account.startsWith('TV') || account.isEmpty ? 'TV' : account,
    'AUX' => 'AUX',
    'BLUETOOTH' => 'Bluetooth',
    'AIRPLAY' => 'AirPlay',
    'SPOTIFY' => 'Spotify',
    _ => source,
  };

  int? _volume;
  bool _standby = false;
  String _nowPlaying = '/nowPlaying';

  Future<String> _playing() async {
    try {
      return await getText(_u(_nowPlaying));
    } catch (_) {
      // Older firmware spells it this way.
      final r = await getText(_u('/now_playing'));
      _nowPlaying = '/now_playing';
      return r;
    }
  }

  @override
  Future<PlayerStatus> status() async {
    final [playing, volume, zone] = await Future.wait([
      _playing(),
      getText(_u('/volume')),
      getText(_u('/getZone')).catchError((_) => '<zone/>'),
    ]);
    final s = parseStatus(playing, volume);
    _volume = s.volume;
    _standby = _source(playing) == 'STANDBY';
    _followers = parseZone(zone, deviceId);
    return s;
  }

  // ---------------- Playback ----------------

  @override
  Future<void> play() => _key(_standby ? 'POWER' : 'PLAY');
  @override
  Future<void> pause() => _key('PAUSE');
  @override
  Future<void> next() => _key('NEXT_TRACK');
  @override
  Future<void> previous() => _key('PREV_TRACK');
  @override
  Future<void> setShuffle(bool on) => _key(on ? 'SHUFFLE_ON' : 'SHUFFLE_OFF');
  @override
  Future<void> setRepeat(bool on) => _key(on ? 'REPEAT_ALL' : 'REPEAT_OFF');

  @override
  Future<void> setVolume(int percent) {
    _volume = percent.clamp(0, 100);
    return _post('/volume', '<volume>$_volume</volume>');
  }

  @override
  Future<void> setMute(bool mute) async {
    if (_volume == null) await status();
    await _post(
      '/volume',
      '<volume>${_volume ?? 0}<muteenabled>$mute</muteenabled></volume>',
    );
  }

  // ---------------- Bass ----------------

  @override
  Future<BassRange?> bass() async {
    final caps = XmlDocument.parse(await getText(_u('/bassCapabilities')))
        .rootElement;
    if (_text(caps, 'bassAvailable') != 'true') return null;
    final now = XmlDocument.parse(await getText(_u('/bass'))).rootElement;
    final min = int.tryParse(_text(caps, 'bassMin') ?? '') ?? -9;
    final max = int.tryParse(_text(caps, 'bassMax') ?? '') ?? 0;
    if (min >= max) return null;
    final value = int.tryParse(_text(now, 'targetbass') ?? '') ?? 0;
    return (value: value.clamp(min, max), min: min, max: max);
  }

  @override
  Future<void> setBass(int value) => _post('/bass', '<bass>$value</bass>');

  // ---------------- Presets and inputs ----------------

  @override
  Future<PlayerMusicPage> browse([String? key]) async {
    final [presets, sources] = await Future.wait([
      getText(_u('/presets')),
      getText(_u('/sources')),
    ]);
    final p = parsePresets(presets);
    final s = parseSources(sources);
    return PlayerMusicPage(
      items: [
        if (p.isNotEmpty) const PlayerMusicItem(title: 'Presets'),
        ...p,
        if (s.isNotEmpty) const PlayerMusicItem(title: 'Inputs'),
        ...s,
      ],
    );
  }

  static List<PlayerMusicItem> parsePresets(String xml) => [
    for (final p in XmlDocument.parse(xml).rootElement.findElements('preset'))
      if (int.tryParse(p.getAttribute('id') ?? '') case final int id
          when id >= 1 && id <= 6)
        () {
          final c = p.findElements('ContentItem').firstOrNull;
          final art = c == null ? null : _text(c, 'containerArt');
          return PlayerMusicItem(
            title: (c == null ? null : _text(c, 'itemName')) ?? 'Preset $id',
            subtitle: 'Preset $id',
            artUrl: art != null && art.startsWith('http') ? art : null,
            play: 'PRESET_$id',
          );
        }(),
  ];

  /// Inputs that can be picked directly. Streaming services need a song or
  /// station too, and those came from the cloud service.
  static List<PlayerMusicItem> parseSources(String xml) => [
    for (final s in XmlDocument.parse(
      xml,
    ).rootElement.findElements('sourceItem'))
      if (s.getAttribute('status') == 'READY' &&
          const {
            'AUX',
            'BLUETOOTH',
            'PRODUCT',
          }.contains(s.getAttribute('source')))
        () {
          final source = s.getAttribute('source')!;
          final account = s.getAttribute('sourceAccount') ?? '';
          final name = s.innerText.trim();
          return PlayerMusicItem(
            title: name.isEmpty || name == account
                ? _sourceName(source, account)
                : name,
            play: _xml(
              _el('ContentItem', {
                'source': source,
                if (account.isNotEmpty && source != 'BLUETOOTH')
                  'sourceAccount': account,
              }),
            ),
          );
        }(),
  ];

  @override
  Future<void> start(String action) =>
      action.startsWith('PRESET_') ? _key(action) : _post('/select', action);

  // ---------------- Grouping ----------------

  List<String> _followers = const [];
  @override
  List<String> get followers => _followers;

  /// Ids of the speakers following [self]; empty when it follows another.
  static List<String> parseZone(String xml, String self) {
    final z = XmlDocument.parse(xml).rootElement;
    String mac(String? s) => (s ?? '').trim().toUpperCase();
    if (mac(z.getAttribute('master')) != mac(self)) return const [];
    return [
      for (final m in z.findElements('member'))
        if (mac(m.innerText) != mac(self))
          if (m.getAttribute('ipaddress') case final String ip)
            '${Brand.soundtouch.name}:$ip',
    ];
  }

  String _zone(List<OtherPlayer> players, {bool sender = false}) => _xml(
    _el(
      'zone',
      {'master': deviceId, if (sender) 'senderIPAddress': ip},
      [
        for (final p in players)
          _el(
            'member',
            {'ipaddress': p.ip},
            [XmlText((p as SoundTouchPlayer).deviceId)],
          ),
      ],
    ),
  );

  @override
  Future<void> addFollowers(List<OtherPlayer> players) => _followers.isEmpty
      ? _post('/setZone', _zone(players, sender: true))
      : _post('/addZoneSlave', _zone(players));
  @override
  Future<void> removeFollowers(List<OtherPlayer> players) =>
      _post('/removeZoneSlave', _zone(players));
}

/// The SoundTouch speaker at [ip], or null when there is none.
Future<SoundTouchPlayer?> probeSoundTouch(String ip, http.Client client) async {
  final xml = await probeText(
    Uri(scheme: 'http', host: ip, port: SoundTouchPlayer.port, path: '/info'),
    client,
  );
  if (xml == null) return null;
  try {
    final root = XmlDocument.parse(xml).rootElement;
    final id = root.getAttribute('deviceID');
    final name = SoundTouchPlayer._text(root, 'name');
    if (root.name.local != 'info' || id == null || name == null) return null;
    return SoundTouchPlayer(ip, name, client, id);
  } catch (_) {
    return null;
  }
}
