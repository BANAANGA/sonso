import 'package:xml/xml.dart';

import 'models.dart';
import 'soap.dart';

/// Thin, stateless wrappers around the Sonos UPnP actions this app uses.
class SonosApi {
  const SonosApi._();

  // ---------------- Topology ----------------

  /// Reads the current groups from any speaker. Hidden members (the second
  /// speaker of a stereo pair, subs, surrounds) are left out.
  static Future<List<SonosGroup>> getGroups(String anyIp) async =>
      (await getTopology(anyIp)).groups;

  /// Groups plus every physical device, hidden ones included.
  static Future<({List<SonosGroup> groups, List<SonosDevice> devices})>
  getTopology(String anyIp) async {
    final out = await soapCall(
      anyIp,
      SonosService.zoneGroupTopology,
      'GetZoneGroupState',
    );
    final xml = out['ZoneGroupState'] ?? '';
    return (groups: parseZoneGroupState(xml), devices: parseDevices(xml));
  }

  /// Every physical device: room speakers, the hidden half of stereo pairs,
  /// and home-theater satellites (sub, surrounds).
  static List<SonosDevice> parseDevices(String xml) {
    if (xml.trim().isEmpty) return [];
    final doc = XmlDocument.parse(xml);
    final devices = <SonosDevice>[];
    final seen = <String>{};
    for (final m in doc.findAllElements('ZoneGroupMember')) {
      // "RINCON_A:LF,RF;RINCON_S:SW" -> which satellite plays which channel.
      final channels = <String, String>{
        for (final part in (m.getAttribute('HTSatChanMapSet') ?? '').split(';'))
          if (part.contains(':'))
            part.split(':').first: part.split(':').sublist(1).join(':'),
      };
      void add(XmlElement e, String role) {
        final uuid = e.getAttribute('UUID') ?? '';
        final ip = Uri.tryParse(e.getAttribute('Location') ?? '')?.host ?? '';
        if (uuid.isEmpty || ip.isEmpty || !seen.add(uuid)) return;
        devices.add(
          SonosDevice(
            uuid: uuid,
            room: m.getAttribute('ZoneName') ?? 'Unknown',
            ip: ip,
            role: role,
          ),
        );
      }

      add(m, m.getAttribute('Invisible') == '1' ? 'Stereo pair' : 'Room');
      for (final s in m.findElements('Satellite')) {
        final ch = channels[s.getAttribute('UUID')] ?? '';
        add(
          s,
          ch.contains('SW')
              ? 'Sub'
              : (ch.contains('LR') || ch.contains('RR'))
              ? 'Surround'
              : 'Home theater',
        );
      }
    }
    devices.sort((a, b) {
      final r = a.room.toLowerCase().compareTo(b.room.toLowerCase());
      return r != 0 ? r : a.role.compareTo(b.role);
    });
    return devices;
  }

  static List<SonosGroup> parseZoneGroupState(String xml) {
    if (xml.trim().isEmpty) return [];
    final doc = XmlDocument.parse(xml);
    final groups = <SonosGroup>[];
    for (final g in doc.findAllElements('ZoneGroup')) {
      final coordinator = g.getAttribute('Coordinator') ?? '';
      final members = <SonosSpeaker>[];
      for (final m in g.findElements('ZoneGroupMember')) {
        if (m.getAttribute('Invisible') == '1') continue;
        final location = m.getAttribute('Location') ?? '';
        final ip = Uri.tryParse(location)?.host ?? '';
        if (ip.isEmpty) continue;
        members.add(
          SonosSpeaker(
            uuid: m.getAttribute('UUID') ?? '',
            name: m.getAttribute('ZoneName') ?? 'Unknown',
            ip: ip,
          ),
        );
      }
      if (members.isEmpty) continue;
      // Coordinator first, then alphabetical.
      members.sort((a, b) {
        if (a.uuid == coordinator) return -1;
        if (b.uuid == coordinator) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      groups.add(
        SonosGroup(
          id: g.getAttribute('ID') ?? coordinator,
          coordinatorUuid: coordinator,
          members: members,
        ),
      );
    }
    groups.sort(
      (a, b) => a.coordinator.name.toLowerCase().compareTo(
        b.coordinator.name.toLowerCase(),
      ),
    );
    return groups;
  }

  // ---------------- Grouping ----------------

  /// Makes [speakerIp] join the group led by [coordinatorUuid].
  static Future<void> join(String speakerIp, String coordinatorUuid) =>
      soapCall(speakerIp, SonosService.avTransport, 'SetAVTransportURI', {
        'InstanceID': 0,
        'CurrentURI': 'x-rincon:$coordinatorUuid',
        'CurrentURIMetaData': '',
      });

  /// Takes [speakerIp] out of its group so it plays on its own.
  static Future<void> leave(String speakerIp) => soapCall(
    speakerIp,
    SonosService.avTransport,
    'BecomeCoordinatorOfStandaloneGroup',
    {'InstanceID': 0},
  );

  // ---------------- Transport (send to the group coordinator) ----------------

  static Future<void> play(String ip) => soapCall(
    ip,
    SonosService.avTransport,
    'Play',
    {'InstanceID': 0, 'Speed': 1},
  );
  static Future<void> pause(String ip) =>
      soapCall(ip, SonosService.avTransport, 'Pause', {'InstanceID': 0});
  static Future<void> next(String ip) =>
      soapCall(ip, SonosService.avTransport, 'Next', {'InstanceID': 0});
  static Future<void> previous(String ip) =>
      soapCall(ip, SonosService.avTransport, 'Previous', {'InstanceID': 0});

  static Future<PlayState> getPlayState(String ip) async {
    final out = await soapCall(
      ip,
      SonosService.avTransport,
      'GetTransportInfo',
      {'InstanceID': 0},
    );
    return switch (out['CurrentTransportState']) {
      'PLAYING' => PlayState.playing,
      'TRANSITIONING' => PlayState.transitioning,
      'PAUSED_PLAYBACK' => PlayState.paused,
      _ => PlayState.stopped,
    };
  }

  static Future<TrackInfo?> getTrack(String ip) async {
    final out = await soapCall(
      ip,
      SonosService.avTransport,
      'GetPositionInfo',
      {'InstanceID': 0},
    );
    final t = parseTrack(out['TrackURI'] ?? '', out['TrackMetaData'] ?? '', ip);
    if (t == null || t.kind != TrackKind.music) return t;
    final n = int.tryParse(out['Track'] ?? '');
    return t.withTiming(
      queueNumber: n != null && n >= 1 ? n : null,
      position: parseClock(out['RelTime']),
      duration: parseClock(out['TrackDuration']),
    );
  }

  /// "0:03:41" to a duration; null for "NOT_IMPLEMENTED" or nothing.
  static Duration? parseClock(String? s) {
    final m = RegExp(r'^(\d+):(\d\d):(\d\d)').firstMatch(s ?? '');
    if (m == null) return null;
    return Duration(
      hours: int.parse(m[1]!),
      minutes: int.parse(m[2]!),
      seconds: int.parse(m[3]!),
    );
  }

  static String clock(Duration d) =>
      '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  static Future<void> seek(String ip, Duration to) => soapCall(
    ip,
    SonosService.avTransport,
    'Seek',
    {'InstanceID': 0, 'Unit': 'REL_TIME', 'Target': clock(to)},
  );

  /// (shuffle, repeat-all) from the transport's play mode.
  static Future<({bool shuffle, bool repeat})> getPlayMode(String ip) async {
    final out = await soapCall(
      ip,
      SonosService.avTransport,
      'GetTransportSettings',
      {'InstanceID': 0},
    );
    return playModeFlags(out['PlayMode'] ?? 'NORMAL');
  }

  static ({bool shuffle, bool repeat}) playModeFlags(String mode) => (
    shuffle: mode.startsWith('SHUFFLE'),
    repeat: mode == 'REPEAT_ALL' || mode == 'SHUFFLE',
  );

  static String playModeName({required bool shuffle, required bool repeat}) =>
      shuffle
      ? (repeat ? 'SHUFFLE' : 'SHUFFLE_NOREPEAT')
      : (repeat ? 'REPEAT_ALL' : 'NORMAL');

  static Future<void> setPlayMode(
    String ip, {
    required bool shuffle,
    required bool repeat,
  }) => soapCall(ip, SonosService.avTransport, 'SetPlayMode', {
    'InstanceID': 0,
    'NewPlayMode': playModeName(shuffle: shuffle, repeat: repeat),
  });

  // ---------------- Live streams ----------------

  /// The speaker plays [url], a live WAV stream such as this phone's sound.
  static Future<void> playStream(String ip, String url, String title) async {
    await soapCall(ip, SonosService.avTransport, 'SetAVTransportURI', {
      'InstanceID': 0,
      'CurrentURI': url,
      'CurrentURIMetaData': streamMetadata(url, title),
    });
    await play(ip);
  }

  static String streamMetadata(String url, String title) =>
      '<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
      'xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" '
      'xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">'
      '<item id="sonso-phone" parentID="0" restricted="true">'
      '<dc:title>${xmlEscape(title)}</dc:title>'
      '<upnp:class>object.item.audioItem.audioBroadcast</upnp:class>'
      '<res protocolInfo="http-get:*:audio/wav:*">${xmlEscape(url)}</res>'
      '</item></DIDL-Lite>';

  static Future<void> stop(String ip) =>
      soapCall(ip, SonosService.avTransport, 'Stop', {'InstanceID': 0});

  // ---------------- Sleep timer & crossfade (send to the coordinator) -------

  /// Time left on the sleep timer; null when it is off.
  static Future<Duration?> getSleepTimer(String ip) async {
    final out = await soapCall(
      ip,
      SonosService.avTransport,
      'GetRemainingSleepTimerDuration',
      {'InstanceID': 0},
    );
    final left = parseClock(out['RemainingSleepTimerDuration']);
    return left == null || left == Duration.zero ? null : left;
  }

  /// Stops playback after [after]; null switches the timer off. The speaker
  /// keeps the timer, so it runs on with Sonso closed.
  static Future<void> setSleepTimer(String ip, Duration? after) =>
      soapCall(ip, SonosService.avTransport, 'ConfigureSleepTimer', {
        'InstanceID': 0,
        'NewSleepTimerDuration': after == null ? '' : sleepClock(after),
      });

  /// "01:30:00": Sonos wants two digits for the hours here.
  static String sleepClock(Duration d) =>
      '${d.inHours.clamp(0, 23).toString().padLeft(2, '0')}:'
      '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
      '${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  static Future<bool> getCrossfade(String ip) async {
    final out = await soapCall(
      ip,
      SonosService.avTransport,
      'GetCrossfadeMode',
      {'InstanceID': 0},
    );
    return out['CrossfadeMode'] == '1';
  }

  static Future<void> setCrossfade(String ip, bool on) => soapCall(
    ip,
    SonosService.avTransport,
    'SetCrossfadeMode',
    {'InstanceID': 0, 'CrossfadeMode': on ? 1 : 0},
  );

  /// TV and line-in report no track details, only their address.
  static TrackInfo? parseTrack(String uri, String didl, String ip) {
    if (uri.startsWith('x-sonos-htastream:')) {
      return const TrackInfo(
        title: 'TV',
        artist: '',
        album: '',
        kind: TrackKind.tv,
      );
    }
    if (uri.startsWith('x-rincon-stream:')) {
      return const TrackInfo(
        title: 'Line-in',
        artist: '',
        album: '',
        kind: TrackKind.lineIn,
      );
    }
    return parseTrackMetadata(didl, ip);
  }

  static TrackInfo? parseTrackMetadata(String didl, String ip) {
    if (didl.isEmpty || didl == 'NOT_IMPLEMENTED') return null;
    try {
      final doc = XmlDocument.parse(didl);
      String? field(String local) => doc.descendants
          .whereType<XmlElement>()
          .where((e) => e.localName == local)
          .map((e) => e.innerText.trim())
          .where((t) => t.isNotEmpty)
          .firstOrNull;

      final stream = field('streamContent'); // radio: "Artist - Title"
      var title = field('title');
      var artist = field('creator');
      if (stream != null && stream.isNotEmpty) {
        final parts = stream.split(' - ');
        if (parts.length >= 2) {
          artist = parts.first;
          title = parts.sublist(1).join(' - ');
        } else {
          title = stream;
        }
      }
      var art = field('albumArtURI');
      if (art != null && art.startsWith('/')) art = 'http://$ip:1400$art';
      if (title == null && artist == null) return null;
      return TrackInfo(
        title: title ?? '',
        artist: artist ?? '',
        album: field('album') ?? '',
        artUrl: art,
      );
    } catch (_) {
      return null;
    }
  }

  // ---------------- Sound (EQ) ----------------
  // Per speaker. Bass and treble run from -10 to 10. Subs and surrounds
  // don't support these (UPnP error 803).

  static Future<SpeakerEq> getEq(String ip) async {
    final r = await Future.wait([
      soapCall(ip, SonosService.renderingControl, 'GetBass', {'InstanceID': 0}),
      soapCall(ip, SonosService.renderingControl, 'GetTreble', {
        'InstanceID': 0,
      }),
      soapCall(ip, SonosService.renderingControl, 'GetLoudness', {
        'InstanceID': 0,
        'Channel': 'Master',
      }),
    ]);
    return SpeakerEq(
      bass: int.tryParse(r[0]['CurrentBass'] ?? '') ?? 0,
      treble: int.tryParse(r[1]['CurrentTreble'] ?? '') ?? 0,
      loudness: r[2]['CurrentLoudness'] == '1',
    );
  }

  static Future<void> setBass(String ip, int bass) => soapCall(
    ip,
    SonosService.renderingControl,
    'SetBass',
    {'InstanceID': 0, 'DesiredBass': bass.clamp(-10, 10)},
  );

  static Future<void> setTreble(String ip, int treble) => soapCall(
    ip,
    SonosService.renderingControl,
    'SetTreble',
    {'InstanceID': 0, 'DesiredTreble': treble.clamp(-10, 10)},
  );

  static Future<void> setLoudness(String ip, bool on) => soapCall(
    ip,
    SonosService.renderingControl,
    'SetLoudness',
    {'InstanceID': 0, 'Channel': 'Master', 'DesiredLoudness': on ? 1 : 0},
  );

  // ---------------- Home theater & device settings ----------------

  /// Reads one RenderingControl EQ value (NightMode, DialogLevel, SubGain, ...).
  static Future<int> getEqValue(String ip, String type) async {
    final out = await soapCall(ip, SonosService.renderingControl, 'GetEQ', {
      'InstanceID': 0,
      'EQType': type,
    });
    return int.tryParse(out['CurrentValue'] ?? '') ?? 0;
  }

  static Future<void> setEqValue(String ip, String type, int value) => soapCall(
    ip,
    SonosService.renderingControl,
    'SetEQ',
    {'InstanceID': 0, 'EQType': type, 'DesiredValue': value},
  );

  static Future<bool> getStatusLight(String ip) async {
    final out = await soapCall(
      ip,
      SonosService.deviceProperties,
      'GetLEDState',
    );
    return out['CurrentLEDState'] == 'On';
  }

  static Future<void> setStatusLight(String ip, bool on) => soapCall(
    ip,
    SonosService.deviceProperties,
    'SetLEDState',
    {'DesiredLEDState': on ? 'On' : 'Off'},
  );

  static Future<bool> getButtonsLocked(String ip) async {
    final out = await soapCall(
      ip,
      SonosService.deviceProperties,
      'GetButtonLockState',
    );
    return out['CurrentButtonLockState'] == 'On';
  }

  static Future<void> setButtonsLocked(String ip, bool locked) => soapCall(
    ip,
    SonosService.deviceProperties,
    'SetButtonLockState',
    {'DesiredButtonLockState': locked ? 'On' : 'Off'},
  );

  /// Plays the soundbar's TV input (HDMI ARC or optical) and starts playback.
  static Future<void> switchToTv(String ip, String uuid) async {
    await soapCall(ip, SonosService.avTransport, 'SetAVTransportURI', {
      'InstanceID': 0,
      'CurrentURI': 'x-sonos-htastream:$uuid:spdif',
      'CurrentURIMetaData': '',
    });
    await play(ip);
  }

  // ---------------- Volume ----------------

  static Future<int> getVolume(String ip) async {
    final out = await soapCall(ip, SonosService.renderingControl, 'GetVolume', {
      'InstanceID': 0,
      'Channel': 'Master',
    });
    return int.tryParse(out['CurrentVolume'] ?? '') ?? 0;
  }

  static Future<void> setVolume(String ip, int volume) =>
      soapCall(ip, SonosService.renderingControl, 'SetVolume', {
        'InstanceID': 0,
        'Channel': 'Master',
        'DesiredVolume': volume.clamp(0, 100),
      });

  static Future<bool> getMute(String ip) async {
    final out = await soapCall(ip, SonosService.renderingControl, 'GetMute', {
      'InstanceID': 0,
      'Channel': 'Master',
    });
    return out['CurrentMute'] == '1';
  }

  static Future<void> setMute(String ip, bool mute) => soapCall(
    ip,
    SonosService.renderingControl,
    'SetMute',
    {'InstanceID': 0, 'Channel': 'Master', 'DesiredMute': mute ? 1 : 0},
  );

  /// Group volume (send to the coordinator). Call [snapshotGroupVolume] before
  /// a series of [setGroupVolume] calls so Sonos keeps the speakers' balance.
  static Future<int> getGroupVolume(String coordinatorIp) async {
    final out = await soapCall(
      coordinatorIp,
      SonosService.groupRenderingControl,
      'GetGroupVolume',
      {'InstanceID': 0},
    );
    return int.tryParse(out['CurrentVolume'] ?? '') ?? 0;
  }

  static Future<void> snapshotGroupVolume(String coordinatorIp) => soapCall(
    coordinatorIp,
    SonosService.groupRenderingControl,
    'SnapshotGroupVolume',
    {'InstanceID': 0},
  );

  static Future<void> setGroupVolume(String coordinatorIp, int volume) =>
      soapCall(
        coordinatorIp,
        SonosService.groupRenderingControl,
        'SetGroupVolume',
        {'InstanceID': 0, 'DesiredVolume': volume.clamp(0, 100)},
      );
}
