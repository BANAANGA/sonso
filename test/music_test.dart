import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/music.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/spotify/spotify_api.dart';
import 'package:sonso/spotify/spotify_auth.dart';
import 'package:sonso/ui/music_page.dart';

void main() {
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
    expect(find.text('Connect Spotify'), findsOneWidget);
  });
}
