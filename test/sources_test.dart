import 'package:flutter_test/flutter_test.dart';
import 'package:sonso/sonos/library.dart';
import 'package:sonso/sonos/radio.dart';
import 'package:sonso/sonos/speech.dart';

void main() {
  test('parses TuneIn stations and skips artists', () {
    final stations = parseTuneIn({
      'body': [
        {'type': 'link', 'text': 'Artist: X', 'guide_id': 'm1'},
        {
          'children': [
            {
              'type': 'audio',
              'text': 'One Jazz',
              'subtext': 'Now',
              'guide_id': 's328971',
              'bitrate': '128',
              'formats': 'mp3',
            },
          ],
        },
      ],
    });
    expect(stations.single.id, 's328971');
    expect(stations.single.details, 'Now · MP3 128 kbit/s');
    expect(
      SonosRadio.uri(stations.single),
      startsWith('x-sonosapi-stream:s328971'),
    );
  });

  test('parses library folders and playlists', () {
    const didl =
        '<DIDL-Lite xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/" '
        'xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/">'
        '<container id="SQ:2" parentID="SQ:"><dc:title>Mix</dc:title>'
        '<res>file:///x#2</res>'
        '<upnp:class>object.container.playlistContainer</upnp:class>'
        '</container>'
        '<container id="A:ARTIST" parentID="A:"><dc:title>Artists</dc:title>'
        '<upnp:class>object.container</upnp:class></container></DIDL-Lite>';
    final items = parseLibrary(didl, '1.2.3.4');
    expect(items[0].playable, isTrue);
    expect(items[1].playable, isFalse);
    expect(items[1].isContainer, isTrue);
    expect(items[0].didl, contains('SQ:2'));
  });

  test('splits speech into short pieces', () {
    final parts = splitSpeech('word ' * 100, max: 50);
    expect(parts.length, greaterThan(5));
    expect(parts.every((p) => p.length <= 50), isTrue);
    expect(splitSpeech('Hello there.'), ['Hello there.']);
  });
}
