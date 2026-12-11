import 'package:xml/xml.dart';

import 'soap.dart';

/// A folder or song in the speakers' own library: Sonos playlists and music
/// from a computer or NAS that Sonos has indexed.
class LibraryItem {
  const LibraryItem({
    required this.id,
    required this.title,
    required this.upnpClass,
    required this.isContainer,
    required this.didl,
    this.uri,
    this.subtitle = '',
    this.artUrl,
  });

  /// The Sonos object id, e.g. `SQ:2` or `A:ALBUM/Greatest%20Hits`.
  final String id;
  final String title;
  final String subtitle;
  final String upnpClass;
  final bool isContainer;

  /// The address that goes into the queue, if this can be played.
  final String? uri;
  final String? artUrl;

  /// The item as Sonos described it, ready to send back when queueing it.
  final String didl;

  /// Plain folders ("Artists", "Albums"...) only lead to more items.
  bool get playable => uri != null && upnpClass != 'object.container';
}

const _didlOpen =
    '<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" '
    'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
    'xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" '
    'xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">';

/// Reads the folders and songs out of a ContentDirectory answer.
List<LibraryItem> parseLibrary(String didl, String ip) {
  if (didl.trim().isEmpty) return [];
  final doc = XmlDocument.parse(didl);
  String? field(XmlElement e, String local) => e.childElements
      .where((c) => c.localName == local)
      .map((c) => c.innerText.trim())
      .where((t) => t.isNotEmpty)
      .firstOrNull;
  return [
    for (final e in doc.rootElement.childElements)
      if (e.localName == 'container' || e.localName == 'item')
        LibraryItem(
          id: e.getAttribute('id') ?? '',
          title: field(e, 'title') ?? 'Untitled',
          subtitle: [
            ?field(e, 'creator') ?? field(e, 'artist'),
            ?field(e, 'album'),
          ].join(' · '),
          upnpClass: field(e, 'class') ?? 'object.item',
          isContainer: e.localName == 'container',
          uri: field(e, 'res'),
          artUrl: switch (field(e, 'albumArtURI')) {
            final a? when a.startsWith('/') => 'http://$ip:1400$a',
            final a => a,
          },
          didl: '$_didlOpen${e.toXmlString()}</DIDL-Lite>',
        ),
  ];
}

class SonosLibrary {
  const SonosLibrary._();

  /// Where the library starts: Sonos playlists, and the indexed music
  /// library (Artists, Albums, ...).
  static const roots = [
    (id: 'SQ:', title: 'Sonos playlists'),
    (id: 'A:', title: 'Music library'),
  ];

  static Future<List<LibraryItem>> browse(
    String ip,
    String objectId, {
    int start = 0,
    int count = 300,
  }) async {
    final out = await soapCall(ip, SonosService.contentDirectory, 'Browse', {
      'ObjectID': objectId,
      'BrowseFlag': 'BrowseDirectChildren',
      'Filter': '*',
      'StartingIndex': start,
      'RequestedCount': count,
      'SortCriteria': '',
    });
    return parseLibrary(out['Result'] ?? '', ip);
  }
}
