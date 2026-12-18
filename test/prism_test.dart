import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/prism/prism_home.dart';
import 'package:sonso/ui/themes.dart';

class _Controller extends SonosController {
  @override
  Future<List<TrackInfo>> loadQueue(SonosGroup g) async => const [];
}

const _kitchen = SonosSpeaker(uuid: 'K', name: 'Kitchen', ip: '10.0.0.1');
const _den = SonosSpeaker(uuid: 'D', name: 'Den', ip: '10.0.0.2');

_Controller _demo() {
  final c = _Controller();
  c.groups = [
    SonosGroup(id: 'K', coordinatorUuid: 'K', members: const [_kitchen]),
    SonosGroup(id: 'D', coordinatorUuid: 'D', members: const [_den]),
  ];
  c.stateOf(c.groups.first)
    ..playState = PlayState.playing
    ..track = const TrackInfo(title: 'Song', artist: 'Band', album: 'LP');
  c.stateOf(c.groups.last).track = const TrackInfo(
    title: 'Other song',
    artist: 'Other band',
    album: '',
  );
  return c;
}

Widget _app(SonosController c) => MaterialApp(
  theme: buildTheme(AppThemeId.prism, Brightness.dark),
  home: PrismHome(controller: c),
);

void main() {
  for (final size in const [Size(320, 568), Size(390, 844), Size(1280, 800)]) {
    testWidgets('fits at ${size.width}x${size.height}', (t) async {
      await t.binding.setSurfaceSize(size);
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = _demo();
      addTearDown(c.dispose);
      await t.pumpWidget(_app(c));
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      expect(find.text('Song'), findsWidgets);
    });
  }

  testWidgets('tapping a room shows it', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final c = _demo();
    addTearDown(c.dispose);
    await t.pumpWidget(_app(c));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('KITCHEN'), findsOneWidget);
    await t.tap(find.text('Den'));
    await t.pump(const Duration(seconds: 1));
    expect(find.text('DEN'), findsOneWidget);
    expect(find.text('Other song'), findsOneWidget);
  });

  testWidgets('without speakers it offers to search', (t) async {
    final c = _Controller();
    addTearDown(c.dispose);
    await t.pumpWidget(_app(c));
    await t.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Search for speakers'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('a room keeps its own colours', () {
    expect(fallbackPalette('Kitchen'), fallbackPalette('Kitchen'));
    expect(fallbackPalette('Kitchen'), isNot(fallbackPalette('Den')));
    expect(fallbackPalette('Kitchen'), hasLength(5));
  });

  test('colours from a grey cover still come out colourful', () {
    final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF808080));
    for (final c in paletteFromScheme(scheme)) {
      expect(HSLColor.fromColor(c).saturation, greaterThanOrEqualTo(0.7));
    }
  });
}
