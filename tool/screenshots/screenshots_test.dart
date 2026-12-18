// Renders the README screenshots from made-up demo data (no real speakers,
// addresses or accounts). Regenerate with:
//   flutter test tool/screenshots/screenshots_test.dart --update-goldens
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonso/settings/app_settings.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/music.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/sonos/speaker_info.dart';
import 'package:sonso/spotify/spotify_api.dart';
import 'package:sonso/spotify/spotify_auth.dart';
import 'package:sonso/ui/classic/classic_home.dart';
import 'package:sonso/ui/home_page.dart';
import 'package:sonso/ui/modern/modern_home.dart';
import 'package:sonso/ui/music_page.dart';
import 'package:sonso/ui/s2/s2_home.dart';
import 'package:sonso/ui/settings_page.dart';
import 'package:sonso/sonos/diagnostics.dart';
import 'package:sonso/ui/nerd/nerd_home.dart';
import 'package:sonso/ui/nerd2/nerd2_home.dart';
import 'package:sonso/ui/winamp/winamp_home.dart';
import 'package:sonso/ui/orbit/orbit_home.dart';
import 'package:sonso/ui/prism/prism_home.dart';
import 'package:sonso/ui/sonsify/sonsify_home.dart';
import 'package:sonso/ui/speakers_info_page.dart';
import 'package:sonso/ui/themes.dart';

const _out = '../../docs/screenshots';

// ---------------- Demo data (all invented) ----------------

const living = SonosSpeaker(
  uuid: 'D1',
  name: 'Living Room',
  ip: '192.168.1.21',
);
const dining = SonosSpeaker(
  uuid: 'D2',
  name: 'Dining Room',
  ip: '192.168.1.22',
);
const kitchen = SonosSpeaker(uuid: 'D3', name: 'Kitchen', ip: '192.168.1.23');
const bedroom = SonosSpeaker(uuid: 'D4', name: 'Bedroom', ip: '192.168.1.24');
const office = SonosSpeaker(uuid: 'D5', name: 'Office', ip: '192.168.1.25');

/// Made-up artwork: tool/screenshots/covers/coverN.png, served from the
/// image cache under a fake URL.
String cover(int n) => 'https://covers.invalid/cover$n.png';

/// Doesn't touch the network: the demo favorites stay as they are.
class _DemoController extends SonosController {
  @override
  Future<void> loadFavorites() async {}

  @override
  Future<List<TrackInfo>> loadQueue(SonosGroup g) async => [
    for (final (i, (title, artist)) in const [
      ('Golden Hour Drive', 'The Example Band'),
      ('Coastline', 'The Example Band'),
      ('Paper Planes', 'Lorem & Ipsum'),
      ('Night Bus', 'Sample Street'),
      ('Slow Morning', 'Placeholder Trio'),
      ('Open Window', 'Demo Collective'),
      ('After Hours', 'Sample Street'),
      ('Last Light', 'The Example Band'),
    ].indexed)
      TrackInfo(title: title, artist: artist, album: '', artUrl: cover(i + 1)),
  ];
}

SonosController demoController() {
  final c = _DemoController();
  final lr = SonosGroup(
    id: 'g1',
    coordinatorUuid: 'D1',
    members: const [living, dining],
  );
  final kt = SonosGroup(
    id: 'g2',
    coordinatorUuid: 'D3',
    members: const [kitchen],
  );
  final br = SonosGroup(
    id: 'g3',
    coordinatorUuid: 'D4',
    members: const [bedroom],
  );
  final of = SonosGroup(
    id: 'g4',
    coordinatorUuid: 'D5',
    members: const [office],
  );
  c.groups = [br, kt, lr, of];
  c.devices = const [
    SonosDevice(uuid: 'D4', room: 'Bedroom', ip: '192.168.1.24', role: 'Room'),
    SonosDevice(
      uuid: 'D2',
      room: 'Dining Room',
      ip: '192.168.1.22',
      role: 'Room',
    ),
    SonosDevice(uuid: 'D3', room: 'Kitchen', ip: '192.168.1.23', role: 'Room'),
    SonosDevice(
      uuid: 'D1',
      room: 'Living Room',
      ip: '192.168.1.21',
      role: 'Room',
    ),
    SonosDevice(
      uuid: 'D6',
      room: 'Living Room',
      ip: '192.168.1.26',
      role: 'Sub',
    ),
    SonosDevice(uuid: 'D5', room: 'Office', ip: '192.168.1.25', role: 'Room'),
  ];

  c.stateOf(lr)
    ..playState = PlayState.playing
    ..track = TrackInfo(
      title: 'Golden Hour Drive',
      artist: 'The Example Band',
      album: 'Demo Album',
      artUrl: cover(1),
      queueNumber: 1,
    )
    ..shuffle = true
    ..groupVolume = 32
    ..volumes.addAll({'D1': 35, 'D2': 28});
  c.stateOf(kt)
    ..playState = PlayState.paused
    ..track = TrackInfo(
      title: 'Morning Coffee',
      artist: 'Placeholder Trio',
      album: '',
      artUrl: cover(5),
    )
    ..groupVolume = 18
    ..volumes['D3'] = 18;
  c.stateOf(br)
    ..playState = PlayState.playing
    ..track = const TrackInfo(
      title: 'TV',
      artist: '',
      album: '',
      kind: TrackKind.tv,
    )
    ..groupVolume = 24
    ..volumes['D4'] = 24;
  c.stateOf(of)
    ..groupVolume = 12
    ..volumes['D5'] = 12;

  c.eq['D1'] = SpeakerEq(bass: 2, treble: -1, loudness: true);
  c.showFavorites = true;
  c.favorites = [
    SonosFavorite(
      title: 'Weekend Mix',
      description: 'Spotify',
      artUrl: cover(2),
      uri: 'x-rincon-cpcontainer:demo1',
      metadata: '',
    ),
    SonosFavorite(
      title: 'Dinner Jazz',
      description: 'Spotify',
      artUrl: cover(4),
      uri: 'x-rincon-cpcontainer:demo2',
      metadata: '',
    ),
    SonosFavorite(
      title: 'Focus Beats',
      description: 'Spotify',
      artUrl: cover(7),
      uri: 'x-rincon-cpcontainer:demo3',
      metadata: '',
    ),
    SonosFavorite(
      title: 'Road Trip',
      description: 'Spotify',
      artUrl: cover(3),
      uri: 'x-rincon-cpcontainer:demo4',
      metadata: '',
    ),
    SonosFavorite(
      title: 'Sunday Morning',
      description: 'Spotify',
      artUrl: cover(6),
      uri: 'x-rincon-cpcontainer:demo5',
      metadata: '',
    ),
    SonosFavorite(
      title: 'Chill Evening',
      description: 'Spotify',
      artUrl: cover(8),
      uri: 'x-rincon-cpcontainer:demo6',
      metadata: '',
    ),
    SonosFavorite(
      title: 'City Radio',
      description: 'Radio station',
      uri: 'x-sonosapi-stream:demo',
      metadata: '',
    ),
  ];
  return c;
}

/// Fake hardware details: documentation IPs and locally administered MACs.
Future<List<SpeakerInfo>> demoInfos(SonosController c) async {
  final models = {
    'D1': ('Arc', 'S19'),
    'D2': ('One', 'S18'),
    'D3': ('Era 100', 'S39'),
    'D4': ('Beam', 'S31'),
    'D5': ('Five', 'S29'),
    'D6': ('Sub', 'S25'),
  };
  // Locally administered MACs (02:...) that never belong to real hardware.
  String mac(int n) => '02:00:5E:0$n:10:0$n';
  final all = c.devices;
  return [
    for (final (n, d) in all.indexed)
      SpeakerInfo(device: d)
        ..model = models[d.uuid]!.$1
        ..modelNumber = models[d.uuid]!.$2
        ..displayName = models[d.uuid]!.$1
        ..mac = mac(n + 1)
        ..serial = '02-00-5E-0${n + 1}-10-0${n + 1}:A'
        ..softwareVersion = '99.0-00000'
        ..hardwareVersion = '1.0.0.0-1.0'
        ..connection = d.role == 'Sub' ? 'Home Theater' : 'WiFi'
        ..wifiMode = d.role == 'Sub'
            ? 'Linked to home theater'
            : 'Connected to your router'
        ..wifiChannel = 6
        ..frequencyMhz = 2437
        ..noiseFloorDbm = -97 - n
        ..peers = [
          PeerSignal(
            mac: mac((n + 1) % all.length + 1),
            from: 44 - n * 2,
            to: 46 - n * 2,
          ),
          PeerSignal(
            mac: mac((n + 2) % all.length + 1),
            from: 27 - n * 3,
            to: 25 - n * 3,
          ),
        ],
  ];
}

// ---------------- Rendering ----------------

Future<void> _loadFonts() async {
  final sdk =
      Platform.environment['FLUTTER_ROOT'] ??
      '${Platform.environment['HOME']}/flutter';
  final dir = '$sdk/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final f in files) {
      final bytes = File('$dir/$f').readAsBytesSync();
      loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    }
    await loader.load();
  }

  await load('Roboto', [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);

  // The Nerd interface asks for a monospace font; use one from the system.
  for (final base in [
    '/usr/share/fonts/TTF/DejaVuSansMono',
    '/usr/share/fonts/dejavu/DejaVuSansMono',
    '/usr/share/fonts/truetype/dejavu/DejaVuSansMono',
  ]) {
    final regular = File('$base.ttf');
    if (!regular.existsSync()) continue;
    final loader = FontLoader('monospace');
    for (final f in [regular, File('$base-Bold.ttf')]) {
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
      }
    }
    await loader.load();
    break;
  }
}

Future<void> _preloadCovers(WidgetTester tester) async {
  for (var i = 1; i <= 8; i++) {
    final bytes = File('tool/screenshots/covers/cover$i.png').readAsBytesSync();
    final image = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(bytes);
      return (await codec.getNextFrame()).image;
    });
    PaintingBinding.instance.imageCache.putIfAbsent(
      NetworkImage(cover(i)),
      () => OneFrameImageStreamCompleter(
        SynchronousFuture(ImageInfo(image: image!)),
      ),
    );
  }
}

Future<void> _shoot(
  WidgetTester tester,
  String name,
  AppThemeId theme,
  Brightness brightness,
  Widget home, {
  Future<void> Function()? then,
  bool desktop = false,
  // For screens that never stop animating.
  bool animated = false,
}) async {
  Future<void> settle() => animated
      ? tester.pump(const Duration(milliseconds: 600))
      : tester.pumpAndSettle();
  tester.view.physicalSize = desktop
      ? const Size(1600, 1000)
      : const Size(1080, 2280);
  tester.view.devicePixelRatio = desktop ? 1.0 : 2.7;
  final pad = desktop
      ? FakeViewPadding.zero
      : const FakeViewPadding(top: 70, bottom: 60);
  tester.view.padding = pad;
  tester.view.viewPadding = pad;
  addTearDown(tester.view.reset);

  await _preloadCovers(tester);
  debugDisableShadows = false;
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(theme, brightness),
      home: home,
    ),
  );
  await settle();
  if (then != null) await then();
  await settle();
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_out/$name.png'),
  );
  debugDisableShadows = true;
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sonso',
      packageName: 'net.sonso.sonso',
      version: '0.5.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });

  testWidgets('home', (t) async {
    final c = demoController();
    await _shoot(
      t,
      'home',
      AppThemeId.standard,
      Brightness.light,
      HomePage(controller: c, settings: AppSettings()),
    );
  });

  for (final (name, desktop) in const [
    ('nerd2-home', false),
    ('nerd2-desktop', true),
  ]) {
    testWidgets(name, (t) async {
      final c = demoController();
      for (final g in c.groups) {
        c.eq[g.coordinatorUuid] = SpeakerEq(
          bass: g.label.length % 3,
          treble: -(g.label.length % 2),
          loudness: true,
        );
      }
      await _shoot(
        t,
        name,
        AppThemeId.nerd2,
        Brightness.dark,
        Nerd2Home(
          controller: c,
          settings: AppSettings(),
          probe: _DemoProbe(),
          pollEvery: const Duration(milliseconds: 50),
        ),
        desktop: desktop,
        animated: true,
        then: () async {
          for (var i = 0; i < 16; i++) {
            await t.pump(const Duration(milliseconds: 120));
          }
        },
      );
    });
  }

  testWidgets('Nerd home', (t) async {
    final c = demoController();
    await _shoot(
      t,
      'nerd-home',
      AppThemeId.nerd,
      Brightness.dark,
      NerdHome(
        controller: c,
        settings: AppSettings(),
        probe: _DemoProbe(),
        pollEvery: const Duration(milliseconds: 50),
      ),
      animated: true,
      then: () async {
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 120));
        }
      },
    );
  });

  testWidgets('Winamp home', (t) async {
    final c = demoController();
    await _shoot(
      t,
      'winamp-home',
      AppThemeId.winamp,
      Brightness.dark,
      WinampHome(controller: c, settings: AppSettings()),
      animated: true,
      then: () async {
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 150));
        }
      },
    );
  });

  testWidgets('Orbit home', (t) async {
    final c = demoController();
    final auth = _DemoAuth();
    await _shoot(
      t,
      'orbit-home',
      AppThemeId.orbit,
      Brightness.dark,
      OrbitHome(
        controller: c,
        spotify: auth,
        settings: AppSettings(),
        spotifyApi: _DemoSpotifyApi(auth),
      ),
      animated: true,
    );
  });

  for (final desktop in [false, true]) {
    testWidgets('Prism home${desktop ? ' desktop' : ''}', (t) async {
      final c = demoController();
      final auth = _DemoAuth();
      await _shoot(
        t,
        desktop ? 'prism-desktop' : 'prism-home',
        AppThemeId.prism,
        Brightness.dark,
        PrismHome(
          controller: c,
          spotify: auth,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(auth),
        ),
        desktop: desktop,
        // Reading the colours from the cover takes real time.
        then: () async {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(seconds: 2)),
          );
          await t.pump(const Duration(seconds: 1));
        },
      );
    });
  }

  testWidgets('Sonsify home', (t) async {
    final c = demoController();
    final auth = _DemoAuth();
    await _shoot(
      t,
      'sonsify-home',
      AppThemeId.spotify,
      Brightness.dark,
      SonsifyHome(
        controller: c,
        spotify: auth,
        settings: AppSettings(),
        spotifyApi: _DemoSpotifyApi(auth),
        now: () => DateTime(2026, 1, 1, 20),
      ),
    );
  });

  testWidgets('Sonsify now playing', (t) async {
    final c = demoController();
    final auth = _DemoAuth();
    await _shoot(
      t,
      'sonsify-player',
      AppThemeId.spotify,
      Brightness.dark,
      SonsifyHome(
        controller: c,
        spotify: auth,
        settings: AppSettings(),
        spotifyApi: _DemoSpotifyApi(auth),
        now: () => DateTime(2026, 1, 1, 20),
      ),
      then: () async {
        await t.tap(find.text('Golden Hour Drive • The Example Band'));
        await t.pumpAndSettle();
      },
    );
  });

  testWidgets('Sonsify room picker', (t) async {
    final c = demoController();
    final auth = _DemoAuth();
    await _shoot(
      t,
      'sonsify-rooms',
      AppThemeId.spotify,
      Brightness.dark,
      SonsifyHome(
        controller: c,
        spotify: auth,
        settings: AppSettings(),
        spotifyApi: _DemoSpotifyApi(auth),
        now: () => DateTime(2026, 1, 1, 20),
      ),
      then: () async {
        await t.tap(find.byTooltip('Choose a room').last);
        await t.pumpAndSettle();
      },
    );
  });

  Widget iface(Widget Function(SonosController c, SpotifyAuth a) build) {
    final c = demoController();
    final a = _DemoAuth();
    return build(c, a);
  }

  testWidgets('Modern home', (t) async {
    await _shoot(
      t,
      'modern-home',
      AppThemeId.sonosToday,
      Brightness.light,
      iface(
        (c, a) => ModernHome(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
    );
  });

  testWidgets('Modern player', (t) async {
    await _shoot(
      t,
      'modern-player',
      AppThemeId.sonosToday,
      Brightness.light,
      iface(
        (c, a) => ModernHome(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
      then: () async {
        await t.tap(find.text('Golden Hour Drive').last);
        await t.pumpAndSettle();
      },
    );
  });

  testWidgets('S2 home', (t) async {
    await _shoot(
      t,
      's2-home',
      AppThemeId.sonosS2,
      Brightness.dark,
      iface(
        (c, a) => S2Home(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
    );
  });

  testWidgets('S2 rooms', (t) async {
    await _shoot(
      t,
      's2-rooms',
      AppThemeId.sonosS2,
      Brightness.dark,
      iface(
        (c, a) => S2Home(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
      then: () async {
        await t.tap(find.text('Rooms').last);
        await t.pumpAndSettle();
      },
    );
  });

  testWidgets('S2 player', (t) async {
    await _shoot(
      t,
      's2-player',
      AppThemeId.sonosS2,
      Brightness.dark,
      iface(
        (c, a) => S2Home(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
      then: () async {
        await t.tap(find.text('Golden Hour Drive').last);
        await t.pumpAndSettle();
      },
    );
  });

  testWidgets('Classic phone', (t) async {
    await _shoot(
      t,
      'classic-phone',
      AppThemeId.sonosClassic,
      Brightness.dark,
      iface(
        (c, a) => ClassicHome(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
    );
  });

  testWidgets('Classic phone rooms', (t) async {
    await _shoot(
      t,
      'classic-rooms',
      AppThemeId.sonosClassic,
      Brightness.dark,
      iface(
        (c, a) => ClassicHome(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
      then: () async {
        await t.tap(find.byTooltip('Rooms'));
        await t.pumpAndSettle();
      },
    );
  });

  testWidgets('Classic desktop', (t) async {
    await _shoot(
      t,
      'classic-desktop',
      AppThemeId.sonosClassic,
      Brightness.dark,
      iface(
        (c, a) => ClassicHome(
          controller: c,
          spotify: a,
          settings: AppSettings(),
          spotifyApi: _DemoSpotifyApi(a),
        ),
      ),
      desktop: true,
    );
  });

  testWidgets('sound and settings', (t) async {
    final c = demoController();
    await _shoot(
      t,
      'sound-settings',
      AppThemeId.standard,
      Brightness.light,
      HomePage(controller: c, settings: AppSettings()),
      then: () async {
        final sound = find.byTooltip('Sound & settings').at(2); // Living Room
        await t.ensureVisible(sound);
        await t.pumpAndSettle();
        await t.tap(sound);
        await t.pumpAndSettle();
        c.extras['D1'] = RoomExtras()
          ..homeTheater = HomeTheaterSettings(
            nightMode: true,
            speechEnhance: false,
            audioDelay: 1,
          )
          ..sub = SubSettings(enabled: true, level: 3);
        c.extras['D2'] = RoomExtras();
        // Read from the speakers in the app; the timer stays off so the
        // picture doesn't change with the clock.
        for (final g in c.groups) {
          c.crossfade[g.coordinatorUuid] = true;
        }
        c.setNightMode(living, true);
        await t.pumpAndSettle();
        await t.tap(find.text('Living Room'));
        await t.pumpAndSettle();
      },
    );
  });

  testWidgets('music', (t) async {
    final c = demoController();
    await _shoot(
      t,
      'music',
      AppThemeId.standard,
      Brightness.light,
      MusicPage(controller: c, group: c.groups[2], spotify: SpotifyAuth()),
    );
  });

  testWidgets('spotify search', (t) async {
    final c = demoController();
    final auth = _DemoAuth();
    await _shoot(
      t,
      'spotify-search',
      AppThemeId.spotify,
      Brightness.dark,
      MusicPage(
        controller: c,
        group: c.groups[2],
        spotify: auth,
        spotifyApi: _DemoSpotifyApi(auth),
      ),
      then: () async {
        await t.tap(find.widgetWithText(Tab, 'Spotify'));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField).last, 'golden');
        await t.pump(const Duration(milliseconds: 500));
      },
    );
  });

  testWidgets('speaker info', (t) async {
    final c = demoController();
    await _shoot(
      t,
      'speaker-info',
      AppThemeId.standard,
      Brightness.light,
      SpeakersInfoPage(controller: c, loadInfos: () => demoInfos(c)),
    );
  });

  testWidgets('settings', (t) async {
    await _shoot(
      t,
      'settings',
      AppThemeId.standard,
      Brightness.light,
      SettingsPage(settings: AppSettings(), spotify: SpotifyAuth()),
    );
  });
}

class _DemoAuth extends SpotifyAuth {
  @override
  bool get loggedIn => true;
}

/// Made-up search results for the screenshot.
class _DemoSpotifyApi extends SpotifyApi {
  _DemoSpotifyApi(super.auth);

  @override
  Future<List<SpotifyItem>> playlists() async => [
    _i('playlist', 'Road Trip', 'Demo · 42 songs', 3),
    _i('playlist', 'Weekend Mix', 'Demo · 80 songs', 2),
    _i('playlist', 'Late Night', 'Demo · 25 songs', 4),
    _i('playlist', 'Focus Beats', 'Demo · 60 songs', 7),
  ];
  @override
  Future<List<SpotifyItem>> albums() async => [
    _i('album', 'Sunsets', 'The Example Band', 1),
    _i('album', 'Mornings', 'Placeholder Trio', 5),
    _i('album', 'Demo Tape', 'Sample Street', 6),
  ];
  @override
  Future<String?> displayName() async => 'Demo';

  static SpotifyItem _i(String type, String name, String sub, [int? art]) =>
      SpotifyItem(
        ref: SpotifyRef(type: type, id: name, title: name),
        name: name,
        subtitle: sub,
        imageUrl: art == null ? null : cover(art),
      );

  @override
  Future<List<SpotifyItem>> search(String query) async => [
    _i('artist', 'Golden Example', 'Artist', 4),
    _i('track', 'Golden Hour Drive', 'The Example Band · Sunsets', 1),
    _i('track', 'Golden Days', 'Placeholder Trio · Mornings', 5),
    _i('track', 'Gold Rush', 'Sample Street · Demo Tape', 6),
    _i('album', 'Golden Hour', 'The Example Band', 1),
    _i('album', 'Golden Years', 'Lorem & Ipsum', 8),
    _i('playlist', 'Golden Oldies', 'someone · 120 songs', 2),
    _i('playlist', 'Golden Hour Chill', 'someone else · 48 songs', 3),
  ];
}

/// Made-up network readings for the Nerd screenshot.
class _DemoProbe extends NetworkProbe {
  final _calls = <String, int>{};
  @override
  Future<LinkSample?> sample(String ip) async {
    final n = _calls.update(ip, (v) => v + 1, ifAbsent: () => 1);
    final wifi = ip.hashCode.isOdd;
    // About 320 kbit/s while streaming; the numbers wobble a little.
    final bytes = (40000 + (n % 4) * 1500) * n;
    return LinkSample(
      at: DateTime(2026).add(Duration(seconds: 2 * n)),
      latencyMs: 3 + ip.hashCode % 9,
      ifaces: [IfaceStat(wifi ? 'ath0' : 'eth0', bytes, bytes ~/ 20)],
    );
  }

  @override
  Future<ZpInfo?> info(String ip) async =>
      const ZpInfo(software: '86.12-83150', hardware: '1.20.1.6-2.2');

  @override
  Future<SpeakerInfo> speakerInfo(SonosDevice d) async {
    final wired = d.ip.hashCode.isEven;
    return SpeakerInfo(device: d)
      ..connection = wired ? 'Ethernet' : 'WiFi'
      ..wifiChannel = wired ? null : 11
      ..noiseFloorDbm = wired ? null : -101
      ..peers = wired ? [] : [const PeerSignal(mac: 'x', from: 47, to: 40)]
      ..frequencyMhz = wired ? null : 2462
      ..activeInterface = wired ? 'eth0' : 'ath0'
      ..model = const ['Era 100', 'Arc', 'Five', 'One SL'][d.ip.hashCode % 4];
  }

  @override
  Future<int?> internetLatencyMs() async => 18;

  @override
  Future<int?> spotifyLatencyMs() async => 64;

  @override
  Future<SpotifyStatus?> spotifyStatus() async => const SpotifyStatus(
    indicator: 'none',
    description: 'All Systems Operational',
  );
}
