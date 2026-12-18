import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One room in a preset, with the volume it gets (null keeps its volume).
class PresetRoom {
  const PresetRoom({required this.uuid, required this.name, this.volume});
  final String uuid;

  /// The room's name when the preset was saved, for when it is offline.
  final String name;
  final int? volume;

  Map<String, Object?> toJson() => {
    'uuid': uuid,
    'name': name,
    'volume': ?volume,
  };

  static PresetRoom? fromJson(Object? j) {
    if (j is! Map) return null;
    final uuid = j['uuid'];
    final name = j['name'];
    final volume = j['volume'];
    if (uuid is! String || name is! String) return null;
    return PresetRoom(
      uuid: uuid,
      name: name,
      volume: volume is int ? volume.clamp(0, 100) : null,
    );
  }
}

/// Rooms that play together at set volumes, such as "Dinner: kitchen and
/// living room at 20". The first room leads the group.
class RoomPreset {
  const RoomPreset({required this.name, required this.rooms});
  final String name;
  final List<PresetRoom> rooms;

  Map<String, Object?> toJson() => {
    'name': name,
    'rooms': [for (final r in rooms) r.toJson()],
  };

  static RoomPreset? fromJson(Object? j) {
    if (j is! Map) return null;
    final name = j['name'];
    final rooms = j['rooms'];
    if (name is! String || rooms is! List) return null;
    final list = rooms.map(PresetRoom.fromJson).nonNulls.toList();
    return list.isEmpty ? null : RoomPreset(name: name, rooms: list);
  }

  /// "Kitchen, Living Room".
  String get summary => rooms.map((r) => r.name).join(', ');
}

/// The saved presets, kept on this device.
class RoomPresets extends ChangeNotifier {
  List<RoomPreset> list = [];

  static const _key = 'room_presets';

  Future<void> load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      final j = jsonDecode(raw);
      if (j is List) list = j.map(RoomPreset.fromJson).nonNulls.toList();
      notifyListeners();
    } catch (_) {
      // A broken entry should never stop the app from starting.
    }
  }

  /// Adds [p], replacing a preset with the same name.
  Future<void> save(RoomPreset p) async {
    final at = list.indexWhere(
      (o) => o.name.toLowerCase() == p.name.toLowerCase(),
    );
    list = [...list];
    at < 0 ? list.add(p) : list[at] = p;
    await _store();
  }

  Future<void> remove(RoomPreset p) async {
    list = [...list]..remove(p);
    await _store();
  }

  Future<void> _store() async {
    notifyListeners();
    await (await SharedPreferences.getInstance()).setString(
      _key,
      jsonEncode([for (final p in list) p.toJson()]),
    );
  }
}
