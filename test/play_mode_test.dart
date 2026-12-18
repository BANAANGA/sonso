import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/diagnostics.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/classic/classic_home.dart';
import 'package:sonso/ui/home_page.dart';
import 'package:sonso/ui/modern/modern_home.dart';
import 'package:sonso/ui/nerd/nerd_home.dart';
import 'package:sonso/ui/nerd2/nerd2_home.dart';
import 'package:sonso/ui/orbit/orbit_home.dart';
import 'package:sonso/ui/prism/prism_home.dart';
import 'package:sonso/ui/s2/s2_home.dart';
import 'package:sonso/ui/sonsify/sonsify_home.dart';
import 'package:sonso/ui/winamp/winamp_home.dart';

class _Controller extends SonosController {
  final calls = <String>[];
  @override
  Future<List<TrackInfo>> loadQueue(SonosGroup g) async => const [];
  @override
  Future<void> setPlayMode(SonosGroup g, {bool? shuffle, bool? repeat}) async {
    final s = stateOf(g);
    if (shuffle != null) calls.add('shuffle $shuffle');
    if (repeat != null) calls.add('repeat $repeat');
    s.shuffle = shuffle ?? s.shuffle;
    s.repeat = repeat ?? s.repeat;
    notifyListeners();
  }
}

class _NoNetwork extends NetworkProbe {
  @override
  Future<int?> internetLatencyMs() async => null;
}

const _room = SonosSpeaker(uuid: 'K', name: 'Kitchen', ip: '10.0.0.1');

_Controller _demo({bool skippable = true}) {
  final c = _Controller();
  c.groups = [
    SonosGroup(id: 'K', coordinatorUuid: 'K', members: const [_room]),
  ];
  c.stateOf(c.groups.first)
    ..playState = PlayState.playing
    ..track = TrackInfo(
      title: 'Song',
      artist: 'Band',
      album: 'LP',
      skippable: skippable,
    );
  return c;
}

/// Some themes show the full player on its own screen: open it by tapping
/// the track in the now-playing bar.
Future<void> _openPlayer(WidgetTester t) async {
  if (_shuffle().evaluate().isNotEmpty) return;
  await t.tap(find.textContaining('Song').last);
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 300));
  }
  // The player may be a list that only builds what is on screen.
  if (_shuffle().evaluate().isEmpty) {
    await t.scrollUntilVisible(
      find.byTooltip('Shuffle'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
  }
}

/// The first of [finders] that finds something.
Finder _any(List<Finder> finders) => finders.firstWhere(
  (f) => f.evaluate().isNotEmpty,
  orElse: () => finders.first,
);

Finder _shuffle() => _any([
  find.byTooltip('Shuffle'),
  find.byTooltip('Shuffle is on'),
  find.textContaining('[shuffle:'),
  find.text('SHUFFLE'),
]);

Finder _repeat() => _any([
  find.byTooltip('Repeat'),
  find.byTooltip('Repeat is on'),
  find.textContaining('[repeat:'),
]);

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
      testWidgets('$name has shuffle and repeat at ${size.width}', (t) async {
        await t.binding.setSurfaceSize(size);
        addTearDown(() => t.binding.setSurfaceSize(null));
        final c = _demo();
        addTearDown(c.dispose);
        await t.pumpWidget(MaterialApp(home: home(c)));
        await t.pump(const Duration(seconds: 1));
        await _openPlayer(t);

        await t.ensureVisible(_shuffle().first);
        await t.tap(_shuffle().first);
        await t.pump();
        await t.ensureVisible(_repeat().first);
        await t.tap(_repeat().first);
        await t.pump();
        await t.tap(_shuffle().first);
        await t.pump();
        expect(c.calls, ['shuffle true', 'repeat true', 'shuffle false']);
        expect(t.takeException(), isNull);

        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }

    testWidgets('$name: no shuffle or repeat for radio', (t) async {
      // Radio can't be skipped, so it has no queue to shuffle.
      final c = _demo(skippable: false);
      addTearDown(c.dispose);
      await t.pumpWidget(MaterialApp(home: home(c)));
      await t.pump(const Duration(seconds: 1));
      await _openPlayer(t);
      await t.ensureVisible(_shuffle().first);
      await t.tap(_shuffle().first, warnIfMissed: false);
      await t.ensureVisible(_repeat().first);
      await t.tap(_repeat().first, warnIfMissed: false);
      await t.pump();
      expect(c.calls, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}
