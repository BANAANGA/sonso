import 'dart:io';

import 'package:flutter/services.dart';

/// Android: lets the phone's volume buttons change the speakers' volume while
/// Sonso is open. The Android side only swallows the buttons when asked to
/// ([capture]), so with no speakers or the setting off they work as usual.
class VolumeKeys {
  VolumeKeys({required this.onStep});

  /// +1 for volume up, -1 for volume down.
  final void Function(int steps) onStep;

  static const _channel = MethodChannel('sonso/volume');
  bool _started = false;
  bool? _capture;

  void start() {
    if (!Platform.isAndroid || _started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'key') onStep(call.arguments == 1 ? 1 : -1);
    });
  }

  Future<void> capture(bool on) async {
    if (!Platform.isAndroid || _capture == on) return;
    _capture = on;
    try {
      await _channel.invokeMethod<void>('capture', on);
    } catch (_) {}
  }
}
