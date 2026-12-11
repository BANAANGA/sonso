import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import 'models.dart';
import 'other_players.dart';

/// `/SyncStatus`: the player itself and the group it is in.
class BluosSync {
  const BluosSync({
    required this.name,
    this.version,
    this.volume,
    this.muted,
    this.master,
    this.slaves = const [],
  });
  final String name;

  /// Changes whenever anything in here changes; `/Status` repeats it.
  final String? version;
  final int? volume;
  final bool? muted;

  /// Address of the group's main player when this one follows another.
  final String? master;

  /// Addresses of the players following this one.
  final List<String> slaves;

  /// Null when [xml] isn't a BluOS `/SyncStatus`.
  static BluosSync? parse(String xml) {
    final root = XmlDocument.parse(xml).rootElement;
    final name = root.getAttribute('name');
    if (root.name.local != 'SyncStatus' || name == null) return null;
    String address(String ip, XmlElement e) =>
        BluosPlayer.addressOf(ip, int.tryParse(e.getAttribute('port') ?? ''));
    final master = root.findElements('master').firstOrNull;
    final vol = int.tryParse(root.getAttribute('volume') ?? '');
    final unmuted = int.tryParse(root.getAttribute('muteVolume') ?? '');
    final mute = root.getAttribute('mute');
    return BluosSync(
      name: name,
      version: root.getAttribute('syncStat') ?? root.getAttribute('etag'),
      volume: BluosPlayer.level(mute == '1' ? unmuted ?? vol : vol),
      muted: mute == null ? null : mute == '1',
      master: master == null ? null : address(master.innerText.trim(), master),
      slaves: [
        for (final s in root.findElements('slave'))
          if (s.getAttribute('id') case final String id) address(id, s),
      ],
    );
  }
}

/// Bluesound, NAD and other BluOS players. They answer plain HTTP requests
/// with small XML documents, usually on port 11000.
///
/// Follows the rules of the BluOS Custom Integration API: one waiting request
/// ("long poll") per player, and never two of the same within a second.
class BluosPlayer extends OtherPlayer {
  BluosPlayer(
    super.ip,
    super.name,
    super.client, {
    this.port = defaultPort,
    this._sync,
  });

  static const defaultPort = 11000;

  /// A NAD CI580 holds four players behind one address, on different ports.
  final int port;

  static String addressOf(String ip, int? port) =>
      port == null || port == defaultPort ? ip : '$ip:$port';

  /// -1 means the player has a fixed volume.
  static int? level(int? v) => v == null || v < 0 ? null : v.clamp(0, 100);

  @override
  Brand get brand => Brand.bluos;
  @override
  String get address => addressOf(ip, port);
  @override
  bool get canShuffle => true;
  @override
  bool get canGroup => true;
  @override
  bool get canBrowse => true;

  // Built by hand: the API wants percent escapes, and Dart's query encoder
  // writes spaces as plus signs.
  Uri _u(String path, [Map<String, String> q = const {}]) => Uri.parse(
    'http://$ip:$port$path'
    '${q.isEmpty ? '' : '?'}'
    '${q.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}',
  );

  // ---------------- Status ----------------

  BluosSync? _sync;
  PlayerStatus? _status;
  DateTime _statusAt = DateTime.now();
  String? _statusEtag;
  String? _syncEtag;
  ({String? skip, String? back})? _radio;
  bool _canSeek = false;
  bool _stale = false;

  static PlayerStatus parseStatus(
    String xml,
    String ip, [
    int port = defaultPort,
  ]) {
    final root = XmlDocument.parse(xml).rootElement;
    String? t(String name) => root
        .findElements(name)
        .map((e) => e.innerText.trim())
        .where((s) => s.isNotEmpty)
        .firstOrNull;
    final state = switch (t('state')) {
      'play' || 'stream' => PlayState.playing,
      'connecting' => PlayState.transitioning,
      'pause' => PlayState.paused,
      _ => PlayState.stopped,
    };
    final title = t('title1');
    final muted = t('mute') == null ? null : t('mute') != '0';
    final vol = int.tryParse(t('volume') ?? '');
    // A stream (radio, an input) doesn't come from the queue. It can only be
    // skipped when the player offers an action for it.
    final stream = root.findElements('streamUrl').isNotEmpty;
    final song = int.tryParse(t('song') ?? '');
    final secs = double.tryParse(t('secs') ?? '')?.round();
    final total = double.tryParse(t('totlen') ?? '')?.round();
    return PlayerStatus(
      playState: state,
      track: title == null
          ? null
          : TrackInfo(
              title: title,
              artist: t('title2') ?? '',
              album: t('title3') ?? '',
              artUrl: resolve(t('image'), ip, port),
              kind: t('service') == 'Capture'
                  ? TrackKind.lineIn
                  : TrackKind.music,
              skippable: !stream || _action(root, 'skip') != null,
              queueNumber: stream || song == null ? null : song + 1,
              position: total == null || secs == null
                  ? null
                  : Duration(seconds: secs),
              duration: total == null || total <= 0
                  ? null
                  : Duration(seconds: total),
            ),
      volume: level(
        muted == true ? int.tryParse(t('muteVolume') ?? '') ?? vol : vol,
      ),
      muted: muted,
      shuffle: stream || t('shuffle') == null ? null : t('shuffle') == '1',
      repeat: stream || t('repeat') == null ? null : t('repeat') != '2',
    );
  }

  static String? _action(XmlElement status, String name) => status
      .findAllElements('action')
      .where((a) => a.getAttribute('name') == name)
      .map((a) => a.getAttribute('url'))
      .where((u) => u != null && u.isNotEmpty)
      .firstOrNull;

  static String? resolve(String? url, String ip, int port) {
    if (url == null || url.isEmpty) return null;
    try {
      return Uri.parse('http://$ip:$port/').resolve(url).toString();
    } on FormatException {
      return null;
    }
  }

  /// The player's name from `/SyncStatus`, or null if this isn't BluOS.
  static String? parseName(String xml) => BluosSync.parse(xml)?.name;

  Map<String, String> _wait(bool wait, String? etag) =>
      wait && etag != null ? {'timeout': '100', 'etag': etag} : const {};

  static const _pollTimeout = Duration(seconds: 115);

  Future<void> _fetchSync({bool wait = false}) async {
    final q = _wait(wait, _syncEtag);
    final xml = await getText(
      _u('/SyncStatus', q),
      timeout: q.isEmpty ? null : _pollTimeout,
    );
    final s = BluosSync.parse(xml);
    if (s == null) return;
    _syncEtag = XmlDocument.parse(xml).rootElement.getAttribute('etag');
    _sync = s;
    name = s.name;
  }

  Future<void> _fetchStatus({bool wait = false}) async {
    final q = _wait(wait, _statusEtag);
    final xml = await getText(
      _u('/Status', q),
      timeout: q.isEmpty ? null : _pollTimeout,
    );
    final root = XmlDocument.parse(xml).rootElement;
    _status = parseStatus(xml, ip, port);
    _statusAt = DateTime.now();
    _statusEtag = root.getAttribute('etag');
    _radio = root.findElements('streamUrl').isEmpty
        ? null
        : (skip: _action(root, 'skip'), back: _action(root, 'back'));
    _canSeek =
        root.findElements('canSeek').firstOrNull?.innerText.trim() == '1';
    final version = root.findElements('syncStat').firstOrNull?.innerText.trim();
    if (_sync == null ||
        _stale ||
        version != null && version != _sync!.version) {
      _stale = false;
      await _fetchSync();
    }
  }

  /// What the player last reported; only asks when nothing is known yet.
  /// [listen] keeps it up to date.
  @override
  Future<PlayerStatus> status() async {
    if (_status == null || _stale) await _fetchStatus();
    final s = _status!;
    final sync = _sync;
    final t = s.track;
    final d = t?.duration;
    var track = t;
    if (t != null && d != null && s.playState == PlayState.playing) {
      final now =
          (t.position ?? Duration.zero) + DateTime.now().difference(_statusAt);
      track = t.withTiming(position: now > d ? d : now, duration: d);
    }
    // A follower's /Status is a copy of its leader's, volume included.
    final follows = sync?.master != null;
    return PlayerStatus(
      playState: s.playState,
      track: track,
      volume: follows ? sync!.volume : s.volume,
      muted: follows ? sync!.muted : s.muted,
      shuffle: s.shuffle,
      repeat: s.repeat,
    );
  }

  @override
  void reload() => _stale = true;

  bool _listening = false;
  bool _closed = false;
  Timer? _pause;

  @override
  void listen(void Function() onChange) {
    if (_listening) return;
    _listening = true;
    unawaited(_loop(onChange));
  }

  Future<void> _loop(void Function() onChange) async {
    var gap = const Duration(milliseconds: 1100);
    while (!_closed) {
      await _sleep(gap);
      if (_closed) return;
      final began = DateTime.now();
      try {
        if (_sync?.master != null) {
          await _fetchSync(wait: true);
        } else {
          await _fetchStatus(wait: true);
        }
        if (_closed) return;
        final left =
            const Duration(milliseconds: 1100) -
            DateTime.now().difference(began);
        gap = left.isNegative ? Duration.zero : left;
        // Without an etag the player can't tell us about changes.
        if (_statusEtag == null) gap = const Duration(seconds: 30);
        onChange();
      } catch (_) {
        // Asleep or unplugged: try again in a while, from scratch.
        _statusEtag = _syncEtag = null;
        gap = const Duration(seconds: 15);
      }
    }
  }

  Completer<void>? _sleeping;

  Future<void> _sleep(Duration d) {
    final c = _sleeping = Completer<void>();
    _pause = Timer(d, c.complete);
    return c.future;
  }

  @override
  void close() {
    _closed = true;
    _pause?.cancel();
    final s = _sleeping;
    if (s != null && !s.isCompleted) s.complete();
  }

  // ---------------- Playback ----------------

  @override
  Future<void> play() => getText(_u('/Play'));
  @override
  Future<void> pause() => getText(_u('/Pause'));

  @override
  Future<void> next() => _skip('/Skip', _radio?.skip);
  @override
  Future<void> previous() => _skip('/Back', _radio?.back);

  Future<void> _skip(String path, String? action) async {
    if (_radio == null) {
      await getText(_u(path));
    } else if (action != null) {
      await _invoke(action);
    }
  }

  @override
  Future<void> seek(Duration to) async {
    if (_canSeek) await getText(_u('/Play', {'seek': '${to.inSeconds}'}));
  }

  @override
  Future<void> setShuffle(bool on) =>
      getText(_u('/Shuffle', {'state': on ? '1' : '0'}));
  @override
  Future<void> setRepeat(bool on) =>
      getText(_u('/Repeat', {'state': on ? '0' : '2'}));

  @override
  Future<void> setVolume(int percent) => getText(
    _u('/Volume', {'level': '${percent.clamp(0, 100)}', 'tell_slaves': '0'}),
  );
  @override
  Future<void> setMute(bool mute) =>
      getText(_u('/Volume', {'mute': mute ? '1' : '0', 'tell_slaves': '0'}));

  // ---------------- Queue ----------------

  @override
  Future<List<TrackInfo>> queue() async => parseQueue(
    await getText(_u('/Playlist', {'start': '0', 'end': '499'})),
    ip,
    port,
  );

  static List<TrackInfo> parseQueue(String xml, String ip, int port) {
    final root = XmlDocument.parse(xml).rootElement;
    return [
      for (final s in root.findElements('song'))
        () {
          String t(String n) =>
              s.findElements(n).firstOrNull?.innerText.trim() ?? '';
          final service = s.getAttribute('service');
          final album = s.getAttribute('albumid');
          return TrackInfo(
            title: t('title'),
            artist: t('art'),
            album: t('alb'),
            artUrl: service == null || album == null
                ? null
                : 'http://$ip:$port/Artwork'
                      '?service=${Uri.encodeComponent(service)}'
                      '&albumid=${Uri.encodeComponent(album)}'
                      '&followRedirects=1',
          );
        }(),
    ];
  }

  @override
  Future<void> playQueueItem(int index) =>
      getText(_u('/Play', {'seek': '0', 'id': '$index'}));

  // ---------------- Music ----------------

  static const _presets = '@presets';

  /// The player's own menu: its presets, inputs, library and the streaming
  /// services set up on it.
  @override
  Future<PlayerMusicPage> browse([String? key]) async {
    if (key == _presets) {
      return PlayerMusicPage(
        items: parsePresets(await getText(_u('/Presets')), ip, port),
      );
    }
    if (key != null) {
      return parsePage(
        await getText(
          _u('/Browse', {'key': key, 'withContextMenuItems': '1'}),
          timeout: _slow,
        ),
        ip,
        port,
      );
    }
    final top = parsePage(
      await getText(_u('/Browse'), timeout: _slow),
      ip,
      port,
    );
    return PlayerMusicPage(
      searchKey: top.searchKey,
      items: [
        const PlayerMusicItem(title: 'Presets', browseKey: _presets),
        ...top.items,
      ],
    );
  }

  static const _slow = Duration(seconds: 20);

  @override
  Future<PlayerMusicPage> search(String key, String words) async => parsePage(
    await getText(_u('/Browse', {'key': key, 'q': words}), timeout: _slow),
    ip,
    port,
  );

  static List<PlayerMusicItem> parsePresets(
    String xml,
    String ip,
    int port,
  ) => [
    for (final p in XmlDocument.parse(xml).rootElement.findElements('preset'))
      if (p.getAttribute('id') case final String id)
        PlayerMusicItem(
          title: p.getAttribute('name') ?? 'Preset $id',
          artUrl: resolve(p.getAttribute('image'), ip, port),
          play: '/Preset?id=${Uri.encodeComponent(id)}',
        ),
  ];

  static PlayerMusicPage parsePage(String xml, String ip, int port) {
    final root = XmlDocument.parse(xml).rootElement;
    if (root.name.local == 'error') {
      final m = root.findElements('message').firstOrNull?.innerText.trim();
      throw Exception(m ?? 'The speaker could not open this');
    }
    String? a(XmlElement e, String n) {
      final v = e.getAttribute(n);
      return v == null || v.isEmpty ? null : v;
    }

    PlayerMusicItem item(XmlElement e) => PlayerMusicItem(
      title: a(e, 'text') ?? '',
      subtitle: a(e, 'text2') ?? '',
      artUrl: resolve(a(e, 'image'), ip, port),
      browseKey: a(e, 'browseKey'),
      play: a(e, 'playURL') ?? a(e, 'autoplayURL'),
      actions: [
        for (final m in e.findElements('contextMenu'))
          for (final i in m.findElements('item'))
            // Deleting needs a confirmation we don't offer.
            if (a(i, 'actionURL') != null && a(i, 'type') != 'delete')
              (label: a(i, 'text') ?? '', action: a(i, 'actionURL')!),
      ],
    );

    final items = <PlayerMusicItem>[];
    for (final e in root.childElements) {
      if (e.name.local == 'item') {
        items.add(item(e));
      } else if (e.name.local == 'category') {
        items.add(PlayerMusicItem(title: a(e, 'text') ?? ''));
        items.addAll(e.findElements('item').map(item));
        final more = a(e, 'nextKey');
        if (more != null) {
          items.add(PlayerMusicItem(title: 'More…', browseKey: more));
        }
      }
    }
    return PlayerMusicPage(
      items: items,
      searchKey: a(root, 'searchKey'),
      nextKey: a(root, 'nextKey'),
    );
  }

  @override
  Future<void> start(String action) => _invoke(action);

  /// Calls an address the player gave us, but only on the player itself.
  Future<void> _invoke(String url) async {
    final u = Uri.parse('http://$ip:$port/').resolve(url);
    if (u.scheme != 'http' || u.host != ip) {
      throw Exception('The speaker pointed to another address');
    }
    await getText(u, timeout: _slow);
  }

  // ---------------- Grouping ----------------

  @override
  List<String> get followers => [
    for (final a in _sync?.slaves ?? const <String>[]) '${brand.name}:$a',
  ];

  Uri _group(String path, List<OtherPlayer> players) {
    final ips = players.map((p) => p.ip).join(',');
    final ports = players.map((p) => (p as BluosPlayer).port).join(',');
    return players.length == 1
        ? Uri.parse('http://$ip:$port$path?slave=$ips&port=$ports')
        : Uri.parse('http://$ip:$port$path?slaves=$ips&ports=$ports');
  }

  @override
  Future<void> addFollowers(List<OtherPlayer> players) =>
      getText(_group('/AddSlave', players), timeout: _slow);
  @override
  Future<void> removeFollowers(List<OtherPlayer> players) =>
      getText(_group('/RemoveSlave', players), timeout: _slow);

  /// With two or more followers, BluOS lets the rest carry on together.
  @override
  Future<void> leaveOwnGroup(List<OtherPlayer> followers) =>
      removeFollowers(followers.length > 1 ? [this] : followers);
}

// ---------------- Finding them ----------------

/// LSDP, Lenbrook's discovery protocol: like mDNS, but with broadcasts, which
/// get through on more home networks.
abstract final class Lsdp {
  static const port = 11430;

  /// 1 is a player, 3 an extra player in the same box (NAD CI580).
  static const _classes = [1, 3];

  /// A packet asking players to announce themselves; with [unicast] they
  /// answer only us.
  static List<int> query({required bool unicast}) => [
    6, ...ascii.encode('LSDP'), 1, //
    3 + 2 * _classes.length, unicast ? 0x52 : 0x51, _classes.length,
    for (final c in _classes) ...[c >> 8, c & 0xff],
  ];

  /// Addresses (`ip` or `ip:port`) of the players announced in [data].
  static Set<String> parse(List<int> data) {
    final found = <String>{};
    try {
      if (data.length < 6 ||
          ascii.decode(data.sublist(1, 5), allowInvalid: true) != 'LSDP') {
        return found;
      }
      for (var at = data[0]; at < data.length && data[at] > 0;) {
        final end = at + data[at];
        if (data[at + 1] == 0x41) found.addAll(_announce(data, at + 2));
        at = end;
      }
    } on RangeError {
      // Cut off or not LSDP after all: keep what was readable.
    }
    return found;
  }

  static Set<String> _announce(List<int> d, int at) {
    final found = <String>{};
    at += 1 + d[at]; // node id
    final size = d[at++];
    final ip = d.sublist(at, at + size).join('.');
    at += size;
    for (var records = d[at++]; records > 0; records--) {
      final type = d[at] << 8 | d[at + 1];
      at += 2;
      int? port;
      for (var txt = d[at++]; txt > 0; txt--) {
        final k = d.sublist(at + 1, at + 1 + d[at]);
        at += 1 + d[at];
        final v = d.sublist(at + 1, at + 1 + d[at]);
        at += 1 + d[at];
        if (utf8.decode(k, allowMalformed: true) == 'port') {
          port = int.tryParse(utf8.decode(v, allowMalformed: true));
        }
      }
      if (size == 4 && _classes.contains(type)) {
        found.add(BluosPlayer.addressOf(ip, port));
      }
    }
    return found;
  }

  /// Broadcasts a few queries and collects the answers.
  static Future<Set<String>> discover({
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final found = <String>{};
    RawDatagramSocket socket;
    try {
      // Announcements go to this port. Share it with other apps.
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: Platform.isLinux || Platform.isMacOS,
      );
    } on Object {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    }
    socket.broadcastEnabled = true;
    final sub = socket.listen((e) {
      if (e != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg != null) found.addAll(parse(dg.data));
    }, onError: (_) {});
    final targets = {'255.255.255.255'};
    try {
      for (final i in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final a in i.addresses) {
          // Assumes the usual home network of 254 addresses.
          targets.add('${a.address.split('.').take(3).join('.')}.255');
        }
      }
    } catch (_) {}
    for (var i = 0; i < 3; i++) {
      for (final t in targets) {
        for (final unicast in [true, false]) {
          try {
            socket.send(query(unicast: unicast), InternetAddress(t), port);
          } catch (_) {}
        }
      }
      await Future<void>.delayed(timeout ~/ 3);
    }
    await sub.cancel();
    socket.close();
    return found;
  }
}

/// The BluOS player at [address], or null when there is none.
Future<BluosPlayer?> probeBluos(String address, http.Client client) async {
  final [ip, ...rest] = address.split(':');
  final port = int.tryParse(rest.firstOrNull ?? '') ?? BluosPlayer.defaultPort;
  final xml = await probeText(
    Uri(scheme: 'http', host: ip, port: port, path: '/SyncStatus'),
    client,
  );
  if (xml == null) return null;
  try {
    final sync = BluosSync.parse(xml);
    if (sync == null) return null;
    return BluosPlayer(ip, sync.name, client, port: port, sync: sync);
  } catch (_) {
    return null;
  }
}
