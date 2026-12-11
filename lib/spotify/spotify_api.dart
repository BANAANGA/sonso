import 'dart:convert';

import 'package:http/http.dart' as http;

import '../sonos/music.dart';
import 'spotify_auth.dart';

/// A playlist, album, song or artist on Spotify.
class SpotifyItem {
  const SpotifyItem({
    required this.ref,
    required this.name,
    required this.subtitle,
    this.imageUrl,
  });
  final SpotifyRef ref;
  final String name;
  final String subtitle;
  final String? imageUrl;

  static String? _image(Object? images) {
    if (images is! List || images.isEmpty) return null;
    // Spotify lists the biggest first; the smallest is enough for a list.
    final last = images.last;
    return last is Map ? last['url'] as String? : null;
  }

  static SpotifyItem? fromPlaylist(Map<String, dynamic> p) {
    final id = p['id'] as String?;
    if (id == null) return null;
    final owner = (p['owner'] as Map?)?['display_name'] as String?;
    final tracks =
        (p['tracks'] as Map?)?['total'] ?? (p['items'] as Map?)?['total'];
    return SpotifyItem(
      ref: SpotifyRef(
        type: 'playlist',
        id: id,
        title: p['name'] as String? ?? '',
      ),
      name: p['name'] as String? ?? 'Untitled',
      subtitle: [
        ?owner,
        if (tracks is num) '${tracks.toInt()} songs',
      ].join(' · '),
      imageUrl: _image(p['images']),
    );
  }

  static SpotifyItem? fromTrack(Map<String, dynamic> t) {
    final id = t['id'] as String?;
    if (id == null) return null;
    final artists = (t['artists'] as List? ?? [])
        .map((x) => (x as Map)['name'])
        .whereType<String>()
        .join(', ');
    final album = t['album'] as Map?;
    return SpotifyItem(
      ref: SpotifyRef(type: 'track', id: id, title: t['name'] as String? ?? ''),
      name: t['name'] as String? ?? 'Untitled',
      subtitle: [
        if (artists.isNotEmpty) artists,
        ?album?['name'] as String?,
      ].join(' · '),
      imageUrl: _image(album?['images']),
    );
  }

  /// An artist can't be played, only opened (see [SpotifyApi.artistMusic]).
  static SpotifyItem? fromArtist(Map<String, dynamic> a) {
    final id = a['id'] as String?;
    final name = a['name'] as String?;
    if (id == null || name == null) return null;
    return SpotifyItem(
      ref: SpotifyRef(type: 'artist', id: id, title: name),
      name: name,
      subtitle: 'Artist',
      imageUrl: _image(a['images']),
    );
  }

  /// An album on its artist's page: the year says more than the artist.
  static SpotifyItem? fromArtistAlbum(Map<String, dynamic> a) {
    final item = fromAlbum(a);
    if (item == null) return null;
    final date = a['release_date'] as String? ?? '';
    return SpotifyItem(
      ref: item.ref,
      name: item.name,
      subtitle: [
        if (date.length >= 4) date.substring(0, 4),
        a['album_type'] == 'single' ? 'Single' : 'Album',
      ].join(' · '),
      imageUrl: item.imageUrl,
    );
  }

  static SpotifyItem? fromAlbum(Map<String, dynamic> a) {
    final id = a['id'] as String?;
    if (id == null) return null;
    final artists = (a['artists'] as List? ?? [])
        .map((x) => (x as Map)['name'])
        .whereType<String>()
        .join(', ');
    return SpotifyItem(
      ref: SpotifyRef(type: 'album', id: id, title: a['name'] as String? ?? ''),
      name: a['name'] as String? ?? 'Untitled',
      subtitle: artists,
      imageUrl: _image(a['images']),
    );
  }
}

/// Turns a /v1/search response into artists, songs, albums and playlists.
/// Spotify can return null entries (e.g. removed playlists); those are skipped.
List<SpotifyItem> parseSearch(Map<String, dynamic> r) {
  List<Map<String, dynamic>> items(String key) =>
      ((r[key] as Map?)?['items'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();
  return [
    for (final a in items('artists')) ?SpotifyItem.fromArtist(a),
    for (final t in items('tracks')) ?SpotifyItem.fromTrack(t),
    for (final a in items('albums')) ?SpotifyItem.fromAlbum(a),
    for (final p in items('playlists')) ?SpotifyItem.fromPlaylist(p),
  ];
}

/// The songs in a /v1/search response that really are by the artist with
/// [artistId], not by someone with a similar name.
List<SpotifyItem> songsBy(Map<String, dynamic> r, String artistId) => [
  for (final t
      in ((r['tracks'] as Map?)?['items'] as List? ?? [])
          .whereType<Map<String, dynamic>>())
    if ((t['artists'] as List? ?? []).any(
      (a) => a is Map && a['id'] == artistId,
    ))
      ?SpotifyItem.fromTrack(t),
];

/// Playlist ids in a /v1/me/player/recently-played response, newest first,
/// each once.
List<String> playlistIdsFromHistory(Map<String, dynamic> r) {
  final ids = <String>[];
  for (final item in (r['items'] as List? ?? []).whereType<Map>()) {
    final ctx = item['context'];
    if (ctx is! Map || ctx['type'] != 'playlist') continue;
    final uri = ctx['uri'];
    final id = uri is String ? uri.split(':').last : null;
    if (id != null && id.isNotEmpty && !ids.contains(id)) ids.add(id);
  }
  return ids;
}

/// [all] with the playlists in [recentIds] first, in that order.
List<SpotifyItem> recentFirst(List<SpotifyItem> all, List<String> recentIds) {
  final byId = {for (final p in all) p.ref.id: p};
  return [
    for (final id in recentIds) ?byId[id],
    for (final p in all)
      if (!recentIds.contains(p.ref.id)) p,
  ];
}

class SpotifyApi {
  SpotifyApi(this.auth);
  final SpotifyAuth auth;

  Future<Map<String, dynamic>> _get(Uri uri) async {
    final token = await auth.accessToken();
    final res = await http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (res.statusCode != 200) {
      throw Exception('Spotify error ${res.statusCode}');
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// Follows Spotify's paging until all items are read (max [limit]).
  Future<List<Map<String, dynamic>>> _all(
    String path, {
    int limit = 500,
    int pageSize = 50,
    Map<String, String> query = const {},
  }) async {
    final out = <Map<String, dynamic>>[];
    Uri? next = Uri.https('api.spotify.com', path, {
      'limit': '$pageSize',
      ...query,
    });
    while (next != null && out.length < limit) {
      final page = await _get(next);
      out.addAll(
        (page['items'] as List? ?? []).whereType<Map<String, dynamic>>(),
      );
      final n = page['next'] as String?;
      next = n == null ? null : Uri.parse(n);
    }
    return out;
  }

  Future<List<SpotifyItem>> playlists() async => [
    for (final p in await _all('/v1/me/playlists'))
      ?SpotifyItem.fromPlaylist(p),
  ];

  /// Ids of playlists played recently, newest first. Empty when Spotify
  /// refuses (a login from before this permission existed).
  Future<List<String>> recentPlaylistIds() async {
    try {
      final r = await _get(
        Uri.https('api.spotify.com', '/v1/me/player/recently-played', {
          'limit': '50',
        }),
      );
      return playlistIdsFromHistory(r);
    } catch (_) {
      return [];
    }
  }

  Future<List<SpotifyItem>> albums() async => [
    for (final s in await _all('/v1/me/albums'))
      if (s['album'] is Map<String, dynamic>)
        ?SpotifyItem.fromAlbum(s['album'] as Map<String, dynamic>),
  ];

  /// Searches Spotify's catalog for artists, songs, albums and playlists.
  Future<List<SpotifyItem>> search(String query) async => parseSearch(
    await _get(
      Uri.https('api.spotify.com', '/v1/search', {
        'q': query,
        'type': 'artist,track,album,playlist',
        'limit': '10',
      }),
    ),
  );

  /// Songs by [artist], then their albums and singles. Spotify no longer
  /// offers an artist's top tracks, so the songs come from a search.
  Future<List<SpotifyItem>> artistMusic(SpotifyItem artist) async {
    final name = artist.name.replaceAll('"', ' ');
    final songs =
        _get(
          Uri.https('api.spotify.com', '/v1/search', {
            'q': 'artist:"$name"',
            'type': 'track',
            'limit': '10',
          }),
        ).then(
          (r) => songsBy(r, artist.ref.id),
          // The albums are still worth showing.
          onError: (_) => <SpotifyItem>[],
        );
    final albums = await _all(
      '/v1/artists/${artist.ref.id}/albums',
      limit: 50,
      pageSize: 10,
      query: {'include_groups': 'album,single'},
    );
    return [
      ...await songs,
      for (final a in albums) ?SpotifyItem.fromArtistAlbum(a),
    ];
  }

  Future<String?> displayName() async =>
      (await _get(Uri.https('api.spotify.com', '/v1/me')))['display_name']
          as String?;
}
