import 'package:xml/xml.dart';

import 'library.dart';
import 'models.dart';
import 'soap.dart';

/// A Sonos Favorite (saved in the Sonos app): a playlist, album, radio
/// station, ...
class SonosFavorite {
  const SonosFavorite({
    required this.title,
    required this.description,
    required this.uri,
    required this.metadata,
    this.artUrl,
  });
  final String title;

  /// Where it comes from, e.g. "Spotify" or "Sonos Radio-station".
  final String description;
  final String uri;

  /// DIDL metadata Sonos needs to play [uri].
  final String metadata;
  final String? artUrl;

  /// Containers (playlists, albums) go through the queue; streams (radio)
  /// are played directly.
  bool get isContainer => uri.startsWith('x-rincon-cpcontainer:');
}

/// A Spotify playlist or album to play on Sonos.
class SpotifyRef {
  const SpotifyRef({required this.type, required this.id, this.title = ''});

  /// 'playlist', 'album' or 'track'.
  final String type;
  final String id;
  final String title;

  String get spotifyUri => 'spotify:$type:$id';
}

/// Plays music from Sonos Favorites and Spotify through the Spotify account
/// linked in the Sonos app.
class SonosMusic {
  const SonosMusic._();

  // Sonos "service type" for Spotify: 2311 in Europe, 3079 in the Americas.
  // The one that works is remembered.
  static const _spotifyServiceTypes = [2311, 3079];
  static int? _spotifyServiceType;

  // ---------------- Queue ----------------

  /// The group's play queue (up to [count] tracks), in order.
  static Future<List<TrackInfo>> getQueue(String ip, {int count = 300}) async {
    final out = await soapCall(ip, SonosService.contentDirectory, 'Browse', {
      'ObjectID': 'Q:0',
      'BrowseFlag': 'BrowseDirectChildren',
      'Filter':
          'dc:title,res,dc:creator,upnp:artist,upnp:album,upnp:albumArtURI',
      'StartingIndex': 0,
      'RequestedCount': count,
      'SortCriteria': '',
    });
    return parseQueue(out['Result'] ?? '', ip);
  }

  static List<TrackInfo> parseQueue(String didl, String ip) {
    if (didl.trim().isEmpty) return [];
    final doc = XmlDocument.parse(didl);
    String? field(XmlElement item, String local) => item.childElements
        .where((e) => e.localName == local)
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .firstOrNull;
    return [
      for (final item in doc.findAllElements('item'))
        TrackInfo(
          title: field(item, 'title') ?? 'Untitled',
          artist: field(item, 'creator') ?? field(item, 'artist') ?? '',
          album: field(item, 'album') ?? '',
          artUrl: switch (field(item, 'albumArtURI')) {
            final a? when a.startsWith('/') => 'http://$ip:1400$a',
            final a => a,
          },
        ),
    ];
  }

  /// Plays track [index] (0-based) of the queue.
  static Future<void> playQueueTrack(String ip, String uuid, int index) async {
    await soapCall(ip, SonosService.avTransport, 'SetAVTransportURI', {
      'InstanceID': 0,
      'CurrentURI': 'x-rincon-queue:$uuid#0',
      'CurrentURIMetaData': '',
    });
    await soapCall(ip, SonosService.avTransport, 'Seek', {
      'InstanceID': 0,
      'Unit': 'TRACK_NR',
      'Target': index + 1,
    });
    await _play(ip);
  }

  // ---------------- Favorites ----------------

  static Future<List<SonosFavorite>> getFavorites(String ip) async {
    final out = await soapCall(ip, SonosService.contentDirectory, 'Browse', {
      'ObjectID': 'FV:2',
      'BrowseFlag': 'BrowseDirectChildren',
      'Filter': '*',
      'StartingIndex': 0,
      'RequestedCount': 200,
      'SortCriteria': '',
    });
    return parseFavorites(out['Result'] ?? '', ip);
  }

  static List<SonosFavorite> parseFavorites(String didl, String ip) {
    if (didl.trim().isEmpty) return [];
    final doc = XmlDocument.parse(didl);
    String? field(XmlElement item, String local) => item.childElements
        .where((e) => e.localName == local)
        .map((e) => e.innerText.trim())
        .where((t) => t.isNotEmpty)
        .firstOrNull;

    final favorites = <SonosFavorite>[];
    for (final item in doc.findAllElements('item')) {
      final uri = field(item, 'res');
      // Shortcuts without a playable address (e.g. a "Playlists" folder).
      if (uri == null) continue;
      var art = field(item, 'albumArtURI');
      if (art != null && art.startsWith('/')) art = 'http://$ip:1400$art';
      favorites.add(
        SonosFavorite(
          title: field(item, 'title') ?? 'Untitled',
          description: field(item, 'description') ?? '',
          uri: uri,
          metadata: field(item, 'resMD') ?? '',
          artUrl: art,
        ),
      );
    }
    return favorites;
  }

  static Future<void> playFavorite(
    String coordinatorIp,
    String coordinatorUuid,
    SonosFavorite fav, {
    bool shuffle = false,
  }) async {
    if (fav.isContainer) {
      await _replaceQueueAndPlay(
        coordinatorIp,
        coordinatorUuid,
        fav.uri,
        fav.metadata,
        shuffle: shuffle,
      );
    } else {
      await soapCall(
        coordinatorIp,
        SonosService.avTransport,
        'SetAVTransportURI',
        {
          'InstanceID': 0,
          'CurrentURI': fav.uri,
          'CurrentURIMetaData': fav.metadata,
        },
      );
      await _play(coordinatorIp);
    }
  }

  // ---------------- Spotify ----------------

  static ({String uri, String id, String upnpClass}) spotifyContainer(
    SpotifyRef ref,
  ) {
    final enc = Uri.encodeComponent(ref.spotifyUri);
    return switch (ref.type) {
      'track' => (
        uri: 'x-sonos-spotify:$enc',
        id: '00032020$enc',
        upnpClass: 'object.item.audioItem.musicTrack',
      ),
      'album' => (
        uri: 'x-rincon-cpcontainer:1004206c$enc',
        id: '1004206c$enc',
        upnpClass: 'object.container.album.musicAlbum',
      ),
      _ => (
        uri: 'x-rincon-cpcontainer:1006206c$enc',
        id: '1006206c$enc',
        upnpClass: 'object.container.playlistContainer',
      ),
    };
  }

  static String spotifyMetadata(SpotifyRef ref, int serviceType) {
    final c = spotifyContainer(ref);
    return '<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
        'xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" '
        'xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">'
        '<item id="${c.id}" parentID="" restricted="true">'
        '<dc:title>${xmlEscape(ref.title)}</dc:title>'
        '<upnp:class>${c.upnpClass}</upnp:class>'
        '<desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">'
        'SA_RINCON${serviceType}_X_#Svc$serviceType-0-Token</desc>'
        '</item></DIDL-Lite>';
  }

  /// Replaces the group's queue with a Spotify playlist or album and plays it.
  static Future<void> playSpotify(
    String coordinatorIp,
    String coordinatorUuid,
    SpotifyRef ref, {
    bool shuffle = false,
  }) async {
    final c = spotifyContainer(ref);
    final types = [
      ?_spotifyServiceType,
      ..._spotifyServiceTypes.where((t) => t != _spotifyServiceType),
    ];
    SoapException? last;
    for (final type in types) {
      try {
        await _replaceQueueAndPlay(
          coordinatorIp,
          coordinatorUuid,
          c.uri,
          spotifyMetadata(ref, type),
          shuffle: shuffle,
        );
        _spotifyServiceType = type;
        return;
      } on SoapException catch (e) {
        last = e;
      }
    }
    throw last ?? SoapException('AddURIToQueue', 0, '');
  }

  // ---------------- Library ----------------

  /// Replaces the queue with a playlist, album, artist or song from the
  /// speakers' library and plays it.
  static Future<void> playLibraryItem(
    String ip,
    String uuid,
    LibraryItem item, {
    bool shuffle = false,
  }) => _replaceQueueAndPlay(ip, uuid, item.uri!, item.didl, shuffle: shuffle);

  // ---------------- Queue ----------------

  static Future<void> _replaceQueueAndPlay(
    String ip,
    String uuid,
    String uri,
    String metadata, {
    required bool shuffle,
  }) async {
    await soapCall(ip, SonosService.avTransport, 'RemoveAllTracksFromQueue', {
      'InstanceID': 0,
    });
    await soapCall(ip, SonosService.avTransport, 'AddURIToQueue', {
      'InstanceID': 0,
      'EnqueuedURI': uri,
      'EnqueuedURIMetaData': metadata,
      'DesiredFirstTrackNumberEnqueued': 0,
      'EnqueueAsNext': 0,
    });
    await soapCall(ip, SonosService.avTransport, 'SetAVTransportURI', {
      'InstanceID': 0,
      'CurrentURI': 'x-rincon-queue:$uuid#0',
      'CurrentURIMetaData': '',
    });
    await soapCall(ip, SonosService.avTransport, 'SetPlayMode', {
      'InstanceID': 0,
      'NewPlayMode': shuffle ? 'SHUFFLE_NOREPEAT' : 'NORMAL',
    });
    if (!shuffle) {
      await soapCall(ip, SonosService.avTransport, 'Seek', {
        'InstanceID': 0,
        'Unit': 'TRACK_NR',
        'Target': 1,
      });
    }
    await _play(ip);
  }

  static Future<void> _play(String ip) => soapCall(
    ip,
    SonosService.avTransport,
    'Play',
    {'InstanceID': 0, 'Speed': 1},
  );
}
