import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android: plays the phone's own sound (what other apps play) on a speaker.
/// The phone records it with Android's playback capture and serves it as a
/// live stream; the speaker is then told to play that stream.
class PhoneAudio extends ChangeNotifier {
  PhoneAudio({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('sonso/phoneaudio');

  final MethodChannel _channel;

  /// Android 10 or newer.
  bool supported = false;

  /// The stream's address while it runs.
  String? url;

  /// The room it plays on, while it runs.
  String? room;

  /// The group leader it plays on, while it runs.
  String? coordinatorUuid;

  bool starting = false;

  bool get on => url != null;

  Future<void> init() async {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'state') _stream(call.arguments as String?);
    });
    try {
      supported = await _channel.invokeMethod<bool>('supported') ?? false;
      _stream(await _channel.invokeMethod<String>('url'));
    } catch (_) {}
    notifyListeners();
  }

  void _stream(String? u) {
    url = u;
    if (u == null) {
      room = null;
      coordinatorUuid = null;
    }
    notifyListeners();
  }

  /// Starts capturing and returns the stream's address, or throws a
  /// [PhoneAudioError] that says why it did not start.
  Future<String> start({
    required String speakerIp,
    required String room,
    required String coordinatorUuid,
  }) async {
    starting = true;
    notifyListeners();
    try {
      final r = await _channel.invokeMapMethod<String, Object?>('start', {
        'speaker': speakerIp,
        'room': room,
      });
      final u = r?['url'];
      if (u is String) {
        this.room = room;
        this.coordinatorUuid = coordinatorUuid;
        url = u;
        return u;
      }
      throw PhoneAudioError(phoneAudioMessage(r?['error'] as String?));
    } on PlatformException catch (e) {
      throw PhoneAudioError('Could not start: ${e.message}');
    } finally {
      starting = false;
      notifyListeners();
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
    _stream(null);
  }
}

class PhoneAudioError implements Exception {
  PhoneAudioError(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Why playing the phone's sound did not start, for people.
String phoneAudioMessage(String? code) => switch (code) {
  'no-permission' =>
    'Sonso needs the permission to record audio for this. Android calls '
        'taking the sound of other apps recording; Sonso never uses the '
        'microphone.',
  'declined' => 'Sonso was not allowed to take the sound of this phone.',
  'old-android' => 'This needs Android 10 or newer.',
  'cancelled' => 'Cancelled.',
  _ =>
    'Could not start. Check that the phone is on the same Wi-Fi as the '
        'speaker.',
};
