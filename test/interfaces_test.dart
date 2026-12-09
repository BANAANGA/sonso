import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/music.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/spotify/spotify_api.dart';
import 'package:sonso/spotify/spotify_auth.dart';
import 'package:sonso/ui/classic/classic_home.dart';
import 'package:sonso/ui/modern/modern_home.dart';
import 'package:sonso/ui/s2/s2_home.dart';
import 'package:sonso/ui/themes.dart';

class _Controller extends SonosController {
  final played = <int>[];
  @override
  Future<void> loadFavorites() async {}
  @override
  Future<List<TrackInfo>> loadQueue(SonosGroup g) async => const [
    TrackInfo(title: 'Song B', artist: 'Band', album: ''),
    TrackInfo(title: 'Second Song', artist: 'Band', album: ''),
  ];
  @override
  Future<bool> playQueueItem(SonosGroup g, int index) async {
    played.add(index);
    return true;
  }
}

class _Auth extends SpotifyAuth {
  @override
  bool get loggedIn => true;
}

class _Api extends SpotifyApi {
  _Api(super.auth);
  @override
  Future<List<SpotifyItem>> playlists() async => const [
    SpotifyItem(
      ref: SpotifyRef(type: 'playlist', id: 'p1', title: 'Road Trip'),
      name: 'Road Trip',
      subtitle: 'Demo',
    ),
  ];
  @override
  Future<List<SpotifyItem>> albums() async => const [];
  @override
  Future<String?> displayName() async => 'Demo';
}

const a = SonosSpeaker(uuid: 'A', name: 'Kitchen', ip: '10.0.0.1');
const b = SonosSpeaker(uuid: 'B', name: 'Bedroom', ip: '10.0.0.2');

_Controller _demo() {
  final c = _Controller();
  final ga = SonosGroup(id: 'a', coordinatorUuid: 'A', members: const [a]);
  final gb = SonosGroup(id: 'b', coordinatorUuid: 'B', members: const [b]);
  c.groups = [ga, gb];
  c.stateOf(ga).playState = PlayState.stopped;
  c.stateOf(gb)
    ..playState = PlayState.playing
    ..track = const TrackInfo(
      title: 'Song B',
      artist: 'Band',
      album: 'LP',
      queueNumber: 1,
    );
  c.showFavorites = true;
  c.favorites = const [
    SonosFavorite(
      title: 'Weekend Mix',
      description: 'Spotify',
      uri: 'x-rincon-cpcontainer:x',
      metadata: '',
    ),
  ];
  return c;
}

Future<void> _pump(
  WidgetTester t,
  AppThemeId theme,
  Widget Function(SonosController c, SpotifyAuth auth) build, {
  Size size = const Size(1080, 2280),
  double ratio = 2.75,
  required SonosController c,
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = ratio;
  addTearDown(t.view.reset);
  final auth = _Auth();
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(theme, Brightness.light),
      darkTheme: buildTheme(theme, Brightness.dark),
      themeMode: ThemeMode.dark,
      home: build(c, auth),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Modern: system cards, shelves, bar and player with queue', (
    t,
  ) async {
    final c = _demo();
    await _pump(
      t,
      AppThemeId.sonosToday,
      c: c,
      (c, auth) =>
          ModernHome(controller: c, spotify: auth, spotifyApi: _Api(auth)),
    );
    expect(find.text('Your system'), findsOneWidget);
    expect(find.text('Weekend Mix'), findsOneWidget);
    expect(find.text('Road Trip'), findsOneWidget);
    // Pick the other room from its card.
    await t.tap(find.text('Kitchen').first);
    await t.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'Kitchen'), findsOneWidget);
    await t.tap(find.text('Bedroom').first);
    await t.pumpAndSettle();
    // Open the player sheet and jump in the queue.
    await t.tap(find.text('Song B').last);
    await t.pumpAndSettle();
    expect(find.text('Queue'), findsOneWidget);
    await t.scrollUntilVisible(
      find.text('Second Song'),
      300,
      scrollable: find
          .ancestor(of: find.text('Queue'), matching: find.byType(Scrollable))
          .first,
    );
    await t.tap(find.text('Second Song'));
    await t.pumpAndSettle();
    expect(c.played, [1]);
    expect(t.takeException(), isNull);
  });

  testWidgets('S2: tabs, rooms and player', (t) async {
    final c = _demo();
    await _pump(
      t,
      AppThemeId.sonosS2,
      c: c,
      (c, auth) => S2Home(controller: c, spotify: auth, spotifyApi: _Api(auth)),
    );
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Playing now'), findsOneWidget);
    await t.tap(find.text('Browse').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Sonos Favorites'));
    await t.pumpAndSettle();
    expect(find.text('Weekend Mix'), findsOneWidget);
    await t.tap(find.text('Rooms').last);
    await t.pumpAndSettle();
    expect(find.text('Pause All'), findsOneWidget);
    await t.tap(find.text('Kitchen'));
    await t.pumpAndSettle(); // opens the player for Kitchen
    expect(find.text('Kitchen'), findsWidgets);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets('Classic phone: drawers and queue', (t) async {
    final c = _demo();
    await _pump(
      t,
      AppThemeId.sonosClassic,
      c: c,
      (c, auth) =>
          ClassicHome(controller: c, spotify: auth, spotifyApi: _Api(auth)),
    );
    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(find.text('Song B'), findsOneWidget);
    await t.tap(find.text('Queue'));
    await t.pumpAndSettle();
    await t.tap(find.text('Second Song'));
    expect(c.played, [1]);
    await t.tap(find.byTooltip('Rooms'));
    await t.pumpAndSettle();
    expect(find.text('ROOMS'), findsOneWidget);
    await t.tap(find.text('Kitchen'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Music'));
    await t.pumpAndSettle();
    expect(find.text('SELECT A MUSIC SOURCE'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Classic desktop: three panes', (t) async {
    final c = _demo();
    await _pump(
      t,
      AppThemeId.sonosClassic,
      c: c,
      size: const Size(1600, 1000),
      ratio: 1,
      (c, auth) =>
          ClassicHome(controller: c, spotify: auth, spotifyApi: _Api(auth)),
    );
    expect(find.text('ROOMS'), findsOneWidget);
    expect(find.text('NOW PLAYING'), findsOneWidget);
    expect(find.text('QUEUE'), findsOneWidget);
    expect(find.text('SELECT A MUSIC SOURCE'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
