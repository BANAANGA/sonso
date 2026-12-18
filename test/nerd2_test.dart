import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/diagnostics.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/sonos/speaker_info.dart';
import 'package:sonso/ui/nerd2/nerd2_home.dart';
import 'package:sonso/ui/themes.dart';

class _Probe extends NetworkProbe {
  int rx = 0;
  var clock = DateTime(2026);
  @override
  Future<LinkSample?> sample(String ip) async {
    rx += 40000; // 40 kB every 2 s = 160 kbit/s
    clock = clock.add(const Duration(seconds: 2));
    return LinkSample(
      at: clock,
      latencyMs: 4,
      ifaces: [IfaceStat('ath0', rx, 1000)],
    );
  }

  @override
  Future<ZpInfo?> info(String ip) async =>
      const ZpInfo(software: '86.12', hardware: '2.2');
  @override
  Future<SpeakerInfo> speakerInfo(SonosDevice d) async => SpeakerInfo(device: d)
    ..connection = 'WiFi'
    ..model = 'Era 100'
    ..wifiChannel = 11
    ..noiseFloorDbm = -101
    ..peers = [const PeerSignal(mac: 'x', from: 47, to: 40)];
  @override
  Future<int?> internetLatencyMs() async => 23;
  @override
  Future<int?> spotifyLatencyMs() async => 61;
  @override
  Future<SpotifyStatus?> spotifyStatus() async => const SpotifyStatus(
    indicator: 'minor',
    description: 'Degraded performance',
    incidents: ['Playback errors'],
  );
}

class _Controller extends SonosController {
  final calls = <String>[];
  @override
  Future<void> loadFavorites() async {}
  @override
  Future<void> loadEq(Iterable<SonosSpeaker> speakers) async {}
  @override
  Future<void> togglePlay(SonosGroup g) async => calls.add('play');
}

const _kitchen = SonosSpeaker(uuid: 'K', name: 'Kitchen', ip: '10.0.0.1');
const _den = SonosSpeaker(uuid: 'D', name: 'Den', ip: '10.0.0.2');

_Controller _demo() {
  final c = _Controller();
  c.groups = [
    SonosGroup(id: 'K', coordinatorUuid: 'K', members: const [_kitchen]),
    SonosGroup(id: 'D', coordinatorUuid: 'D', members: const [_den, _kitchen]),
  ];
  c.stateOf(c.groups.first)
    ..playState = PlayState.playing
    ..track = const TrackInfo(
      title: 'Song',
      artist: 'Band',
      album: 'LP',
      position: Duration(seconds: 65),
      duration: Duration(minutes: 3),
      queueNumber: 2,
    );
  c.eq['K'] = SpeakerEq(bass: 2, treble: -1, loudness: true);
  return c;
}

Future<_Controller> _pump(
  WidgetTester t,
  Size size, {
  Brightness brightness = Brightness.dark,
}) async {
  await t.binding.setSurfaceSize(size);
  addTearDown(() => t.binding.setSurfaceSize(null));
  final c = _demo();
  addTearDown(c.dispose);
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(AppThemeId.nerd2, brightness),
      home: Nerd2Home(
        controller: c,
        probe: _Probe(),
        pollEvery: const Duration(milliseconds: 200),
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 250));
  }
  return c;
}

Future<void> _stop(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  for (final size in const [Size(320, 640), Size(390, 844), Size(1280, 800)]) {
    testWidgets('fits at ${size.width}x${size.height}', (t) async {
      await _pump(t, size);
      expect(t.takeException(), isNull);
      expect(find.text('Kitchen'), findsWidgets);
      await _stop(t);
    });
  }

  testWidgets('shows the network and device details', (t) async {
    await _pump(t, const Size(1280, 1600));
    expect(find.text('23 ms'), findsOneWidget); // internet
    expect(find.text('61 ms'), findsOneWidget); // Spotify API
    expect(find.text('Minor'), findsOneWidget);
    expect(find.text('Playback errors'), findsOneWidget);
    expect(find.text('Wi-Fi'), findsWidgets);
    expect(find.text('Strong · 47'), findsWidgets);
    expect(find.text('160 kbit/s'), findsWidgets);
    expect(find.text('Era 100'), findsWidgets);
    expect(find.text('fw 86.12 · hw 2.2'), findsWidgets);
    expect(find.text('Bass +2 · Treble -1'), findsOneWidget);
    expect(find.text('2 in this group'), findsOneWidget);
    expect(find.text('1:05 / 3:00'), findsOneWidget);
    expect(find.text('Queue · track 2'), findsOneWidget);
    expect(find.text('Playing'), findsOneWidget);
    await _stop(t);
  });

  testWidgets('the play button reaches the controller', (t) async {
    final c = await _pump(t, const Size(390, 844));
    await t.tap(find.byTooltip('Pause').first);
    expect(c.calls, ['play']);
    await _stop(t);
  });

  testWidgets('works in light mode too', (t) async {
    await _pump(t, const Size(390, 844), brightness: Brightness.light);
    expect(t.takeException(), isNull);
    await _stop(t);
  });

  test('dark unless the user picks light', () {
    expect(
      effectiveThemeMode(AppThemeId.nerd2, ThemeMode.system),
      ThemeMode.dark,
    );
    expect(
      effectiveThemeMode(AppThemeId.nerd2, ThemeMode.light),
      ThemeMode.light,
    );
    expect(
      effectiveThemeMode(AppThemeId.nerd, ThemeMode.light),
      ThemeMode.dark,
    );
    expect(
      effectiveThemeMode(AppThemeId.standard, ThemeMode.system),
      ThemeMode.system,
    );
  });
}
