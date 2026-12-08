import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Text shared to Sonso from other apps ("Share → Sonso"). Android only.
class ShareReceiver {
  static const _channel = MethodChannel('sonso/share');
  final _shares = StreamController<String>.broadcast();

  Stream<String> get shares => _shares.stream;

  Future<void> start() async {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared' && call.arguments is String) {
        _shares.add(call.arguments as String);
      }
    });
    try {
      final initial = await _channel.invokeMethod<String>('initial');
      if (initial != null) _shares.add(initial);
    } on MissingPluginException {
      // Not running in the Sonso Android activity (e.g. tests).
    }
  }

  void dispose() => _shares.close();
}
