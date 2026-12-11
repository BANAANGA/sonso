import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/music.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/spotify/spotify_api.dart';
import 'package:sonso/spotify/spotify_auth.dart';
import 'package:sonso/ui/music_page.dart';
import 'package:sonso/ui/music_widgets.dart';

void main() {
  recentTests();
  test('parses Sonos Favorites and skips unplayable shortcuts', () {
    const didl =
        '<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
        'xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" '
        'xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">'
        '<item id="FV:2/1" parentID="FV:2" restricted="false">'
        '<dc:title>Chill Mix</dc:title><upnp:class>object.itemobject.item.sonos-favorite</upnp:class>'
        '<r:ordinal>0</r:ordinal>'
        '<res protocolInfo="x-rincon-cpcontainer:*:*:*">x-rincon-cpcontainer:1006206cspotify%3Aplaylist%3Aabc</res>'
        '<upnp:albumArtURI>/getaa?u=x</upnp:albumArtURI>'
        '<r:type>instantPlay</r:type><r:description>Spotify</r:description>'
        '<r:resMD>&lt;DIDL-Lite&gt;meta&lt;/DIDL-Lite&gt;</r:resMD></item>'
        '<item id="FV:2/2" parentID="FV:2"><dc:title>Radio 2</dc:title>'
        '<res>x-sonosapi-stream:tunein%3a5668?sid=254</res>'
        '<r:description>Radio</r:description></item>'
        '<item id="FV:2/3" parentID="FV:2"><dc:title>Playlists</dc:title>'
        '<r:description>Spotify</r:description></item>'
        '</DIDL-Lite>';
    final favs = SonosMusic.parseFavorites(didl, '10.0.0.5');
    expect(favs.map((f) => f.title), ['Chill Mix', 'Radio 2']);
    expect(favs[0].isContainer, isTrue);
    expect(favs[0].metadata, '<DIDL-Lite>meta</DIDL-Lite>');
    expect(favs[0].artUrl, 'http://10.0.0.5:1400/getaa?u=x');
    expect(favs[1].isContainer, isFalse);
  });

  test('builds Sonos addresses for Spotify playlists and albums', () {
    const playlist = SpotifyRef(type: 'playlist', id: 'P1', title: 'A & B');
    const album = SpotifyRef(type: 'album', id: 'A1');
    expect(
      SonosMusic.spotifyContainer(playlist).uri,
      'x-rincon-cpcontainer:1006206cspotify%3Aplaylist%3AP1',
    );
    expect(
      SonosMusic.spotifyContainer(album).uri,
      'x-rincon-cpcontainer:1004206cspotify%3Aalbum%3AA1',
    );
    final meta = SonosMusic.spotifyMetadata(playlist, 2311);
    expect(meta, contains('SA_RINCON2311_X_#Svc2311-0-Token'));
    expect(meta, contains('<dc:title>A &amp; B</dc:title>'));
    expect(meta, contains('object.container.playlistContainer'));
  });

  test('reads Spotify playlists and albums', () {
    final p = SpotifyItem.fromPlaylist({
      'id': 'P1',
      'name': 'Road trip',
      'owner': {'display_name': 'Sam'},
      'tracks': {'total': 42},
      'images': [
        {'url': 'big'},
        {'url': 'small'},
      ],
    })!;
    expect(p.subtitle, 'Sam · 42 songs');
    expect(p.imageUrl, 'small');
    expect(p.ref.spotifyUri, 'spotify:playlist:P1');

    final a = SpotifyItem.fromAlbum({
      'id': 'A1',
      'name': 'Blue',
      'artists': [
        {'name': 'X'},
        {'name': 'Y'},
      ],
      'images': [],
    })!;
    expect(a.subtitle, 'X, Y');
    expect(a.imageUrl, isNull);
    expect(SpotifyItem.fromPlaylist({'name': 'no id'}), isNull);
  });

  testWidgets('music page lists favorites and offers Spotify login', (
    tester,
  ) async {
    final c = SonosController();
    addTearDown(c.dispose);
    final auth = SpotifyAuth();
    addTearDown(auth.dispose);
    c.showFavorites = true;
    c.favorites = const [
      SonosFavorite(
        title: 'Chill Mix',
        description: 'Spotify',
        uri: 'x-rincon-cpcontainer:1006206cspotify%3Aplaylist%3Aabc',
        metadata: '',
      ),
      SonosFavorite(
        title: 'Radio 2',
        description: 'Radio',
        uri: 'x-sonosapi-stream:x',
        metadata: '',
      ),
    ];
    final group = SonosGroup(
      id: 'g',
      coordinatorUuid: 'A',
      members: const [SonosSpeaker(uuid: 'A', name: 'Living', ip: '10.0.0.1')],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: MusicPage(controller: c, group: group, spotify: auth),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Play on Living'), findsOneWidget);
    expect(find.text('Chill Mix'), findsOneWidget);
    expect(find.text('Radio 2'), findsOneWidget);
    // Shuffle only for playlists/albums, not radio.
    expect(find.byTooltip('Shuffle'), findsOneWidget);

    await tester.tap(find.widgetWithText(Tab, 'Spotify'));
    await tester.pumpAndSettle();
    // Without a Client ID there is nothing to log in with yet.
    expect(find.text('Connect Spotify'), findsNothing);
    expect(find.textContaining('own free Client ID'), findsOneWidget);
    auth.restoreClientId('0123456789abcdef0123456789abcdef');
    auth.notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('Connect Spotify'), findsOneWidget);
  });

  test('parses Spotify search results in order, skipping nulls', () {
    final items = parseSearch({
      'artists': {
        'items': [
          null,
          {'id': 'r1', 'name': 'The Example Band'},
        ],
      },
      'tracks': {
        'items': [
          {
            'id': 't1',
            'name': 'Golden Hour Drive',
            'artists': [
              {'name': 'The Example Band'},
            ],
            'album': {
              'name': 'Sunsets',
              'images': [
                {'url': 'big'},
                {'url': 'small'},
              ],
            },
          },
        ],
      },
      'albums': {
        'items': [
          {
            'id': 'a1',
            'name': 'Sunsets',
            'artists': [
              {'name': 'The Example Band'},
            ],
          },
        ],
      },
      'playlists': {
        'items': [
          null,
          {
            'id': 'p1',
            'name': 'Road Trip',
            'owner': {'display_name': 'someone'},
            'tracks': {'total': 20},
          },
        ],
      },
    });
    expect(items.map((i) => i.ref.type), [
      'artist',
      'track',
      'album',
      'playlist',
    ]);
    expect(items.removeAt(0).name, 'The Example Band');
    expect(items[0].subtitle, 'The Example Band · Sunsets');
    expect(items[0].imageUrl, 'small');
    expect(items[2].subtitle, 'someone · 20 songs');
  });

  test("an artist's songs leave out artists with a similar name", () {
    Map<String, dynamic> track(String name, String artist) => {
      'id': name,
      'name': name,
      'artists': [
        {'id': artist, 'name': artist},
        {'id': 'guest', 'name': 'Guest'},
      ],
    };
    final songs = songsBy({
      'tracks': {
        'items': [track('One', 'r1'), null, track('Two', 'r2')],
      },
    }, 'r1');
    expect(songs.map((s) => s.name), ['One']);
    final album = SpotifyItem.fromArtistAlbum({
      'id': 'a',
      'name': 'LP',
      'album_type': 'single',
      'release_date': '1999-04-01',
    })!;
    expect(album.subtitle, '1999 · Single');
  });

  testWidgets('Spotify search opens an artist and plays from there', (
    tester,
  ) async {
    final c = _PlayRecorder();
    addTearDown(c.dispose);
    final auth = _LoggedInAuth();
    addTearDown(auth.dispose);
    const group = [SonosSpeaker(uuid: 'A', name: 'Living', ip: '10.0.0.1')];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SpotifySearchView(
            controller: c,
            group: () =>
                SonosGroup(id: 'g', coordinatorUuid: 'A', members: group),
            api: _ArtistApi(auth),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'band');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Artists'), findsOneWidget);
    expect(find.text('Band 2'), findsOneWidget);
    expect(find.text('Band 3'), findsNothing);
    expect(find.text('Songs'), findsOneWidget);
    await tester.tap(find.text('2 more artists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Band 3'));
    await tester.pumpAndSettle();
    expect(c.played, isEmpty); // opening is not playing
    expect(find.text('Albums and singles'), findsOneWidget);
    await tester.tap(find.text('Hit by Band 3'));
    await tester.pumpAndSettle();
    expect(c.played, ['spotify:track:hit']);
    // The system's back button closes the artist, not the app.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Band 4'), findsOneWidget);
    expect(find.text('Hit by Band 3'), findsNothing);
    // A new search leaves the artist page as well.
    await tester.tap(find.text('Band 4'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'bands');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Artists'), findsOneWidget);
    expect(find.text('2 more artists'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Spotify search shows songs, albums and playlists', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2280);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final c = SonosController();
    addTearDown(c.dispose);
    final auth = _LoggedInAuth();
    addTearDown(auth.dispose);
    final group = SonosGroup(
      id: 'g',
      coordinatorUuid: 'A',
      members: const [SonosSpeaker(uuid: 'A', name: 'Living', ip: '10.0.0.1')],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MusicPage(
          controller: c,
          group: group,
          spotify: auth,
          spotifyApi: _FakeApi(auth),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Search Spotify for anything to play'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(
        TextField,
        'Search songs, artists, albums and playlists',
      ),
      'golden',
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Songs'), findsOneWidget);
    expect(find.text('Albums'), findsWidgets); // section + segment
    expect(find.text('Golden Hour Drive'), findsOneWidget);
    expect(find.text('Road Trip'), findsOneWidget);
    // Shuffle for the album and playlist, not for the song.
    expect(find.byTooltip('Shuffle'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}

class _LoggedInAuth extends SpotifyAuth {
  @override
  bool get loggedIn => true;
}

class _PlayRecorder extends SonosController {
  final played = <String>[];
  @override
  Future<bool> playSpotify(
    SonosGroup g,
    SpotifyRef ref, {
    bool shuffle = false,
  }) async {
    played.add(ref.spotifyUri);
    return true;
  }
}

class _ArtistApi extends _FakeApi {
  _ArtistApi(super.auth);
  @override
  Future<List<SpotifyItem>> search(String query) async => [
    for (var i = 0; i < 5; i++)
      SpotifyItem(
        ref: SpotifyRef(type: 'artist', id: 'r$i', title: 'Band $i'),
        name: 'Band $i',
        subtitle: 'Artist',
      ),
    ...await super.search(query),
  ];
  @override
  Future<List<SpotifyItem>> artistMusic(SpotifyItem artist) async => [
    SpotifyItem(
      ref: const SpotifyRef(type: 'track', id: 'hit', title: 'Hit'),
      name: 'Hit by ${artist.name}',
      subtitle: '',
    ),
    const SpotifyItem(
      ref: SpotifyRef(type: 'album', id: 'lp', title: 'LP'),
      name: 'LP',
      subtitle: '1999 · Album',
    ),
  ];
}

class _FakeApi extends SpotifyApi {
  _FakeApi(super.auth);

  @override
  Future<List<SpotifyItem>> playlists() async => const [];
  @override
  Future<List<SpotifyItem>> albums() async => const [];
  @override
  Future<String?> displayName() async => 'Demo';
  @override
  Future<List<SpotifyItem>> search(String query) async => const [
    SpotifyItem(
      ref: SpotifyRef(type: 'track', id: 't1', title: 'Golden Hour Drive'),
      name: 'Golden Hour Drive',
      subtitle: 'The Example Band · Sunsets',
    ),
    SpotifyItem(
      ref: SpotifyRef(type: 'album', id: 'a1', title: 'Sunsets'),
      name: 'Sunsets',
      subtitle: 'The Example Band',
    ),
    SpotifyItem(
      ref: SpotifyRef(type: 'playlist', id: 'p1', title: 'Road Trip'),
      name: 'Road Trip',
      subtitle: 'someone · 20 songs',
    ),
  ];
}

void recentTests() {
  test('recently played playlists come first, once each', () {
    final ids = playlistIdsFromHistory({
      'items': [
        {
          'context': {'type': 'album', 'uri': 'spotify:album:x'},
        },
        {
          'context': {'type': 'playlist', 'uri': 'spotify:playlist:b'},
        },
        {'context': null},
        {
          'context': {'type': 'playlist', 'uri': 'spotify:playlist:a'},
        },
        {
          'context': {'type': 'playlist', 'uri': 'spotify:playlist:b'},
        },
      ],
    });
    expect(ids, ['b', 'a']);
    SpotifyItem p(String id) => SpotifyItem(
      ref: SpotifyRef(type: 'playlist', id: id, title: id),
      name: id,
      subtitle: '',
    );
    expect(
      recentFirst([p('a'), p('b'), p('c')], ['b', 'zzz']).map((e) => e.name),
      ['b', 'a', 'c'],
    );
  });
}
