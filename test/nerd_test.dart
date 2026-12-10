import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/diagnostics.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/speaker_info.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/nerd/nerd_home.dart';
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
      ifaces: [IfaceStat('eth0', rx, 1000)],
    );
  }

  @override
  Future<ZpInfo?> info(String ip) async =>
      const ZpInfo(software: '86.12', hardware: '2.2');
  @override
  Future<SpeakerInfo> speakerInfo(SonosDevice d) async => SpeakerInfo(device: d)
    ..connection = 'WiFi'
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
  @override
  Future<void> loadFavorites() async {}
}

void main() {
  test('spark draws bars scaled to the biggest value', () {
    expect(spark([0, 5, 10]), '▁▅█');
    expect(spark([]), '');
  });

  testWidgets('Nerd: shows the network readings and the transport buttons', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    final c = _Controller();
    addTearDown(c.dispose);
    final g = SonosGroup(
      id: 'a',
      coordinatorUuid: 'A',
      members: const [SonosSpeaker(uuid: 'A', name: 'Kitchen', ip: '10.0.0.1')],
    );
    c.groups = [g];
    c.stateOf(g)
      ..playState = PlayState.playing
      ..track = const TrackInfo(title: 'Song', artist: 'Band', album: 'LP');
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(AppThemeId.nerd, Brightness.dark),
        home: NerdHome(
          controller: c,
          probe: _Probe(),
          pollEvery: const Duration(milliseconds: 500),
        ),
      ),
    );
    // Two readings are needed before there is a rate.
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 600));
    await t.pump(const Duration(milliseconds: 100));

    expect(find.textContaining('[PLAYING]'), findsOneWidget);
    expect(find.textContaining('wired'), findsOneWidget);
    expect(find.textContaining('160 kbit/s'), findsWidgets);
    expect(find.textContaining('fw 86.12'), findsOneWidget);
    expect(find.textContaining('Strong (47)'), findsOneWidget);
    expect(find.textContaining('ch 11'), findsOneWidget);
    expect(find.textContaining('23 ms'), findsOneWidget);
    expect(find.textContaining('spotify api  61 ms'), findsOneWidget);
    expect(find.textContaining('MINOR'), findsOneWidget);
    expect(find.textContaining('Playback errors'), findsOneWidget);
    expect(find.byTooltip('Previous'), findsOneWidget);
    expect(find.byTooltip('Next'), findsOneWidget);
    expect(find.byTooltip('Queue'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
  });
}
