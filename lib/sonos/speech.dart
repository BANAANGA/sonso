import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'soap.dart';

/// Splits [text] into pieces of at most [max] characters, at sentence or word
/// boundaries, because the speech service takes short texts.
List<String> splitSpeech(String text, {int max = 180}) {
  final words = text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  final out = <String>[];
  var cur = '';
  for (final w in words) {
    final next = cur.isEmpty ? w : '$cur $w';
    if (next.length > max && cur.isNotEmpty) {
      out.add(cur);
      cur = w;
    } else {
      cur = next;
    }
    if (RegExp(r'[.!?]$').hasMatch(cur) && cur.length > max ~/ 2) {
      out.add(cur);
      cur = '';
    }
  }
  if (cur.isNotEmpty) out.add(cur);
  return out;
}

/// Speaks a message on a group: the app turns the text into an MP3, serves it
/// on your own network for a moment, and the speaker plays it. Whatever was
/// playing before resumes afterwards.
///
/// The text is turned into speech by Google Translate's voice service
/// (translate.google.com), so the words you type are sent there.
class SpeechAnnouncer {
  const SpeechAnnouncer();

  Future<List<int>> synthesize(String text, String lang) async {
    final bytes = <int>[];
    for (final part in splitSpeech(text)) {
      final res = await http
          .get(
            Uri.https('translate.google.com', '/translate_tts', {
              'ie': 'UTF-8',
              'client': 'tw-ob',
              'tl': lang,
              'q': part,
            }),
            headers: {'User-Agent': 'Mozilla/5.0'},
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw Exception('Speech service error ${res.statusCode}');
      }
      bytes.addAll(res.bodyBytes);
    }
    return bytes;
  }

  /// This computer's address on the same network as [speakerIp].
  static Future<String?> localAddressFor(String speakerIp) async {
    final prefix = speakerIp.split('.').take(3).join('.');
    for (final i in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    )) {
      for (final a in i.addresses) {
        if (a.address.startsWith('$prefix.')) return a.address;
      }
    }
    return null;
  }

  /// Plays [text] on the group with this coordinator. Throws a readable error.
  Future<void> announce(
    String coordinatorIp,
    String text, {
    String lang = 'en',
    int? volume,
  }) async {
    final me = await localAddressFor(coordinatorIp);
    if (me == null) {
      throw 'Could not find this device on the speakers\' network.';
    }
    final mp3 = await synthesize(text, lang);
    if (mp3.isEmpty) throw 'No speech was produced.';

    // What to go back to afterwards.
    final media = await soapCall(
      coordinatorIp,
      SonosService.avTransport,
      'GetMediaInfo',
      {'InstanceID': 0},
    );
    final pos = await soapCall(
      coordinatorIp,
      SonosService.avTransport,
      'GetPositionInfo',
      {'InstanceID': 0},
    );
    final state = await soapCall(
      coordinatorIp,
      SonosService.avTransport,
      'GetTransportInfo',
      {'InstanceID': 0},
    );
    final wasPlaying = state['CurrentTransportState'] == 'PLAYING';

    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    server.listen((req) async {
      req.response.headers.contentType = ContentType('audio', 'mpeg');
      req.response.headers.contentLength = mp3.length;
      req.response.add(mp3);
      await req.response.close();
    });
    try {
      await soapCall(
        coordinatorIp,
        SonosService.avTransport,
        'SetAVTransportURI',
        {
          'InstanceID': 0,
          'CurrentURI': 'http://$me:${server.port}/say.mp3',
          'CurrentURIMetaData': '',
        },
      );
      await soapCall(coordinatorIp, SonosService.avTransport, 'Play', {
        'InstanceID': 0,
        'Speed': 1,
      });
      // Wait for it to finish (or give up after a while).
      await Future<void>.delayed(const Duration(seconds: 2));
      for (var i = 0; i < 90; i++) {
        final s = await soapCall(
          coordinatorIp,
          SonosService.avTransport,
          'GetTransportInfo',
          {'InstanceID': 0},
        );
        if (s['CurrentTransportState'] != 'PLAYING' &&
            s['CurrentTransportState'] != 'TRANSITIONING') {
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    } finally {
      await server.close(force: true);
    }

    // Put things back.
    final uri = media['CurrentURI'] ?? '';
    if (uri.isEmpty) return;
    await soapCall(
      coordinatorIp,
      SonosService.avTransport,
      'SetAVTransportURI',
      {
        'InstanceID': 0,
        'CurrentURI': uri,
        'CurrentURIMetaData': media['CurrentURIMetaData'] ?? '',
      },
    );
    if (uri.startsWith('x-rincon-queue:')) {
      final n = int.tryParse(pos['Track'] ?? '');
      if (n != null && n > 0) {
        await soapCall(coordinatorIp, SonosService.avTransport, 'Seek', {
          'InstanceID': 0,
          'Unit': 'TRACK_NR',
          'Target': n,
        });
        final rel = pos['RelTime'] ?? '';
        if (rel.contains(':')) {
          try {
            await soapCall(coordinatorIp, SonosService.avTransport, 'Seek', {
              'InstanceID': 0,
              'Unit': 'REL_TIME',
              'Target': rel,
            });
          } on SoapException catch (_) {}
        }
      }
    }
    if (wasPlaying) {
      await soapCall(coordinatorIp, SonosService.avTransport, 'Play', {
        'InstanceID': 0,
        'Speed': 1,
      });
    }
  }
}
