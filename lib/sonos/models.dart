class SonosSpeaker {
  const SonosSpeaker({
    required this.uuid,
    required this.name,
    required this.ip,
  });
  final String uuid;
  final String name;
  final String ip;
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

  /// 'Room', 'Stereo pair' or 'Home theater'.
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

class TrackInfo {
  const TrackInfo({
    required this.title,
    required this.artist,
    required this.album,
    this.artUrl,
  });
  final String title;
  final String artist;
  final String album;
  final String? artUrl;
}

/// Live state for one group, refreshed by polling.
class GroupState {
  PlayState playState = PlayState.stopped;
  TrackInfo? track;
  int groupVolume = 0;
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
