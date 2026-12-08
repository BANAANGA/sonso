import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sonso/settings/app_settings.dart';
import 'package:sonso/sonos/music.dart';
import 'package:sonso/spotify/spotify_auth.dart';
import 'package:sonso/spotify/spotify_links.dart';
import 'package:sonso/ui/settings_page.dart';
import 'package:sonso/ui/themes.dart';

void main() {
  group('Spotify links', () {
    test('reads links as the Spotify app shares them', () {
      final p = parseSpotifyLink(
        'Listen to this https://open.spotify.com/playlist/37i9dQZF1DX4qKWGR9z0LI?si=abc123',
      )!;
      expect(p.type, 'playlist');
      expect(p.id, '37i9dQZF1DX4qKWGR9z0LI');

      expect(
        parseSpotifyLink(
          'https://open.spotify.com/intl-nl/album/4LH4d3cOWNNsVw41Gqt2kv',
        )!.type,
        'album',
      );
      final t = parseSpotifyLink('spotify:track:2uFaJJtFpPDc5Pa95XzTvg')!;
      expect(t.type, 'track');
      expect(spotifyTypeLabel(t.type), 'song');
      expect(parseSpotifyLink('https://example.com/playlist/x'), isNull);
      expect(parseSpotifyLink('open.spotify.com/artist/abcdefghijkl'), isNull);
    });

    test('songs use a Sonos track address', () {
      final c = SonosMusic.spotifyContainer(
        const SpotifyRef(type: 'track', id: 'T1abcdefghij'),
      );
      expect(c.uri, 'x-sonos-spotify:spotify%3Atrack%3AT1abcdefghij');
      expect(c.upnpClass, 'object.item.audioItem.musicTrack');
    });
  });

  test('every theme builds in light and dark', () {
    for (final id in AppThemeId.values) {
      for (final b in Brightness.values) {
        final t = buildTheme(id, b);
        final expected = themeInfo[id]!.darkOnly ? Brightness.dark : b;
        expect(t.colorScheme.brightness, expected, reason: '$id $b');
      }
      expect(themeInfo[id], isNotNull);
    }
  });

  testWidgets('settings: pick a theme and set a Spotify Client ID', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Sonso',
      packageName: 'net.sonso.sonso',
      version: '9.9.9',
      buildNumber: '42',
      buildSignature: '',
    );
    tester.view.physicalSize = const Size(900, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = AppSettings();
    final auth = SpotifyAuth();
    addTearDown(settings.dispose);
    addTearDown(auth.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsPage(settings: settings, spotify: auth),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sonso 9.9.9 (build 42)'), findsOneWidget);

    await tester.tap(find.text('Spotify style'));
    await tester.pumpAndSettle();
    expect(settings.theme, AppThemeId.spotify);
    expect(find.text('This theme is always dark'), findsOneWidget);

    await tester.tap(find.text('Use your own Spotify Client ID'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Client ID'),
      '0123456789abcdef0123456789abcdef',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(settings.spotifyClientId, '0123456789abcdef0123456789abcdef');
    expect(auth.clientId, '0123456789abcdef0123456789abcdef');
    expect(auth.usesOwnClientId, isTrue);

    // Settings survive a restart.
    final reloaded = AppSettings();
    addTearDown(reloaded.dispose);
    await reloaded.load();
    expect(reloaded.theme, AppThemeId.spotify);
    expect(reloaded.spotifyClientId, '0123456789abcdef0123456789abcdef');
  });
}
