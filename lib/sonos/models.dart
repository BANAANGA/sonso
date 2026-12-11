import 'other_players.dart' show Brand;

class SonosSpeaker {
  const SonosSpeaker({
    required this.uuid,
    required this.name,
    required this.ip,
    this.brand = Brand.sonos,
  });
  final String uuid;
  final String name;
  final String ip;
  final Brand brand;
}

/// A physical Sonos device, including hidden ones (sub, surrounds, the
/// second speaker of a stereo pair).
class SonosDevice {
  const SonosDevice({
    required this.uuid,
    required this.room,
    required this.ip,
    required this.role,
  });
  final String uuid;
  final String room;
  final String ip;

  /// 'Room', 'Stereo pair', 'Sub', 'Surround' or 'Home theater'.
  final String role;
}

class SonosGroup {
  SonosGroup({
    required this.id,
    required this.coordinatorUuid,
    required this.members,
  });

  final String id;
  final String coordinatorUuid;

  /// Visible members, coordinator first.
  final List<SonosSpeaker> members;

  SonosSpeaker get coordinator => members.firstWhere(
    (m) => m.uuid == coordinatorUuid,
    orElse: () => members.first,
  );

  /// "Kitchen" or "Kitchen + 2".
  String get label => members.length == 1
      ? coordinator.name
      : '${coordinator.name} + ${members.length - 1}';
}

enum PlayState { playing, transitioning, paused, stopped }

/// What kind of source is playing.
enum TrackKind { music, tv, lineIn }

class TrackInfo {
  const TrackInfo({
    required this.title,
    required this.artist,
    required this.album,
    this.artUrl,
    this.kind = TrackKind.music,
    this.queueNumber,
    this.position,
    this.duration,
    this.skippable = true,
  });
  final String title;
  final String artist;
  final String album;
  final String? artUrl;
  final TrackKind kind;

  /// Position in the queue (1-based) while the queue plays.
  final int? queueNumber;

  /// How far into the track, and how long it is. Null for radio, TV...
  final Duration? position;
  final Duration? duration;

  /// False for streams without tracks, like most radio stations.
  final bool skippable;

  TrackInfo withTiming({
    int? queueNumber,
    Duration? position,
    Duration? duration,
  }) => TrackInfo(
    title: title,
    artist: artist,
    album: album,
    artUrl: artUrl,
    kind: kind,
    queueNumber: queueNumber ?? this.queueNumber,
    position: position,
    duration: duration,
    skippable: skippable,
  );

  /// TV and line-in have no tracks to skip.
  bool get canSkip => skippable && kind == TrackKind.music;
}

/// Live state for one group, refreshed by polling.
class GroupState {
  PlayState playState = PlayState.stopped;
  TrackInfo? track;
  int groupVolume = 0;
  bool shuffle = false;
  bool repeat = false;
  final Map<String, int> volumes = {}; // by speaker uuid
  final Map<String, bool> muted = {}; // by speaker uuid
}

/// A speaker's sound settings. Bass and treble run from -10 to 10.
class SpeakerEq {
  SpeakerEq({required this.bass, required this.treble, required this.loudness});
  int bass;
  int treble;
  bool loudness;

  /// Sonos defaults.
  static SpeakerEq get defaults =>
      SpeakerEq(bass: 0, treble: 0, loudness: true);
}

/// TV settings of a soundbar (Playbar, Beam, Arc, Ray...).
class HomeTheaterSettings {
  HomeTheaterSettings({
    required this.nightMode,
    required this.speechEnhance,
    required this.audioDelay,
  });
  bool nightMode;
  bool speechEnhance;

  /// Lip sync delay, 0 to 5.
  int audioDelay;
}

/// Sub settings, set through the room's main speaker. Level: -15 to 15.
class SubSettings {
  SubSettings({required this.enabled, required this.level});
  bool enabled;
  int level;
}

/// Switches every physical device has, hidden ones (sub) included.
class DeviceSwitches {
  DeviceSwitches({
    required this.device,
    required this.statusLight,
    required this.buttonsLocked,
  });
  final SonosDevice device;
  bool statusLight;
  bool buttonsLocked;
}

/// Everything beyond bass/treble/loudness for one room.
class RoomExtras {
  HomeTheaterSettings? homeTheater;
  SubSettings? sub;
  List<DeviceSwitches> devices = [];
}
