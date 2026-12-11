import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/other_players.dart';
import 'package:sonso/sonos/sonos_controller.dart';

const _bluStatus = '''<status etag="x"><state>play</state>
<title1>Song</title1><title2>Band</title2><title3>LP</title3>
<image>/Artwork?service=x</image><volume>35</volume><mute>0</mute></status>''';

void main() {
  test('reads a BluOS status', () {
    final s = BluosPlayer.parseStatus(_bluStatus, '10.0.0.5');
    expect(s.playState, PlayState.playing);
    expect(s.track?.title, 'Song');
    expect(s.track?.artist, 'Band');
    expect(s.track?.artUrl, 'http://10.0.0.5:11000/Artwork?service=x');
    expect(s.volume, 35);
    expect(s.muted, isFalse);
  });

  test('reads a MusicCast status and scales its volume', () {
    final s = MusicCastPlayer.parseStatus(
      {'volume': 40, 'max_volume': 80, 'mute': true, 'input': 'spotify'},
      {
        'playback': 'pause',
        'track': 'Song',
        'artist': 'Band',
        'albumart_url': '/YamahaRemoteControl/AlbumART/a.jpg',
      },
      '10.0.0.6',
    );
    expect(s.playState, PlayState.paused);
    expect(s.volume, 50);
    expect(s.muted, isTrue);
    expect(
      s.track?.artUrl,
      'http://10.0.0.6/YamahaRemoteControl/AlbumART/a.jpg',
    );
  });

  test('recognises BluOS, MusicCast and neither', () async {
    final client = MockClient((r) async {
      if (r.url.host == '10.0.0.5' && r.url.path == '/SyncStatus') {
        return http.Response('<SyncStatus name="Den" volume="10"/>', 200);
      }
      if (r.url.host == '10.0.0.6' && r.url.path.endsWith('getNetworkStatus')) {
        return http.Response(
          '{"response_code":0,"network_name":"Office"}',
          200,
        );
      }
      return http.Response('no', 404);
    });
    expect((await probePlayer('10.0.0.5', client))?.brand, Brand.bluos);
    expect((await probePlayer('10.0.0.5', client))?.name, 'Den');
    expect((await probePlayer('10.0.0.6', client))?.brand, Brand.musiccast);
    expect(await probePlayer('10.0.0.7', client), isNull);
  });

  test('sends the right commands', () async {
    final seen = <String>[];
    final client = MockClient((r) async {
      seen.add(r.url.toString());
      return http.Response(
        r.url.path.endsWith('getStatus') ? '{"max_volume":100}' : '<ok/>',
        200,
      );
    });
    final blu = BluosPlayer('10.0.0.5', 'Den', client);
    await blu.pause();
    await blu.setVolume(40);
    await blu.setMute(true);
    expect(seen, [
      'http://10.0.0.5:11000/Pause',
      'http://10.0.0.5:11000/Volume?level=40&tell_slaves=0',
      'http://10.0.0.5:11000/Volume?mute=1&tell_slaves=0',
    ]);
    seen.clear();
    final yam = MusicCastPlayer('10.0.0.6', 'Office', client);
    await yam.next();
    expect(
      seen.single,
      'http://10.0.0.6/YamahaExtendedControl/v1/netusb/setPlayback?playback=next',
    );
  });

  test('a manually added BluOS speaker shows up as a room and plays', () async {
    final seen = <String>[];
    final c = SonosController()
      ..httpClient = MockClient((r) async {
        seen.add(r.url.path);
        if (r.url.path == '/SyncStatus') {
          return http.Response('<SyncStatus name="Den"/>', 200);
        }
        return http.Response(_bluStatus, 200);
      });
    addTearDown(c.dispose);
    expect(await c.addManualIp('10.0.0.5'), isTrue);
    expect(c.groups.single.label, 'Den');
    expect(c.isSonos(c.groups.single), isFalse);
    final s = c.stateOf(c.groups.single);
    expect(s.track?.title, 'Song');
    expect(s.groupVolume, 35);
    await c.next(c.groups.single);
    expect(seen, contains('/Skip'));
    expect(await c.say(c.groups.single, 'hi'), contains('not a Sonos'));
  });

  test('volume buttons and mute act on the focused room', () async {
    final seen = <String>[];
    final c = SonosController()
      ..httpClient = MockClient((r) async {
        seen.add(r.url.path + r.url.query);
        if (r.url.path == '/SyncStatus') {
          return http.Response('<SyncStatus name="Den"/>', 200);
        }
        return http.Response(_bluStatus, 200);
      });
    addTearDown(c.dispose);
    await c.addManualIp('10.0.0.5');
    final g = c.groups.single;
    c.nudgeVolume(1); // 35 + 3
    expect(c.stateOf(g).volumes[g.coordinatorUuid], 38);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(seen, contains('/Volumelevel=38&tell_slaves=0'));
    expect(c.groupMuted(g), isFalse);
    await c.toggleMuteGroup(g);
    expect(c.groupMuted(g), isTrue);
    expect(seen, contains('/Volumemute=1&tell_slaves=0'));
  });
}
