import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/themes.dart';
import 'package:sonso/ui/winamp/winamp_home.dart';

void main() {
  testWidgets('Winamp: player, rooms and playlist windows', (t) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    final c = SonosController();
    addTearDown(c.dispose);
    final g = SonosGroup(
      id: 'a',
      coordinatorUuid: 'A',
      members: const [SonosSpeaker(uuid: 'A', name: 'Kitchen', ip: '10.0.0.1')],
    );
    c.groups = [g];
    c.stateOf(g)
      ..playState = PlayState.paused
      ..track = const TrackInfo(title: 'Song', artist: 'Band', album: 'LP');
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(AppThemeId.winamp, Brightness.dark),
        home: WinampHome(controller: c),
      ),
    );
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('PLAYLIST EDITOR'), findsNothing); // title has bars
    expect(find.textContaining('PLAYLIST EDITOR'), findsOneWidget);
    expect(find.textContaining('Band - Song'), findsOneWidget);
    expect(find.textContaining('PAUSE'), findsOneWidget);
    expect(find.byTooltip('Previous'), findsOneWidget);
    expect(find.byTooltip('Next'), findsOneWidget);
    expect(find.text('KITCHEN'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
