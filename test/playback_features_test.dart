import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonso/settings/room_presets.dart';
import 'package:sonso/share/now_playing.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/other_players.dart';
import 'package:sonso/sonos/sonos_api.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/group_sheet.dart';
import 'package:sonso/ui/sound_sheet.dart';

const _a = SonosSpeaker(uuid: 'A', name: 'Living', ip: '10.0.0.1');
const _b = SonosSpeaker(uuid: 'B', name: 'Kitchen', ip: '10.0.0.2');
const _c = SonosSpeaker(uuid: 'C', name: 'Office', ip: '10.0.0.3');

SonosController _controller() {
  final c = SonosController();
  c.groups = [
    SonosGroup(id: 'g1', coordinatorUuid: 'A', members: [_a, _b]),
    SonosGroup(id: 'g2', coordinatorUuid: 'C', members: [_c]),
  ];
  return c;
}

Future<void> _open(
  WidgetTester tester,
  Future<void> Function(BuildContext) open,
) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.7;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => open(context),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  // The sound sheet's spinner never settles: wait for the sheet instead.
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('sleep timer texts', () {
    expect(SonosApi.sleepClock(const Duration(minutes: 90)), '01:30:00');
    expect(SonosApi.sleepClock(const Duration(minutes: 15)), '00:15:00');
    expect(sleepChoice(const Duration(minutes: 45)), '45 min');
    expect(sleepChoice(const Duration(hours: 1)), '1 hour');
    expect(sleepChoice(const Duration(hours: 2)), '2 hours');
    final now = DateTime(2026, 1, 1, 23, 30);
    expect(
      sleepStatus(const Duration(minutes: 15), now),
      'Stops at 23:45 · 15 min left',
    );
    expect(
      sleepStatus(const Duration(minutes: 90), now),
      'Stops at 01:00 · 1 h 30 min left',
    );
  });

  testWidgets('sound sheet sets the sleep timer and crossfade', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    final g = c.groups.first;
    await _open(tester, (ctx) => showSoundSheet(ctx, c, g));

    expect(find.text('Sleep timer'), findsOneWidget);
    expect(find.text('Off'), findsWidgets);
    await tester.tap(find.text('30 min'));
    await tester.pump();
    expect(c.sleepLeft(g)!.inMinutes, inInclusiveRange(29, 30));
    expect(
      tester.widget<Text>(find.byKey(const Key('sleep-status'))).data,
      contains('min left'),
    );

    await tester.tap(find.widgetWithText(ChoiceChip, 'Off'));
    await tester.pump();
    expect(c.sleepLeft(g), isNull);

    // Read from the speaker (no network in tests).
    c.crossfade['A'] = false;
    c.notifyListeners();
    await tester.pump();
    await tester.tap(find.text('Crossfade'));
    await tester.pump();
    expect(c.crossfade['A'], isTrue);
  });

  test('presets survive a trip through JSON', () {
    const p = RoomPreset(
      name: 'Dinner',
      rooms: [
        PresetRoom(uuid: 'A', name: 'Living', volume: 20),
        PresetRoom(uuid: 'B', name: 'Kitchen'),
      ],
    );
    final back = RoomPreset.fromJson(p.toJson())!;
    expect(back.name, 'Dinner');
    expect(back.rooms.map((r) => r.uuid), ['A', 'B']);
    expect(back.rooms.first.volume, 20);
    expect(back.rooms.last.volume, isNull);
    expect(back.summary, 'Living, Kitchen');
    expect(RoomPreset.fromJson({'name': 'x', 'rooms': []}), isNull);
    expect(RoomPreset.fromJson('junk'), isNull);
  });

  test('saving a preset with the same name replaces it', () async {
    final presets = RoomPresets();
    await presets.save(
      const RoomPreset(
        name: 'Dinner',
        rooms: [PresetRoom(uuid: 'A', name: 'Living')],
      ),
    );
    await presets.save(
      const RoomPreset(
        name: 'dinner',
        rooms: [PresetRoom(uuid: 'B', name: 'Kitchen')],
      ),
    );
    expect(presets.list, hasLength(1));
    final again = RoomPresets();
    await again.load();
    expect(again.list.single.rooms.single.uuid, 'B');
    await again.remove(again.list.single);
    expect(again.list, isEmpty);
  });

  test('a preset keeps the leader first and the volumes of now', () {
    final c = _controller();
    addTearDown(c.dispose);
    final g = c.groups.first;
    c.stateOf(g).volumes.addAll({'A': 25, 'B': 40});
    c.stateOf(c.groups.last).volumes['C'] = 10;
    final p = c.presetOf('All', g, {'C', 'B', 'A'});
    expect(p.rooms.map((r) => r.uuid), ['A', 'C', 'B']);
    expect(p.rooms.map((r) => r.volume), [25, 10, 40]);
  });

  testWidgets('a preset of rooms already together only sets volumes', (
    tester,
  ) async {
    final c = _controller();
    addTearDown(c.dispose);
    final ok = await c.applyPreset(
      const RoomPreset(
        name: 'Dinner',
        rooms: [
          PresetRoom(uuid: 'B', name: 'Kitchen', volume: 12),
          PresetRoom(uuid: 'A', name: 'Living', volume: 30),
        ],
      ),
    );
    expect(ok, isTrue);
    final s = c.stateOf(c.groups.first);
    expect(s.volumes['A'], 30);
    expect(s.volumes['B'], 12);
  });

  testWidgets('a preset with no rooms here says so', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    final ok = await c.applyPreset(
      const RoomPreset(
        name: 'Garden',
        rooms: [PresetRoom(uuid: 'Z', name: 'Garden')],
      ),
    );
    expect(ok, isFalse);
    expect(c.error, contains('Garden'));
  });

  testWidgets('group sheet saves and lists presets', (tester) async {
    final c = _controller();
    addTearDown(c.dispose);
    c.stateOf(c.groups.first).volumes.addAll({'A': 25, 'B': 40});
    await _open(tester, (ctx) => showGroupSheet(ctx, c, c.groups.first));

    expect(find.text('Presets'), findsOneWidget);
    expect(find.textContaining('Tick rooms and save'), findsOneWidget);
    await tester.tap(find.text('Save as preset'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Dinner');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();

    expect(c.presets.list.single.name, 'Dinner');
    expect(c.presets.list.single.rooms.map((r) => r.volume), [25, 40]);
    expect(find.widgetWithText(ActionChip, 'Dinner'), findsOneWidget);

    await tester.longPress(find.widgetWithText(ActionChip, 'Dinner'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(c.presets.list, isEmpty);
  });

  test('the phone hears what the followed room plays', () {
    final c = _controller();
    addTearDown(c.dispose);
    final g = c.groups.first;
    c.focusUuid = 'A';
    final s = c.stateOf(g)
      ..playState = PlayState.playing
      ..groupVolume = 33
      ..track = const TrackInfo(
        title: 'Song',
        artist: 'Band',
        album: 'LP',
        artUrl: 'http://10.0.0.1:1400/getaa?x',
        position: Duration(seconds: 61),
        duration: Duration(minutes: 3),
      );
    var p = nowPlayingPayload(c, notify: true, volumeKeys: false)!;
    expect(p['ip'], '10.0.0.1');
    expect(p['room'], 'Living + 1');
    expect(p['title'], 'Song');
    expect(p['playing'], isTrue);
    expect(p['canSkip'], isTrue);
    expect(p['group'], isTrue);
    expect(p['volume'], 33);
    expect(p['positionMs'], 61000);
    expect(p['durationMs'], 180000);
    expect(p['notify'], isTrue);
    expect(p['keys'], isFalse);

    s.track = null;
    p = nowPlayingPayload(c, notify: true, volumeKeys: true)!;
    expect(p['notify'], isFalse);

    c.groups = [
      SonosGroup(
        id: 'blu',
        coordinatorUuid: 'X',
        members: [
          const SonosSpeaker(
            uuid: 'X',
            name: 'Node',
            ip: '10.0.0.9',
            brand: Brand.bluos,
          ),
        ],
      ),
    ];
    expect(nowPlayingPayload(c, notify: true, volumeKeys: true), isNull);
  });
}
