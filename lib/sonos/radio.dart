import 'dart:convert';

import 'package:http/http.dart' as http;

import 'soap.dart';

/// An internet radio station from TuneIn.
class RadioStation {
  const RadioStation({
    required this.id,
    required this.name,
    this.description = '',
    this.imageUrl,
    this.bitrate,
    this.format,
  });

  /// TuneIn's id, like `s328971`.
  final String id;
  final String name;
  final String description;
  final String? imageUrl;
  final int? bitrate;
  final String? format;

  String get details => [
    if (description.isNotEmpty) description,
    if (bitrate != null || format != null)
      [
        if (format != null) format!.toUpperCase(),
        if (bitrate != null) '$bitrate kbit/s',
      ].join(' '),
  ].join(' · ');
}

/// Reads stations out of a TuneIn search answer (`render=json`).
List<RadioStation> parseTuneIn(Map<String, dynamic> json) {
  Iterable<Map> walk(List body) sync* {
    for (final o in body.whereType<Map>()) {
      final kids = o['children'];
      if (kids is List) {
        yield* walk(kids);
      } else {
        yield o;
      }
    }
  }

  return [
    for (final o in walk(json['body'] as List? ?? []))
      if (o['type'] == 'audio' &&
          (o['guide_id'] as String?)?.startsWith('s') == true)
        RadioStation(
          id: o['guide_id'] as String,
          name: o['text'] as String? ?? 'Station',
          description: o['subtext'] as String? ?? '',
          imageUrl: o['image'] as String?,
          bitrate: int.tryParse('${o['bitrate'] ?? ''}'),
          format: o['formats'] as String?,
        ),
  ];
}

/// Searches TuneIn's public directory. The search words go to TuneIn
/// (opml.radiotime.com); nothing else is sent.
class TuneInApi {
  const TuneInApi();

  Future<List<RadioStation>> search(String query) async {
    final res = await http
        .get(
          Uri.https('opml.radiotime.com', '/Search.ashx', {
            'query': query,
            'render': 'json',
            'types': 'station',
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) {
      throw Exception('TuneIn error ${res.statusCode}');
    }
    return parseTuneIn(jsonDecode(res.body) as Map<String, dynamic>);
  }
}

/// Playing TuneIn stations: the speakers fetch the stream themselves.
class SonosRadio {
  const SonosRadio._();

  static String uri(RadioStation s) =>
      'x-sonosapi-stream:${s.id}?sid=254&flags=8224&sn=0';

  static String metadata(RadioStation s) =>
      '<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" '
      'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
      'xmlns:r="urn:schemas-rinconnetworks-com:metadata-1-0/" '
      'xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">'
      '<item id="F00092020${s.id}" parentID="L" restricted="true">'
      '<dc:title>${xmlEscape(s.name)}</dc:title>'
      '<upnp:class>object.item.audioItem.audioBroadcast</upnp:class>'
      '<desc id="cdudn" nameSpace="urn:schemas-rinconnetworks-com:metadata-1-0/">'
      'SA_RINCON65031_</desc></item></DIDL-Lite>';

  static Future<void> play(String coordinatorIp, RadioStation s) async {
    await soapCall(
      coordinatorIp,
      SonosService.avTransport,
      'SetAVTransportURI',
      {
        'InstanceID': 0,
        'CurrentURI': uri(s),
        'CurrentURIMetaData': metadata(s),
      },
    );
    await soapCall(coordinatorIp, SonosService.avTransport, 'Play', {
      'InstanceID': 0,
      'Speed': 1,
    });
  }
}
