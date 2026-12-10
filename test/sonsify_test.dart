import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/music.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/spotify/spotify_api.dart';
import 'package:sonso/spotify/spotify_auth.dart';
import 'package:sonso/ui/sonsify/player.dart';
import 'package:sonso/ui/sonsify/sonsify_home.dart';
import 'package:sonso/ui/themes.dart';

class _Controller extends SonosController {
  @override
  Future<void> loadFavorites() async {}
}

class _Auth extends SpotifyAuth {
  _Auth(this.on);
  final bool on;
  @override
  bool get loggedIn => on;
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

SonosController _demo() {
  final c = _Controller();
  final ga = SonosGroup(id: 'a', coordinatorUuid: 'A', members: const [a]);
  final gb = SonosGroup(id: 'b', coordinatorUuid: 'B', members: const [b]);
  c.groups = [ga, gb];
  c.stateOf(ga)
    ..playState = PlayState.playing
    ..track = const TrackInfo(
      title: 'TV',
      artist: '',
      album: '',
      kind: TrackKind.tv,
    );
  c.stateOf(gb)
    ..playState = PlayState.playing
    ..track = const TrackInfo(title: 'Song B', artist: 'Band', album: 'LP');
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

Future<void> _pump(WidgetTester t, SonosController c, SpotifyAuth auth) async {
  t.view.physicalSize = const Size(1080, 2280);
  t.view.devicePixelRatio = 2.75;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(AppThemeId.spotify, Brightness.dark),
      home: SonsifyHome(controller: c, spotify: auth, spotifyApi: _Api(auth)),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  test('active room prefers music over TV, then follows the choice', () {
    final c = _demo();
    final room = ActiveRoom();
    expect(room.resolve(c)!.coordinatorUuid, 'B');
    room.value = 'A';
    expect(room.resolve(c)!.coordinatorUuid, 'A');
    room.value = 'gone';
    expect(room.resolve(c)!.coordinatorUuid, 'B');
  });

  testWidgets('home shows favorites, playlists, other rooms and the player', (
    t,
  ) async {
    final c = _demo();
    await _pump(t, c, _Auth(true));
    expect(find.text('Weekend Mix'), findsOneWidget);
    expect(find.text('Road Trip'), findsOneWidget);
    expect(find.text('Playing in other rooms'), findsOneWidget);
    expect(find.text('Song B • Band'), findsOneWidget);

    // Switch the controlled room from the "other rooms" card.
    await t.tap(find.text('Kitchen'));
    await t.pumpAndSettle();
    expect(find.text('TV'), findsOneWidget); // mini player
    expect(find.text('Song B'), findsOneWidget); // now under other rooms

    // Full-screen player.
    await t.tap(find.text('TV'));
    await t.pumpAndSettle();
    expect(find.text('PLAYING ON'), findsOneWidget);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();

    // Room picker.
    await t.tap(find.byTooltip('Choose a room').last);
    await t.pumpAndSettle();
    expect(find.text('Play on'), findsOneWidget);
    await t.tap(find.text('Bedroom').last);
    await t.pumpAndSettle();
    expect(find.text('Song B • Band'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('search and library ask to connect when logged out', (t) async {
    final c = _demo();
    await _pump(t, c, _Auth(false));
    expect(find.text('See your Spotify playlists here'), findsOneWidget);
    await t.tap(find.text('Search'));
    await t.pumpAndSettle();
    expect(find.text('Connect Spotify to search for music.'), findsOneWidget);
    // Link pasting is off until it is enabled in Settings.
    expect(find.text('Paste a Spotify link'), findsNothing);
    c.showLinkPaste = true;
    await t.pumpAndSettle();
    expect(find.text('Paste a Spotify link'), findsOneWidget);
    await t.tap(find.text('Your Library'));
    await t.pumpAndSettle();
    await t.tap(find.text('Sonos Favorites'));
    await t.pumpAndSettle();
    expect(find.text('Weekend Mix'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
