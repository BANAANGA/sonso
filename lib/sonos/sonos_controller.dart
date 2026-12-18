import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../settings/room_presets.dart';
import '../share/phone_audio.dart';

import 'discovery.dart';
import 'models.dart';
import 'library.dart';
import 'music.dart';
import 'other_players.dart';
import 'radio.dart';
import 'speech.dart';
import 'sonos_api.dart';

/// App-wide Sonos state: finds speakers, polls their state, and sends commands.
class SonosController extends ChangeNotifier {
  SonosController({this.pollInterval = const Duration(seconds: 3)});

  final Duration pollInterval;

  final Set<String> _knownIps = {};

  /// Speakers of other brands (BluOS, MusicCast, SoundTouch), by their id.
  final Map<String, OtherPlayer> _others = {};
  final Map<String, PlayerStatus> _otherStatus = {};
  final Set<String> _notPlayers = {};
  http.Client httpClient = http.Client();

  /// How speakers are searched for; tests replace these.
  Future<Set<String>> Function() findSonos = discoverSonos;
  Future<Set<String>> Function() findRenderers = discoverRenderers;

  OtherPlayer? _playerOf(SonosGroup g) =>
      g.coordinator.brand == Brand.sonos ? null : _others[g.coordinatorUuid];

  /// Whether Sonos-only features (music sources, queue, grouping, sound
  /// settings) work for [g].
  bool isSonos(SonosGroup g) => g.coordinator.brand == Brand.sonos;

  bool canShuffle(SonosGroup g) => _playerOf(g)?.canShuffle ?? isSonos(g);

  /// Whether [g] has its own music menu (see [browse]) instead of the Sonos
  /// music sources.
  bool canBrowse(SonosGroup g) => _playerOf(g)?.canBrowse ?? false;

  static String _notSonos(SonosGroup g) =>
      'This only works on Sonos speakers, and ${g.coordinator.name} is not a '
      'Sonos.';
  List<SonosGroup> groups = [];

  /// Every physical device, hidden ones (sub, surrounds, stereo pair) included.
  List<SonosDevice> devices = [];

  /// Live state per group, keyed by coordinator uuid.
  final Map<String, GroupState> states = {};

  bool discovering = false;
  bool busy = false;
  String? error;

  Timer? _poller;
  bool _polling = false;

  /// Values the user just changed are not overwritten by polls for a moment,
  /// so sliders don't jump back while Sonos catches up.
  final Map<String, DateTime> _userTouched = {};
  static const _touchHold = Duration(seconds: 3);

  final Map<String, _Throttle> _throttles = {};

  List<SonosSpeaker> get allSpeakers {
    final list = [for (final g in groups) ...g.members];
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  GroupState stateOf(SonosGroup g) =>
      states.putIfAbsent(g.coordinatorUuid, GroupState.new);

  // ---------------- Lifecycle ----------------

  Future<void> start() async {
    await discover();
    _poller?.cancel();
    _poller = Timer.periodic(pollInterval, (_) => refresh());
  }

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _poller?.cancel();
    for (final t in _throttles.values) {
      t.cancel();
    }
    for (final p in _others.values) {
      p.close();
    }
    super.dispose();
  }

  Future<void> discover() async {
    discovering = true;
    error = null;
    _notPlayers.clear();
    notifyListeners();
    // Search for other brands at the same time, but never make Sonos speakers
    // wait for it.
    final renderers = _renderers();
    try {
      _knownIps.addAll(await findSonos());
      if (_knownIps.isNotEmpty) {
        await refresh();
        discovering = false;
        notifyListeners();
      }
      await _findOthers(await renderers);
      if (_knownIps.isEmpty && _others.isEmpty) {
        error = Platform.isWindows
            ? 'No speakers found on this network. Check that Windows '
                  'Firewall allows Sonso on private networks.'
            : 'No speakers found on this network.';
      }
      await refresh();
    } catch (e) {
      error = 'Discovery failed: $e';
    } finally {
      discovering = false;
      notifyListeners();
    }
  }

  Future<Set<String>> _renderers() async {
    try {
      return await findRenderers();
    } catch (_) {
      return {};
    }
  }

  /// Checks which of [ips] are speakers of another brand.
  Future<void> _findOthers(Set<String> ips) async {
    try {
      await Future.wait([
        for (final ip in ips)
          if (!_knownIps.contains(ip) &&
              !_notPlayers.contains(ip) &&
              !_others.values.any((p) => p.address == ip))
            _probe(ip),
      ]);
    } catch (_) {
      // Optional extra: never let it break finding Sonos speakers.
    }
  }

  Future<bool> _probe(String ip) async {
    final p = await probePlayer(ip, httpClient);
    if (p == null) {
      _notPlayers.add(ip);
      return false;
    }
    if (_disposed) {
      p.close();
      return false;
    }
    _others[p.id]?.close();
    _others[p.id] = p;
    p.listen(() => unawaited(_otherChanged(p)));
    return true;
  }

  /// Adds a speaker by IP address, for networks where discovery is blocked.
  Future<bool> addManualIp(String ip) async {
    if (await _probe(ip.trim())) {
      error = null;
      await refresh();
      return true;
    }
    try {
      final g = await SonosApi.getGroups(ip.trim());
      if (g.isEmpty) return false;
      _knownIps.add(ip.trim());
      error = null;
      await refresh();
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------------- Polling ----------------

  Future<void> refresh() async {
    if (_polling || (_knownIps.isEmpty && _others.isEmpty)) return;
    _polling = true;
    final others = Future.wait(_others.values.toList().map(_readOther));
    try {
      ({List<SonosGroup> groups, List<SonosDevice> devices})? fresh;
      for (final ip in _knownIps.toList()) {
        try {
          fresh = await SonosApi.getTopology(ip);
          break;
        } catch (_) {
          // Speaker unreachable (asleep, unplugged): try the next one.
        }
      }
      if (fresh == null && _others.isEmpty) {
        error = 'Lost contact with your speakers.';
        notifyListeners();
        return;
      }
      error = fresh == null && _knownIps.isNotEmpty
          ? 'Lost contact with your Sonos speakers.'
          : null;
      await others;
      groups = [...?fresh?.groups, ..._otherGroups()];
      devices = fresh?.devices ?? [];
      for (final g in groups) {
        if (isSonos(g)) _knownIps.addAll(g.members.map((m) => m.ip));
      }
      states.removeWhere(
        (uuid, _) => !groups.any((g) => g.coordinatorUuid == uuid),
      );
      await Future.wait(groups.map(_refreshGroup));
      notifyListeners();
    } finally {
      _polling = false;
    }
  }

  Future<void> _readOther(OtherPlayer p) async {
    try {
      _otherStatus[p.id] = await p.status();
    } catch (_) {
      // Asleep or unplugged: keep what we knew.
    }
  }

  /// A player of another brand told us about a change.
  Future<void> _otherChanged(OtherPlayer p) async {
    await _readOther(p);
    if (_disposed) return;
    groups = [...groups.where(isSonos), ..._otherGroups()];
    states.removeWhere(
      (uuid, _) => !groups.any((g) => g.coordinatorUuid == uuid),
    );
    for (final g in groups) {
      if (!isSonos(g)) _applyOther(g);
    }
    notifyListeners();
  }

  /// The other brands' speakers as groups: each leader with its followers.
  List<SonosGroup> _otherGroups() {
    final taken = <String>{};
    for (final p in _others.values) {
      if (taken.contains(p.id)) continue;
      taken.addAll(p.followers.where((f) => f != p.id));
    }
    return [
      for (final p in _others.values)
        if (!taken.contains(p.id))
          SonosGroup(
            id: p.id,
            coordinatorUuid: p.id,
            members: [
              p.speaker,
              for (final f in p.followers)
                if (f != p.id) ?_others[f]?.speaker,
            ],
          ),
    ];
  }

  void _applyOther(SonosGroup g) {
    final s = stateOf(g);
    final id = g.coordinatorUuid;
    final lead = _otherStatus[id];
    if (lead != null) {
      if (!_held('play:$id')) s.playState = lead.playState;
      s.track = lead.track;
      if (!_held('mode:$id')) {
        s.shuffle = lead.shuffle ?? false;
        s.repeat = lead.repeat ?? false;
      }
    }
    for (final m in g.members) {
      final st = _otherStatus[m.uuid];
      final vol = st?.volume;
      if (vol != null && !_held('vol:${m.uuid}') && !_held('gvol:$id')) {
        s.volumes[m.uuid] = vol;
      }
      final muted = st?.muted;
      if (muted != null && !_held('mute:${m.uuid}')) s.muted[m.uuid] = muted;
    }
    if (!_held('gvol:$id')) s.groupVolume = _average(g);
  }

  int _average(SonosGroup g) {
    final v = [for (final m in g.members) ?stateOf(g).volumes[m.uuid]];
    return v.isEmpty ? 0 : (v.reduce((a, b) => a + b) / v.length).round();
  }

  Future<void> _refreshGroup(SonosGroup g) async {
    if (!isSonos(g)) return _applyOther(g);
    final s = stateOf(g);
    final ip = g.coordinator.ip;
    try {
      final results = await Future.wait([
        SonosApi.getPlayState(ip),
        SonosApi.getTrack(ip),
        SonosApi.getGroupVolume(ip),
        SonosApi.getPlayMode(ip)
            .then<Object?>((m) => m)
            .catchError((_) => null),
      ]);
      final mode = results[3] as ({bool shuffle, bool repeat})?;
      if (mode != null && !_held('mode:${g.coordinatorUuid}')) {
        s.shuffle = mode.shuffle;
        s.repeat = mode.repeat;
      }
      if (!_held('play:${g.coordinatorUuid}')) {
        s.playState = results[0] as PlayState;
      }
      s.track = results[1] as TrackInfo?;
      if (!_held('gvol:${g.coordinatorUuid}')) {
        s.groupVolume = results[2] as int;
      }

      await Future.wait(
        g.members.map((m) async {
          final vm = await Future.wait([
            SonosApi.getVolume(m.ip),
            SonosApi.getMute(m.ip),
          ]);
          if (!_held('vol:${m.uuid}') && !_held('gvol:${g.coordinatorUuid}')) {
            s.volumes[m.uuid] = vm[0] as int;
          }
          if (!_held('mute:${m.uuid}')) s.muted[m.uuid] = vm[1] as bool;
        }),
      );
    } catch (_) {
      // One slow speaker shouldn't break the whole refresh.
    }
  }

  bool _held(String key) {
    final t = _userTouched[key];
    return t != null && DateTime.now().difference(t) < _touchHold;
  }

  void _touch(String key) => _userTouched[key] = DateTime.now();

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      error = 'Command failed: $e';
      notifyListeners();
    }
  }

  // ---------------- Playback ----------------

  Future<void> togglePlay(SonosGroup g) async {
    final s = stateOf(g);
    final playing =
        s.playState == PlayState.playing ||
        s.playState == PlayState.transitioning;
    s.playState = playing ? PlayState.paused : PlayState.playing;
    _touch('play:${g.coordinatorUuid}');
    notifyListeners();
    final other = _playerOf(g);
    await _run(
      () => other != null
          ? (playing ? other.pause() : other.play())
          : playing
          ? SonosApi.pause(g.coordinator.ip)
          : SonosApi.play(g.coordinator.ip),
    );
  }

  /// Jumps to [to] in the current track.
  Future<void> seek(SonosGroup g, Duration to) async {
    await _run(
      () => _playerOf(g)?.seek(to) ?? SonosApi.seek(g.coordinator.ip, to),
    );
    unawaited(refresh());
  }

  Future<void> setPlayMode(SonosGroup g, {bool? shuffle, bool? repeat}) async {
    if (!canShuffle(g)) return;
    final other = _playerOf(g);
    final s = stateOf(g);
    s.shuffle = shuffle ?? s.shuffle;
    s.repeat = repeat ?? s.repeat;
    _touch('mode:${g.coordinatorUuid}');
    notifyListeners();
    if (other != null) {
      await _run(() async {
        if (shuffle != null) await other.setShuffle(shuffle);
        if (repeat != null) await other.setRepeat(repeat);
      });
      return;
    }
    await _run(
      () => SonosApi.setPlayMode(
        g.coordinator.ip,
        shuffle: s.shuffle,
        repeat: s.repeat,
      ),
    );
  }

  Future<void> next(SonosGroup g) async {
    await _run(() => _playerOf(g)?.next() ?? SonosApi.next(g.coordinator.ip));
    unawaited(refresh());
  }

  Future<void> previous(SonosGroup g) async {
    await _run(
      () => _playerOf(g)?.previous() ?? SonosApi.previous(g.coordinator.ip),
    );
    unawaited(refresh());
  }

  // ---------------- Volume ----------------

  void setSpeakerVolume(SonosGroup g, SonosSpeaker sp, int volume) {
    stateOf(g).volumes[sp.uuid] = volume;
    _touch('vol:${sp.uuid}');
    notifyListeners();
    _throttle(
      'vol:${sp.uuid}',
      () => _run(
        () =>
            _others[sp.uuid]?.setVolume(volume) ??
            SonosApi.setVolume(sp.ip, volume),
      ),
    );
  }

  Future<void> beginGroupVolumeChange(SonosGroup g) async {
    if (isSonos(g)) {
      return _run(() => SonosApi.snapshotGroupVolume(g.coordinator.ip));
    }
    _balance.remove(g.coordinatorUuid);
  }

  /// Volumes of a non-Sonos group when its group volume started to move, so
  /// the balance between the speakers survives a trip to 0 or 100.
  final Map<String, Map<String, int>> _balance = {};

  void setGroupVolume(SonosGroup g, int volume) {
    final id = g.coordinatorUuid;
    final s = stateOf(g);
    if (!isSonos(g)) {
      if (!_held('gvol:$id')) _balance.remove(id);
      final before = _balance[id] ??= {
        for (final m in g.members) m.uuid: s.volumes[m.uuid] ?? s.groupVolume,
      };
      final from = (before.values.reduce((a, b) => a + b) / before.length)
          .round();
      for (final m in g.members) {
        final v = (before[m.uuid] ?? volume) + volume - from;
        setSpeakerVolume(g, m, v.clamp(0, 100));
      }
    }
    s.groupVolume = volume;
    _touch('gvol:$id');
    notifyListeners();
    if (!isSonos(g)) return;
    _throttle(
      'gvol:$id',
      () => _run(() => SonosApi.setGroupVolume(g.coordinator.ip, volume)),
    );
  }

  /// True when every speaker in the group is muted.
  bool groupMuted(SonosGroup g) {
    final s = stateOf(g);
    return g.members.every((m) => s.muted[m.uuid] ?? false);
  }

  /// Mutes the whole group, or unmutes it when it already is muted.
  Future<void> toggleMuteGroup(SonosGroup g) async {
    final mute = !groupMuted(g);
    final s = stateOf(g);
    for (final m in g.members) {
      s.muted[m.uuid] = mute;
      _touch('mute:${m.uuid}');
    }
    notifyListeners();
    await Future.wait([
      for (final m in g.members)
        _run(
          () => _others[m.uuid]?.setMute(mute) ?? SonosApi.setMute(m.ip, mute),
        ),
    ]);
  }

  /// Gives every speaker in the group the same volume: the average of what
  /// they have now.
  void syncVolumes(SonosGroup g) {
    if (g.members.length < 2) return;
    final s = stateOf(g);
    final vols = [for (final m in g.members) s.volumes[m.uuid] ?? 0];
    final avg = (vols.reduce((a, b) => a + b) / vols.length).round();
    for (final m in g.members) {
      setSpeakerVolume(g, m, avg);
    }
  }

  /// The room the user is looking at, set by the interfaces; used by the
  /// phone's volume buttons.
  String? focusUuid;

  SonosGroup? get focusGroup {
    if (groups.isEmpty) return null;
    for (final g in groups) {
      if (g.coordinatorUuid == focusUuid) return g;
    }
    return groups.firstWhere(
      (g) => stateOf(g).playState == PlayState.playing,
      orElse: () => groups.first,
    );
  }

  /// Turns the focused room up or down by [steps] (for the volume buttons).
  void nudgeVolume(int steps, {int stepSize = 3}) {
    final g = focusGroup;
    if (g == null) return;
    final s = stateOf(g);
    final single = g.members.length == 1;
    final now = single
        ? (s.volumes[g.coordinator.uuid] ?? s.groupVolume)
        : s.groupVolume;
    final next = (now + steps * stepSize).clamp(0, 100);
    if (single) {
      setSpeakerVolume(g, g.coordinator, next);
    } else {
      setGroupVolume(g, next);
    }
    // The group volume of a multi-room group is not a plain average, so ask
    // the speakers again soon.
  }

  Future<void> toggleMute(SonosGroup g, SonosSpeaker sp) async {
    final s = stateOf(g);
    final mute = !(s.muted[sp.uuid] ?? false);
    s.muted[sp.uuid] = mute;
    _touch('mute:${sp.uuid}');
    notifyListeners();
    await _run(
      () => _others[sp.uuid]?.setMute(mute) ?? SonosApi.setMute(sp.ip, mute),
    );
  }

  void _throttle(String key, Future<void> Function() send) =>
      _throttles.putIfAbsent(key, _Throttle.new).call(send);

  // ---------------- Sound (EQ) ----------------

  /// Sound settings per speaker uuid, loaded on demand by [loadEq].
  final Map<String, SpeakerEq> eq = {};

  /// IPs that share a room's sound settings: the speaker itself plus the
  /// hidden half of a stereo pair. Subs and surrounds have their own levels.
  List<String> _eqIps(SonosSpeaker sp) => [
    sp.ip,
    for (final d in devices)
      if (d.role == 'Stereo pair' && d.room == sp.name && d.ip != sp.ip) d.ip,
  ];

  Future<void> loadEq(Iterable<SonosSpeaker> speakers) async {
    await Future.wait(
      speakers.map((sp) async {
        try {
          eq[sp.uuid] = await SonosApi.getEq(sp.ip);
        } catch (_) {
          // Leave it out; the UI shows the speaker as unavailable.
        }
      }),
    );
    notifyListeners();
  }

  void setBass(SonosSpeaker sp, int bass) {
    eq[sp.uuid]?.bass = bass;
    notifyListeners();
    _throttle('bass:${sp.uuid}', () async {
      for (final ip in _eqIps(sp)) {
        await _run(() => SonosApi.setBass(ip, bass));
      }
    });
  }

  void setTreble(SonosSpeaker sp, int treble) {
    eq[sp.uuid]?.treble = treble;
    notifyListeners();
    _throttle('treble:${sp.uuid}', () async {
      for (final ip in _eqIps(sp)) {
        await _run(() => SonosApi.setTreble(ip, treble));
      }
    });
  }

  void setLoudness(SonosSpeaker sp, bool on) {
    eq[sp.uuid]?.loudness = on;
    notifyListeners();
    _throttle('loud:${sp.uuid}', () async {
      for (final ip in _eqIps(sp)) {
        await _run(() => SonosApi.setLoudness(ip, on));
      }
    });
  }

  /// Group versions: apply the same value to every speaker in the group.
  void setGroupBass(SonosGroup g, int bass) {
    for (final m in g.members) {
      setBass(m, bass);
    }
  }

  void setGroupTreble(SonosGroup g, int treble) {
    for (final m in g.members) {
      setTreble(m, treble);
    }
  }

  void setGroupLoudness(SonosGroup g, bool on) {
    for (final m in g.members) {
      setLoudness(m, on);
    }
  }

  void resetEq(Iterable<SonosSpeaker> speakers) {
    final d = SpeakerEq.defaults;
    for (final sp in speakers) {
      setBass(sp, d.bass);
      setTreble(sp, d.treble);
      setLoudness(sp, d.loudness);
    }
  }

  // ---------------- Sleep timer & crossfade ----------------

  /// When each group's sleep timer stops the music, by coordinator uuid.
  /// Missing: not loaded yet; null: the timer is off. Loaded by
  /// [loadPlayback].
  final Map<String, DateTime?> sleepEnds = {};

  /// Crossfade per group, by coordinator uuid; loaded by [loadPlayback].
  final Map<String, bool> crossfade = {};

  /// Time left before [g] stops, or null when no sleep timer runs.
  Duration? sleepLeft(SonosGroup g) {
    final end = sleepEnds[g.coordinatorUuid];
    if (end == null) return null;
    final left = end.difference(DateTime.now());
    return left.isNegative ? null : left;
  }

  /// Reads the sleep timer and crossfade of [g] from its speakers.
  Future<void> loadPlayback(SonosGroup g) async {
    if (!isSonos(g)) return;
    final ip = g.coordinator.ip;
    final id = g.coordinatorUuid;
    try {
      final r = await Future.wait<Object?>([
        SonosApi.getSleepTimer(ip),
        SonosApi.getCrossfade(ip),
      ]);
      final left = r[0] as Duration?;
      sleepEnds[id] = left == null ? null : DateTime.now().add(left);
      crossfade[id] = r[1] as bool;
      notifyListeners();
    } catch (_) {
      // Leave the controls as they are; the speaker may be asleep.
    }
  }

  /// Stops [g] after [after], or switches the timer off when null.
  Future<void> setSleepTimer(SonosGroup g, Duration? after) async {
    if (!isSonos(g)) return;
    sleepEnds[g.coordinatorUuid] = after == null
        ? null
        : DateTime.now().add(after);
    notifyListeners();
    await _run(() => SonosApi.setSleepTimer(g.coordinator.ip, after));
  }

  Future<void> setCrossfade(SonosGroup g, bool on) async {
    if (!isSonos(g)) return;
    crossfade[g.coordinatorUuid] = on;
    notifyListeners();
    await _run(() => SonosApi.setCrossfade(g.coordinator.ip, on));
  }

  // ---------------- Home theater, sub & device switches ----------------

  /// Per speaker uuid, loaded on demand by [loadExtras].
  final Map<String, RoomExtras> extras = {};

  /// Physical devices that belong to a room: the speaker itself, the hidden
  /// half of a stereo pair, and home theater satellites.
  List<SonosDevice> roomDevices(SonosSpeaker sp) {
    final list = devices.where((d) => d.room == sp.name).toList();
    if (!list.any((d) => d.uuid == sp.uuid)) {
      list.insert(
        0,
        SonosDevice(uuid: sp.uuid, room: sp.name, ip: sp.ip, role: 'Room'),
      );
    }
    return list;
  }

  Future<void> loadExtras(Iterable<SonosSpeaker> speakers) async {
    await Future.wait(speakers.map(_loadRoomExtras));
    notifyListeners();
  }

  Future<void> _loadRoomExtras(SonosSpeaker sp) async {
    final x = RoomExtras();
    // Soundbars answer NightMode; other speakers reject it.
    try {
      final r = await Future.wait([
        SonosApi.getEqValue(sp.ip, 'NightMode'),
        SonosApi.getEqValue(sp.ip, 'DialogLevel'),
        SonosApi.getEqValue(sp.ip, 'AudioDelay'),
      ]);
      x.homeTheater = HomeTheaterSettings(
        nightMode: r[0] == 1,
        speechEnhance: r[1] > 0,
        audioDelay: r[2],
      );
    } catch (_) {}
    if (roomDevices(sp).any((d) => d.role == 'Sub')) {
      try {
        final r = await Future.wait([
          SonosApi.getEqValue(sp.ip, 'SubEnable'),
          SonosApi.getEqValue(sp.ip, 'SubGain'),
        ]);
        x.sub = SubSettings(enabled: r[0] == 1, level: r[1]);
      } catch (_) {}
    }
    for (final d in roomDevices(sp)) {
      try {
        final r = await Future.wait([
          SonosApi.getStatusLight(d.ip),
          SonosApi.getButtonsLocked(d.ip),
        ]);
        x.devices.add(
          DeviceSwitches(device: d, statusLight: r[0], buttonsLocked: r[1]),
        );
      } catch (_) {}
    }
    extras[sp.uuid] = x;
  }

  void _eqSetting(SonosSpeaker sp, String type, int value) =>
      _throttle('eq:$type:${sp.uuid}', () async {
        await _run(() => SonosApi.setEqValue(sp.ip, type, value));
      });

  void setNightMode(SonosSpeaker sp, bool on) {
    extras[sp.uuid]?.homeTheater?.nightMode = on;
    notifyListeners();
    _eqSetting(sp, 'NightMode', on ? 1 : 0);
  }

  void setSpeechEnhance(SonosSpeaker sp, bool on) {
    extras[sp.uuid]?.homeTheater?.speechEnhance = on;
    notifyListeners();
    _eqSetting(sp, 'DialogLevel', on ? 1 : 0);
  }

  void setAudioDelay(SonosSpeaker sp, int delay) {
    extras[sp.uuid]?.homeTheater?.audioDelay = delay;
    notifyListeners();
    _eqSetting(sp, 'AudioDelay', delay.clamp(0, 5));
  }

  void setSubEnabled(SonosSpeaker sp, bool on) {
    extras[sp.uuid]?.sub?.enabled = on;
    notifyListeners();
    _eqSetting(sp, 'SubEnable', on ? 1 : 0);
  }

  void setSubLevel(SonosSpeaker sp, int level) {
    extras[sp.uuid]?.sub?.level = level;
    notifyListeners();
    _eqSetting(sp, 'SubGain', level.clamp(-15, 15));
  }

  void setStatusLight(DeviceSwitches d, bool on) {
    d.statusLight = on;
    notifyListeners();
    _throttle(
      'led:${d.device.uuid}',
      () => _run(() => SonosApi.setStatusLight(d.device.ip, on)),
    );
  }

  void setButtonsLocked(DeviceSwitches d, bool locked) {
    d.buttonsLocked = locked;
    notifyListeners();
    _throttle(
      'lock:${d.device.uuid}',
      () => _run(() => SonosApi.setButtonsLocked(d.device.ip, locked)),
    );
  }

  Future<void> switchToTv(SonosSpeaker sp) async {
    await _run(() => SonosApi.switchToTv(sp.ip, sp.uuid));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await refresh();
  }

  // ---------------- Music: favorites & Spotify ----------------

  List<SonosFavorite> favorites = [];

  /// Whether the "paste a Spotify link" field is shown. Off by default.
  bool _showLinkPaste = false;
  bool get showLinkPaste => _showLinkPaste;
  set showLinkPaste(bool v) {
    if (v == _showLinkPaste) return;
    _showLinkPaste = v;
    notifyListeners();
  }

  /// Whether Sonos Favorites are shown. Off by default; see Settings.
  bool _showFavorites = false;
  bool get showFavorites => _showFavorites;
  set showFavorites(bool v) {
    if (v == _showFavorites) return;
    _showFavorites = v;
    if (v) {
      loadFavorites();
    } else {
      favorites = [];
      notifyListeners();
    }
  }

  Future<void> loadFavorites() async {
    if (!_showFavorites || groups.isEmpty) return;
    try {
      favorites = await SonosMusic.getFavorites(groups.first.coordinator.ip);
    } catch (e) {
      error = 'Could not load Sonos Favorites: $e';
    }
    notifyListeners();
  }

  /// Plays a favorite on [g]. Returns false (and sets [error]) on failure.
  Future<bool> playFavorite(
    SonosGroup g,
    SonosFavorite fav, {
    bool shuffle = false,
  }) => _playMusic(
    g,
    () => SonosMusic.playFavorite(
      g.coordinator.ip,
      g.coordinatorUuid,
      fav,
      shuffle: shuffle,
    ),
  );

  /// Plays a playlist, album or song from the speakers' library.
  Future<bool> playLibraryItem(
    SonosGroup g,
    LibraryItem item, {
    bool shuffle = false,
  }) => _playMusic(
    g,
    () => SonosMusic.playLibraryItem(
      g.coordinator.ip,
      g.coordinatorUuid,
      item,
      shuffle: shuffle,
    ),
  );

  /// Plays an internet radio station.
  Future<bool> playRadio(SonosGroup g, RadioStation station) =>
      _playMusic(g, () => SonosRadio.play(g.coordinator.ip, station));

  /// Speaks [text] on [g], then resumes what was playing. Returns an error
  /// message, or null when it worked.
  Future<String?> say(SonosGroup g, String text, {String lang = 'en'}) async {
    if (!isSonos(g)) return _notSonos(g);
    try {
      await const SpeechAnnouncer().announce(
        g.coordinator.ip,
        text,
        lang: lang,
      );
      return null;
    } catch (e) {
      return '$e';
    }
  }

  /// The queue of [g]; empty on failure.
  Future<List<TrackInfo>> loadQueue(SonosGroup g) async {
    try {
      final other = _playerOf(g);
      if (other != null) return await other.queue();
      return await SonosMusic.getQueue(g.coordinator.ip);
    } catch (_) {
      return const [];
    }
  }

  /// Jumps to track [index] (0-based) of the queue of [g].
  Future<bool> playQueueItem(SonosGroup g, int index) {
    final other = _playerOf(g);
    if (other != null) return _start(g, () => other.playQueueItem(index));
    return _playMusic(
      g,
      () =>
          SonosMusic.playQueueTrack(g.coordinator.ip, g.coordinatorUuid, index),
    );
  }

  // ---------------- The music menu of other brands ----------------

  /// Opens [key] in the player's own music menu, or the top of it.
  Future<PlayerMusicPage> browse(SonosGroup g, [String? key]) =>
      _playerOf(g)?.browse(key) ??
      Future.value(const PlayerMusicPage(items: []));

  Future<PlayerMusicPage> searchMenu(SonosGroup g, String key, String words) =>
      _playerOf(g)?.search(key, words) ??
      Future.value(const PlayerMusicPage(items: []));

  /// Runs what a menu item offers, such as playing it.
  Future<bool> startMenuItem(SonosGroup g, String action) async {
    final other = _playerOf(g);
    return other != null && await _start(g, () => other.start(action));
  }

  /// The bass of one speaker of another brand; null when it has no setting.
  Future<BassRange?> otherBass(SonosSpeaker sp) async {
    try {
      return await _others[sp.uuid]?.bass();
    } catch (_) {
      return null;
    }
  }

  void setOtherBass(SonosSpeaker sp, int value) => _throttle(
    'bass:${sp.uuid}',
    () => _run(() async => _others[sp.uuid]?.setBass(value)),
  );

  /// Plays a Spotify playlist or album on [g] through the Spotify account
  /// linked in the Sonos app.
  Future<bool> playSpotify(
    SonosGroup g,
    SpotifyRef ref, {
    bool shuffle = false,
  }) => _playMusic(
    g,
    () => SonosMusic.playSpotify(
      g.coordinator.ip,
      g.coordinatorUuid,
      ref,
      shuffle: shuffle,
    ),
  );

  Future<bool> _playMusic(SonosGroup g, Future<void> Function() play) async {
    if (!isSonos(g)) {
      error = canBrowse(g)
          ? '${_notSonos(g)} Pick something from its own music menu.'
          : _notSonos(g);
      notifyListeners();
      return false;
    }
    return _start(g, play);
  }

  Future<bool> _start(SonosGroup g, Future<void> Function() play) async {
    try {
      await play();
      final s = stateOf(g);
      s.playState = PlayState.playing;
      _touch('play:${g.coordinatorUuid}');
      notifyListeners();
      unawaited(
        Future<void>.delayed(const Duration(seconds: 1)).then((_) => refresh()),
      );
      return true;
    } catch (e) {
      error = 'Could not start playback: $e';
      notifyListeners();
      return false;
    }
  }

  // ---------------- This phone's sound ----------------

  /// Android: plays the phone's own sound on a speaker; main starts it.
  final PhoneAudio phoneAudio = PhoneAudio();

  /// Plays this phone's sound on [g]. Returns an error message, or null when
  /// it plays.
  Future<String?> playPhone(SonosGroup g) async {
    if (!isSonos(g)) return _notSonos(g);
    final phone = phoneAudio;
    try {
      if (phone.on) await stopPhone();
      final url = await phone.start(
        speakerIp: g.coordinator.ip,
        room: g.label,
        coordinatorUuid: g.coordinatorUuid,
      );
      final ok = await _start(
        g,
        () => SonosApi.playStream(g.coordinator.ip, url, 'This phone'),
      );
      if (!ok) {
        await phone.stop();
        return error;
      }
      return null;
    } on PhoneAudioError catch (e) {
      return e.message;
    }
  }

  /// Stops playing the phone's sound, and the speaker that played it.
  Future<void> stopPhone() async {
    final phone = phoneAudio;
    final lead = phone.coordinatorUuid;
    await phone.stop();
    final g = groups.where((g) => g.coordinatorUuid == lead).firstOrNull;
    if (g == null) return;
    stateOf(g).playState = PlayState.stopped;
    notifyListeners();
    try {
      await SonosApi.stop(g.coordinator.ip);
    } catch (_) {}
  }

  // ---------------- Room presets ----------------

  /// Saved room presets; main loads them from the device.
  final RoomPresets presets = RoomPresets();

  /// A preset of [members] at the volumes they have now in [g].
  RoomPreset presetOf(String name, SonosGroup g, Iterable<String> members) {
    final byUuid = {for (final s in allSpeakers) s.uuid: s};
    final volumes = {for (final x in groups) ...stateOf(x).volumes};
    final order = [
      g.coordinatorUuid,
      for (final u in members)
        if (u != g.coordinatorUuid) u,
    ];
    return RoomPreset(
      name: name,
      rooms: [
        for (final u in order)
          if (byUuid[u] case final sp? when members.contains(u))
            PresetRoom(uuid: u, name: sp.name, volume: volumes[u]),
      ],
    );
  }

  /// Groups the rooms of [p] and sets their volumes. Rooms that are offline
  /// are skipped. Returns false (and sets [error]) when none are here.
  Future<bool> applyPreset(RoomPreset p) async {
    final byUuid = {for (final s in allSpeakers) s.uuid: s};
    final here = [
      for (final r in p.rooms)
        if (byUuid.containsKey(r.uuid)) r,
    ];
    if (here.isEmpty) {
      error = 'None of the rooms of ${p.name} are on this network.';
      notifyListeners();
      return false;
    }
    final uuids = here.map((r) => r.uuid).toSet();

    // Lead with a group that already plays, so the music carries on.
    SonosGroup? lead() {
      final mine = [
        for (final g in groups)
          if (uuids.contains(g.coordinatorUuid)) g,
      ];
      if (mine.isEmpty) return null;
      return mine
              .where((g) => stateOf(g).playState == PlayState.playing)
              .firstOrNull ??
          mine.where((g) => g.coordinatorUuid == here.first.uuid).firstOrNull ??
          mine.first;
    }

    var g = lead();
    if (g == null) {
      await leaveGroup(byUuid[here.first.uuid]!);
      g = lead();
      if (g == null) return false;
    }
    if (!g.members.map((m) => m.uuid).toSet().containsAll(uuids) ||
        g.members.length != uuids.length) {
      await setGroupMembers(g, uuids);
    }
    final id = g.coordinatorUuid;
    final now = groups.where((x) => x.coordinatorUuid == id).firstOrNull ?? g;
    for (final r in here) {
      final v = r.volume;
      if (v == null) continue;
      final sp =
          now.members.where((m) => m.uuid == r.uuid).firstOrNull ??
          byUuid[r.uuid]!;
      setSpeakerVolume(now, sp, v);
    }
    return true;
  }

  // ---------------- Grouping ----------------

  /// Makes [memberUuids] exactly the speakers in [group]. The group's
  /// coordinator always stays. Speakers removed from the group play alone.
  Future<void> setGroupMembers(
    SonosGroup group,
    Set<String> memberUuids,
  ) async {
    if (!isSonos(group)) return _setOtherMembers(group, memberUuids);
    busy = true;
    notifyListeners();
    final coordinator = group.coordinatorUuid;
    final current = group.members.map((m) => m.uuid).toSet();
    final byUuid = {
      for (final s in allSpeakers)
        if (s.brand == Brand.sonos) s.uuid: s,
    };
    try {
      for (final uuid in current.difference(memberUuids)) {
        if (uuid == coordinator) continue;
        await SonosApi.leave(byUuid[uuid]!.ip);
      }
      for (final uuid in memberUuids.difference(current)) {
        final sp = byUuid[uuid];
        if (sp != null) await SonosApi.join(sp.ip, coordinator);
      }
    } catch (e) {
      error = 'Regrouping failed: $e';
    } finally {
      busy = false;
      // Give Sonos a moment to settle the new topology.
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await refresh();
    }
  }

  Future<void> _setOtherMembers(SonosGroup group, Set<String> wanted) async {
    final lead = _playerOf(group);
    if (lead == null) return;
    final current = group.members.map((m) => m.uuid).toSet();
    List<OtherPlayer> players(Set<String> ids) => [
      for (final id in ids)
        if (id != lead.id && _others[id]?.brand == lead.brand) _others[id]!,
    ];
    final leaving = players(current.difference(wanted));
    final joining = players(wanted.difference(current));
    if (!lead.canGroup) {
      error = 'Sonso cannot group ${lead.brand.label} speakers.';
      notifyListeners();
      return;
    }
    await _regroupOthers([lead, ...leaving, ...joining], () async {
      if (leaving.isNotEmpty) await lead.removeFollowers(leaving);
      for (final p in joining) {
        await _detach(p);
      }
      if (joining.isNotEmpty) await lead.addFollowers(joining);
    });
  }

  /// Takes [p] out of whatever group it is in.
  Future<void> _detach(OtherPlayer p) async {
    final g = groups
        .where((g) => g.members.any((m) => m.uuid == p.id))
        .firstOrNull;
    final lead = _others[g?.coordinatorUuid];
    if (g == null || lead == null || g.members.length < 2) return;
    if (lead != p) return lead.removeFollowers([p]);
    await p.leaveOwnGroup([
      for (final m in g.members)
        if (m.uuid != p.id) ?_others[m.uuid],
    ]);
  }

  Future<void> _regroupOthers(
    List<OtherPlayer> involved,
    Future<void> Function() change,
  ) async {
    busy = true;
    notifyListeners();
    String? failed;
    try {
      await change();
    } catch (e) {
      failed = 'Regrouping failed: $e';
    }
    busy = false;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    for (final p in involved) {
      p.reload();
    }
    await refresh();
    if (failed != null) {
      error = failed;
      notifyListeners();
    }
  }

  /// Takes one speaker out of its group so it plays on its own. Works for
  /// the group's coordinator too; the others carry on without it.
  Future<void> leaveGroup(SonosSpeaker sp) async {
    final other = _others[sp.uuid];
    if (other != null) {
      final g = groups.firstWhere(
        (g) => g.members.any((m) => m.uuid == sp.uuid),
      );
      return _regroupOthers([
        for (final m in g.members) ?_others[m.uuid],
      ], () => _detach(other));
    }
    busy = true;
    notifyListeners();
    try {
      await SonosApi.leave(sp.ip);
    } catch (e) {
      error = 'Ungrouping failed: $e';
    } finally {
      busy = false;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await refresh();
    }
  }

  /// Rooms by brand, for brands with at least two speakers that can play
  /// together. Speakers of different brands can't.
  Iterable<List<SonosGroup>> get _groupable sync* {
    for (final brand in Brand.values) {
      final own = [
        for (final g in groups)
          if (g.coordinator.brand == brand &&
              (isSonos(g) || (_playerOf(g)?.canGroup ?? false)))
            g,
      ];
      if (own.expand((g) => g.members).length > 1) yield own;
    }
  }

  /// True when every speaker that can be grouped is: one group per brand.
  bool get allGrouped =>
      canGroupAll && _groupable.every((own) => own.length == 1);

  /// Whether there is anything to group or ungroup.
  bool get canGroupAll => _groupable.isNotEmpty;

  /// Puts every Sonos speaker in one group, led by the group that is
  /// playing (or the first), and the same for other brands. When they
  /// already are, splits them again.
  Future<void> toggleGroupAll() async {
    if (allGrouped) return ungroupAll();
    for (final own in _groupable.toList()) {
      if (own.length == 1) continue;
      final lead = own.firstWhere(
        (g) => stateOf(g).playState == PlayState.playing,
        orElse: () => own.first,
      );
      await setGroupMembers(lead, {
        for (final g in own)
          for (final m in g.members) m.uuid,
      });
    }
  }

  /// Splits every group so each speaker plays on its own.
  Future<void> ungroupAll() async {
    busy = true;
    notifyListeners();
    try {
      for (final g in groups) {
        final followers = [
          for (final m in g.members)
            if (m.uuid != g.coordinatorUuid) m,
        ];
        if (followers.isEmpty) continue;
        final lead = _playerOf(g);
        if (lead != null) {
          await lead.removeFollowers([
            for (final m in followers) ?_others[m.uuid],
          ]);
          continue;
        }
        for (final m in followers) {
          await SonosApi.leave(m.ip);
        }
      }
    } catch (e) {
      error = 'Ungrouping failed: $e';
    } finally {
      busy = false;
      await Future<void>.delayed(
        Duration(milliseconds: _others.isEmpty ? 600 : 1200),
      );
      for (final p in _others.values) {
        p.reload();
      }
      await refresh();
    }
  }
}

/// Sends at most one request at a time per key, and always sends the latest
/// value last, so a dragged slider doesn't flood the speaker.
class _Throttle {
  Future<void> Function()? _pending;
  bool _running = false;

  void call(Future<void> Function() send) {
    _pending = send;
    if (!_running) _drain();
  }

  Future<void> _drain() async {
    _running = true;
    while (_pending != null) {
      final send = _pending!;
      _pending = null;
      await send();
    }
    _running = false;
  }

  void cancel() => _pending = null;
}
