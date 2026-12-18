import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../sonos/models.dart';
import '../sonos/sonos_controller.dart';

/// Android: tells the phone what the followed room plays, for the media
/// notification, the lock screen and the home screen widget. Their buttons
/// talk to the speaker themselves, so they work with Sonso closed; while it
/// is open the phone asks for a refresh after each press ([onChanged]).
class NowPlayingBridge {
  NowPlayingBridge({required this.onChanged});

  final void Function() onChanged;

  static const _channel = MethodChannel('sonso/nowplaying');
  bool _started = false;
  String? _lastKey;
  int? _sentPosition;
  DateTime? _sentAt;
  bool _sentPlaying = false;

  void start() {
    if (!Platform.isAndroid || _started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChanged();
    });
  }

  /// Sends [payload] when it changed, or when the position drifted (a seek).
  Future<void> push(Map<String, Object?>? payload) async {
    if (!_started) return;
    final key = payload == null
        ? 'none'
        : jsonEncode({...payload}..remove('positionMs'));
    final pos = payload?['positionMs'] as int?;
    if (key == _lastKey && !_drifted(pos)) return;
    _lastKey = key;
    _sentPosition = pos;
    _sentAt = DateTime.now();
    _sentPlaying = payload?['playing'] == true;
    try {
      await _channel.invokeMethod<void>('update', payload);
    } catch (_) {}
  }

  bool _drifted(int? pos) {
    final sent = _sentPosition;
    final at = _sentAt;
    if (pos == null || sent == null || at == null) return false;
    final expected =
        sent +
        (_sentPlaying ? DateTime.now().difference(at).inMilliseconds : 0);
    return (pos - expected).abs() > 4000;
  }
}

/// What the room the user looks at plays; null for no room or one that is
/// not a Sonos (the phone can only talk to Sonos speakers itself).
Map<String, Object?>? nowPlayingPayload(
  SonosController c, {
  required bool notify,
  required bool volumeKeys,
}) {
  final g = c.focusGroup;
  if (g == null || !c.isSonos(g)) return null;
  final s = c.stateOf(g);
  final t = s.track;
  final single = g.members.length == 1;
  return {
    'ip': g.coordinator.ip,
    'room': g.label,
    'title': t?.title ?? '',
    'artist': t?.artist ?? '',
    'art': t?.artUrl ?? '',
    'playing':
        s.playState == PlayState.playing ||
        s.playState == PlayState.transitioning,
    'canSkip': t?.canSkip ?? false,
    'volume': single
        ? (s.volumes[g.coordinatorUuid] ?? s.groupVolume)
        : s.groupVolume,
    'group': !single,
    'positionMs': t?.position?.inMilliseconds ?? -1,
    'durationMs': t?.duration?.inMilliseconds ?? -1,
    'notify': notify && t != null,
    'keys': volumeKeys,
  };
}
