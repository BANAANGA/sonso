import 'package:http/http.dart' as http;

import '../sonos/music.dart';

final _webLink = RegExp(
  r'open\.spotify\.com/(?:intl-[a-zA-Z-]+/)?(?:user/[^/\s]+/)?(playlist|album|track)/([A-Za-z0-9]{10,})',
);
final _uriLink = RegExp(r'spotify:(playlist|album|track):([A-Za-z0-9]{10,})');
final _shortLink = RegExp(
  r'https?://(?:spotify\.link|spoti\.fi)/[A-Za-z0-9_-]+',
);

/// Finds a Spotify playlist, album or song in text, e.g. what the Spotify
/// app shares: "Check this out https://open.spotify.com/playlist/37i9...?si=…".
SpotifyRef? parseSpotifyLink(String text) {
  final m = _webLink.firstMatch(text) ?? _uriLink.firstMatch(text);
  if (m == null) return null;
  return SpotifyRef(type: m.group(1)!, id: m.group(2)!);
}

/// Like [parseSpotifyLink], but also follows short links (spotify.link,
/// spoti.fi) to the full open.spotify.com address.
Future<SpotifyRef?> resolveSpotifyLink(String text) async {
  final direct = parseSpotifyLink(text);
  if (direct != null) return direct;
  final short = _shortLink.firstMatch(text)?.group(0);
  if (short == null) return null;

  final client = http.Client();
  try {
    var url = Uri.parse(short);
    for (var i = 0; i < 5; i++) {
      final req = http.Request('GET', url)..followRedirects = false;
      final res = await client.send(req).timeout(const Duration(seconds: 8));
      final location = res.headers['location'];
      await res.stream.drain<void>();
      final found = parseSpotifyLink(location ?? '');
      if (found != null) return found;
      if (location == null) {
        // Some short links answer with a page that contains the real link.
        final page = await http.get(url);
        return parseSpotifyLink(page.body);
      }
      url = url.resolve(location);
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

String spotifyTypeLabel(String type) => switch (type) {
  'album' => 'album',
  'track' => 'song',
  _ => 'playlist',
};
