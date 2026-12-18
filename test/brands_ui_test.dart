import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/diagnostics.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/other_players.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/classic/classic_home.dart';
import 'package:sonso/ui/home_page.dart';
import 'package:sonso/ui/modern/modern_home.dart';
import 'package:sonso/ui/music_page.dart';
import 'package:sonso/ui/nerd/nerd_home.dart';
import 'package:sonso/ui/nerd2/nerd2_home.dart';
import 'package:sonso/ui/group_sheet.dart';
import 'package:sonso/ui/orbit/orbit_home.dart';
import 'package:sonso/ui/prism/prism_home.dart';
import 'package:sonso/ui/player_music.dart';
import 'package:sonso/ui/s2/s2_home.dart';
import 'package:sonso/ui/sonsify/sonsify_home.dart';
import 'package:sonso/ui/sound_sheet.dart';
import 'package:sonso/ui/winamp/winamp_home.dart';

class _Controller extends SonosController {
  final started = <String>[];
  @override
  bool canBrowse(SonosGroup g) => !isSonos(g);
  @override
  bool canShuffle(SonosGroup g) => true;
  @override
  Future<List<TrackInfo>> loadQueue(SonosGroup g) async => const [];
  @override
  Future<PlayerMusicPage> browse(SonosGroup g, [String? key]) async =>
      switch (key) {
        null => const PlayerMusicPage(
          items: [
            PlayerMusicItem(title: 'Presets'),
            PlayerMusicItem(title: 'Deezer', browseKey: 'dz'),
          ],
        ),
        'dz' => const PlayerMusicPage(
          searchKey: 'dz:s',
          nextKey: 'dz2',
          items: [
            PlayerMusicItem(title: 'Calm', play: '/calm', browseKey: 'c'),
          ],
        ),
        _ => const PlayerMusicPage(
          items: [PlayerMusicItem(title: 'Loud', play: '/loud')],
        ),
      };
  @override
  Future<PlayerMusicPage> searchMenu(SonosGroup g, String k, String w) async =>
      PlayerMusicPage(
        items: [PlayerMusicItem(title: 'Found $w', play: '/f')],
      );
  @override
  Future<bool> startMenuItem(SonosGroup g, String action) async {
    started.add(action);
    return true;
  }

  @override
  Future<BassRange?> otherBass(SonosSpeaker sp) async =>
      (value: -3, min: -9, max: 0);
}

class _NoNetwork extends NetworkProbe {
  @override
  Future<int?> internetLatencyMs() async => null;
}

SonosSpeaker _sp(String n, Brand b) =>
    SonosSpeaker(uuid: '${b.name}:$n', name: n, ip: '10.0.0.1', brand: b);

_Controller _demo() {
  final c = _Controller();
  final den = _sp('Den', Brand.bluos);
  c.groups = [
    SonosGroup(
      id: den.uuid,
      coordinatorUuid: den.uuid,
      members: [den, _sp('Hall', Brand.bluos)],
    ),
    SonosGroup(
      id: 'A',
      coordinatorUuid: 'sonos:Kitchen',
      members: [_sp('Kitchen', Brand.sonos)],
    ),
  ];
  c.stateOf(c.groups.first)
    ..playState = PlayState.playing
    ..track = const TrackInfo(title: 'Song', artist: 'Band', album: 'LP');
  return c;
}

void main() {
  final homes = <String, Widget Function(SonosController)>{
    'standard': (c) => HomePage(controller: c),
    'sonsify': (c) => SonsifyHome(controller: c),
    'winamp': (c) => WinampHome(controller: c),
    'nerd': (c) => NerdHome(controller: c, probe: _NoNetwork()),
    'nerd2': (c) => Nerd2Home(controller: c, probe: _NoNetwork()),
    'orbit': (c) => OrbitHome(controller: c),
    'modern': (c) => ModernHome(controller: c),
    's2': (c) => S2Home(controller: c),
    'classic': (c) => ClassicHome(controller: c),
    'prism': (c) => PrismHome(controller: c),
  };
  for (final MapEntry(key: name, value: home) in homes.entries) {
    for (final size in const [Size(390, 800), Size(1280, 800)]) {
      testWidgets('$name shows a BluOS group at ${size.width}', (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final c = _demo();
        addTearDown(c.dispose);
        await t.pumpWidget(MaterialApp(home: home(c)));
        await t.pump(const Duration(seconds: 1));
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }
  }

  testWidgets('the music page opens, searches and plays the menu', (t) async {
    final c = _demo();
    addTearDown(c.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: MusicPage(controller: c, group: c.groups.first),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Presets'), findsOneWidget);
    await t.tap(find.text('Deezer'));
    await t.pumpAndSettle();
    await t.tap(find.text('Show more'));
    await t.pumpAndSettle();
    expect(find.text('Loud'), findsOneWidget);
    await t.tap(find.byTooltip('Play'));
    await t.pumpAndSettle();
    expect(c.started, ['/calm']);
    await t.enterText(find.byType(TextField), 'jazz');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('Found jazz'), findsOneWidget);
    await t.tap(find.byIcon(Icons.arrow_back));
    await t.pumpAndSettle();
    expect(find.text('Calm'), findsOneWidget);
  });

  testWidgets('Sonos rooms keep their own music sources', (t) async {
    final c = _demo();
    addTearDown(c.dispose);
    await t.pumpWidget(
      MaterialApp(
        home: MusicPage(controller: c, group: c.groups.last),
      ),
    );
    await t.pump();
    expect(find.byType(PlayerMusicView), findsNothing);
    expect(find.text('Radio'), findsOneWidget);
  });

  testWidgets('sheets: bass, and only rooms of the same brand', (t) async {
    final c = _demo();
    addTearDown(c.dispose);
    late BuildContext context;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (x) {
              context = x;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    showSoundSheet(context, c, c.groups.first);
    await t.pumpAndSettle();
    expect(find.text('Den: bass -3'), findsOneWidget);
    Navigator.of(context).pop();
    await t.pumpAndSettle();
    showGroupSheet(context, c, c.groups.first);
    await t.pumpAndSettle();
    expect(find.text('Hall'), findsOneWidget);
    expect(find.text('Kitchen'), findsNothing);
  });
}
