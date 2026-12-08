import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/home_page.dart';

void main() {
  testWidgets('sound sheet: group controls set every speaker', (tester) async {
    final c = SonosController();
    addTearDown(c.dispose);
    const a = SonosSpeaker(uuid: 'A', name: 'Living', ip: '10.0.0.1');
    const b = SonosSpeaker(uuid: 'B', name: 'Kitchen', ip: '10.0.0.2');
    final group = SonosGroup(id: 'g', coordinatorUuid: 'A', members: [a, b]);
    c.groups = [group];
    // Pretend these were read from the speakers.
    c.eq['A'] = SpeakerEq(bass: 3, treble: 0, loudness: true);
    c.eq['B'] = SpeakerEq(bass: -2, treble: 1, loudness: false);

    await tester.pumpWidget(MaterialApp(home: HomePage(controller: c)));
    await tester.tap(find.byTooltip('Sound & settings'));
    await tester.pumpAndSettle();

    expect(find.text('Sound & settings · Living + 1'), findsOneWidget);
    expect(find.text('Whole group'), findsOneWidget);
    expect(find.textContaining('different settings'), findsOneWidget);
    expect(find.text('Bass -2 · Treble +1 · Loudness off'), findsOneWidget);

    c.setGroupBass(group, 5);
    c.setGroupLoudness(group, true);
    await tester.pumpAndSettle();
    expect(c.eq['A']!.bass, 5);
    expect(c.eq['B']!.bass, 5);
    expect(c.eq['B']!.loudness, isTrue);
    expect(find.text('Bass +5 · Treble +1 · Loudness on'), findsOneWidget);

    await tester.tap(find.text('Reset all'));
    await tester.pumpAndSettle();
    expect(c.eq['B']!.bass, 0);
    expect(c.eq['B']!.treble, 0);
  });

  testWidgets('soundbar room shows TV, sub and hardware settings', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 4000);
    addTearDown(tester.view.reset);
    final c = SonosController();
    addTearDown(c.dispose);
    const bar = SonosSpeaker(uuid: 'A', name: 'Living', ip: '10.0.0.1');
    c.groups = [
      SonosGroup(id: 'g', coordinatorUuid: 'A', members: [bar]),
    ];
    c.devices = [
      const SonosDevice(
        uuid: 'A',
        room: 'Living',
        ip: '10.0.0.1',
        role: 'Room',
      ),
      const SonosDevice(uuid: 'S', room: 'Living', ip: '10.0.0.9', role: 'Sub'),
    ];
    c.eq['A'] = SpeakerEq(bass: 0, treble: 0, loudness: true);

    await tester.pumpWidget(MaterialApp(home: HomePage(controller: c)));
    await tester.tap(find.byTooltip('Sound & settings'));
    await tester.pumpAndSettle();

    // Pretend these were read from the speakers (no network in tests).
    c.extras['A'] = RoomExtras()
      ..homeTheater = HomeTheaterSettings(
        nightMode: false,
        speechEnhance: true,
        audioDelay: 2,
      )
      ..sub = SubSettings(enabled: true, level: -3)
      ..devices = [
        for (final d in c.devices)
          DeviceSwitches(device: d, statusLight: true, buttonsLocked: false),
      ];
    c.setNightMode(bar, true); // also refreshes the sheet
    await tester.pumpAndSettle();

    expect(find.text('Switch to TV audio'), findsOneWidget);
    expect(find.text('Night mode'), findsOneWidget);
    expect(c.extras['A']!.homeTheater!.nightMode, isTrue);
    expect(find.text('Speech enhancement'), findsOneWidget);
    expect(find.text('Lip sync'), findsOneWidget);
    expect(find.text('-3'), findsOneWidget); // sub level
    expect(find.text('Main speaker'), findsOneWidget);
    expect(find.text('Status light'), findsNWidgets(2)); // bar + sub

    c.setSubLevel(bar, 4);
    await tester.pumpAndSettle();
    expect(find.text('+4'), findsOneWidget);
  });
}
