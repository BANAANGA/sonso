import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/other_players.dart';
import 'package:sonso/sonos/sonos_controller.dart';

/// A pretend BluOS player that behaves as the API document describes.
class FakeBlu {
  FakeBlu(this.ip, this.name);
  final String ip;
  final String name;
  int volume = 20;
  int version = 1;
  String state = 'pause';
  int song = 0;
  String extra = '';
  FakeBlu? master;
  final slaves = <FakeBlu>[];
  var _changed = Completer<void>();

  void touch() {
    version++;
    final c = _changed;
    _changed = Completer();
    c.complete();
  }

  String get sync =>
      '<SyncStatus name="$name" etag="s$version" syncStat="$version" '
      'volume="$volume" mute="0">'
      '${master == null ? '' : '<master port="11000">${master!.ip}</master>'}'
      '${slaves.map((s) => '<slave id="${s.ip}" port="11000"/>').join()}'
      '</SyncStatus>';

  String get status {
    final m = master ?? this;
    return '<status etag="t${m.version}"><state>${m.state}</state>'
        '<title1>Song ${m.song}</title1><title2>Band</title2>'
        '<song>${m.song}</song><secs>10</secs><totlen>200</totlen>'
        '<canSeek>1</canSeek><shuffle>0</shuffle><repeat>2</repeat>'
        '<volume>${m.volume}</volume><mute>0</mute>'
        '<syncStat>${m.version}</syncStat>${m.extra}</status>';
  }
}

class FakeHouse {
  FakeHouse(List<FakeBlu> list) : players = {for (final p in list) p.ip: p};
  final Map<String, FakeBlu> players;
  final seen = <String>[];

  http.Client get client => MockClient((r) async {
    final p = players[r.url.host];
    if (p == null || r.url.port != 11000) return http.Response('', 404);
    final q = r.url.queryParameters;
    if (!q.containsKey('etag')) {
      seen.add('${p.name} ${r.url.path}?${r.url.query}');
    }
    switch (r.url.path) {
      case '/SyncStatus' || '/Status':
        final sync = r.url.path == '/SyncStatus';
        if (q['etag'] == '${sync ? 's' : 't'}${p.version}') {
          await p._changed.future;
        }
        return http.Response(sync ? p.sync : p.status, 200);
      case '/AddSlave':
        for (final ip in (q['slaves'] ?? q['slave']!).split(',')) {
          final s = players[ip]!;
          s.master = p;
          p.slaves.add(s);
          s.touch();
        }
      case '/RemoveSlave':
        for (final ip in (q['slaves'] ?? q['slave']!).split(',')) {
          final s = players[ip]!;
          s.master = null;
          p.slaves.remove(s);
          s.touch();
        }
      case '/Volume' when q.containsKey('level'):
        p.volume = int.parse(q['level']!);
      case '/Play' when q.containsKey('id'):
        p.song = int.parse(q['id']!);
        p.state = 'play';
      case '/Play':
        p.state = 'play';
      case '/Playlist':
        return http.Response(
          '<playlist length="2"><song id="0" service="Deezer" albumid="7">'
          '<title>Song 0</title><art>Band</art><alb>LP</alb></song>'
          '<song id="1"><title>Song 1</title></song></playlist>',
          200,
        );
    }
    p.touch();
    return http.Response('<ok/>', 200);
  });
}

Future<void> until(bool Function() test) async {
  for (var i = 0; i < 100 && !test(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  expect(test(), isTrue);
}

void main() {
  group('LSDP', () {
    test('asks for players the way the document says', () {
      expect(Lsdp.query(unicast: false), [
        6, 0x4c, 0x53, 0x44, 0x50, 1, 7, 0x51, 2, 0, 1, 0, 3, //
      ]);
      expect(Lsdp.query(unicast: true)[7], 0x52);
    });

    List<int> announce(List<int> records, int count) {
      final body = [
        0x41, 6, 1, 2, 3, 4, 5, 6, 4, 10, 0, 0, 9, count, ...records, //
      ];
      return [6, ...ascii.encode('LSDP'), 1, body.length + 1, ...body];
    }

    List<int> txt(String s) => [s.length, ...ascii.encode(s)];

    test('reads announcements, extra ports included', () {
      expect(Lsdp.parse(announce([0, 1, 0], 1)), {'10.0.0.9'});
      final two = announce([
        0, 1, 2, ...txt('name'), ...txt('Den'), ...txt('port'), ...txt('11000'),
        0, 3, 1, ...txt('port'), ...txt('11010'), //
      ], 2);
      expect(Lsdp.parse(two), {'10.0.0.9', '10.0.0.9:11010'});
    });

    test('ignores servers, other packets and cut off ones', () {
      expect(Lsdp.parse(announce([0, 2, 0], 1)), isEmpty);
      expect(Lsdp.parse(ascii.encode('hello there')), isEmpty);
      expect(Lsdp.parse(const []), isEmpty);
      expect(Lsdp.parse(announce([0, 1, 5, 9], 1)), isEmpty);
      expect(Lsdp.parse(Lsdp.query(unicast: true)), isEmpty);
    });
  });

  group('BluOS', () {
    test('radio can only skip when the player offers it', () async {
      const radio =
          '<status><state>stream</state><title1>Jazz FM</title1>'
          '<streamUrl>x</streamUrl><shuffle>1</shuffle>';
      final s = BluosPlayer.parseStatus('$radio</status>', '10.0.0.1');
      expect(s.playState, PlayState.playing);
      expect(s.track!.canSkip, isFalse);
      expect(s.shuffle, isNull);

      final seen = <String>[];
      final p = BluosPlayer(
        '10.0.0.1',
        'Den',
        MockClient((r) async {
          seen.add('${r.url}');
          return http.Response(
            r.url.path == '/SyncStatus'
                ? '<SyncStatus name="Den"/>'
                : '$radio<actions><action name="back"/><action name="skip" '
                      'url="/Action?service=Slacker&amp;skip=47"/></actions>'
                      '</status>',
            200,
          );
        }),
      );
      expect((await p.status()).track!.canSkip, isTrue);
      seen.clear();
      await p.next();
      await p.previous();
      expect(seen, ['http://10.0.0.1:11000/Action?service=Slacker&skip=47']);
    });

    test('reads its music menu and stays on the player', () async {
      const page =
          '<browse searchKey="Deezer:Search" nextKey="/A?start=30&amp;end=79">'
          '<item text="LP" text2="Band" image="/Artwork?a=1" '
          'browseKey="Deezer:Album?a=x y&amp;b=1" playURL="/Add?id=1&amp;n=%2F">'
          '<contextMenu><item text="Add last" type="addAll-last" '
          'actionURL="/Add?last=1"/><item text="Delete" type="delete" '
          'actionURL="/Delete"/></contextMenu></item>'
          '<category text="Radio" nextKey="more"><item text="Jazz" '
          'playURL="http://evil.example/x"/></category></browse>';
      final seen = <String>[];
      final p = BluosPlayer(
        '10.0.0.1',
        'Den',
        MockClient((r) async {
          seen.add('${r.url}');
          return http.Response(page, 200);
        }),
      );
      final r = await p.browse('Deezer:x y&z');
      expect(seen.single, contains('key=Deezer%3Ax%20y%26z&'));
      expect(r.searchKey, 'Deezer:Search');
      expect(r.nextKey, '/A?start=30&end=79');
      expect(r.items.map((i) => i.title), ['LP', 'Radio', 'Jazz', 'More…']);
      expect(r.items[0].artUrl, 'http://10.0.0.1:11000/Artwork?a=1');
      expect(r.items[0].actions.single.label, 'Add last');
      expect(r.items[1].isHeading, isTrue);
      seen.clear();
      await p.start(r.items[0].play!);
      expect(seen.single, 'http://10.0.0.1:11000/Add?id=1&n=%2F');
      await expectLater(p.start(r.items[2].play!), throwsException);
      expect(seen, hasLength(1));
    });

    test('waits for changes instead of asking every time', () async {
      final den = FakeBlu('10.0.0.1', 'Den');
      final house = FakeHouse([den]);
      final c = SonosController()..httpClient = house.client;
      addTearDown(c.dispose);
      expect(await c.addManualIp(den.ip), isTrue);
      for (var i = 0; i < 5; i++) {
        await c.refresh();
      }
      expect(house.seen.where((s) => s.contains('Status')), hasLength(2));
      // Someone else starts playing: the app hears about it by itself.
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      den
        ..state = 'play'
        ..song = 1
        ..touch();
      await until(
        () => c.stateOf(c.groups.single).playState == PlayState.playing,
      );
      expect(c.stateOf(c.groups.single).track!.title, 'Song 1');
      await c.refresh();
      expect(
        c.stateOf(c.groups.single).track!.position,
        greaterThanOrEqualTo(const Duration(seconds: 10)),
      );
    });

    test('groups, levels volumes and ungroups', () async {
      final den = FakeBlu('10.0.0.1', 'Den');
      final bar = FakeBlu('10.0.0.2', 'Bar')..volume = 40;
      final hall = FakeBlu('10.0.0.3', 'Hall')..volume = 60;
      final house = FakeHouse([den, bar, hall]);
      final c = SonosController()..httpClient = house.client;
      addTearDown(c.dispose);
      for (final p in [den, bar, hall]) {
        await c.addManualIp(p.ip);
      }
      expect(c.groups, hasLength(3));
      expect(c.canGroupAll, isTrue);
      await c.toggleGroupAll();
      expect(c.groups.single.label, 'Den + 2');
      expect(c.allGrouped, isTrue);
      expect(
        house.seen,
        contains('Den /AddSlave?slaves=10.0.0.2,10.0.0.3&ports=11000,11000'),
      );
      var g = c.groups.single;
      expect(c.stateOf(g).volumes.values, [20, 40, 60]);
      expect(c.stateOf(g).groupVolume, 40);
      c.setGroupVolume(g, 50);
      await until(
        () => den.volume == 30 && bar.volume == 50 && hall.volume == 70,
      );
      await c.leaveGroup(g.members.last);
      expect(c.groups.map((g) => g.label), ['Den + 1', 'Hall']);
      g = c.groups.first;
      await c.setGroupMembers(c.groups.last, {
        c.groups.last.coordinatorUuid,
        'bluos:10.0.0.2',
      });
      expect(c.groups.map((g) => g.label), ['Den', 'Hall + 1']);
      await c.ungroupAll();
      expect(c.groups, hasLength(3));
      expect(c.error, isNull);
    });

    test('plays from the queue, seeks and shuffles', () async {
      final den = FakeBlu('10.0.0.1', 'Den');
      final house = FakeHouse([den]);
      final c = SonosController()..httpClient = house.client;
      addTearDown(c.dispose);
      await c.addManualIp(den.ip);
      final g = c.groups.single;
      final q = await c.loadQueue(g);
      expect(q.map((t) => t.title), ['Song 0', 'Song 1']);
      expect(c.stateOf(g).track!.queueNumber, 1);
      expect(await c.playQueueItem(g, 1), isTrue);
      await c.seek(g, const Duration(seconds: 90));
      await c.setPlayMode(g, shuffle: true);
      await c.setPlayMode(g, repeat: true);
      expect(
        house.seen,
        containsAllInOrder([
          'Den /Play?seek=0&id=1',
          'Den /Play?seek=90',
          'Den /Shuffle?state=1',
          'Den /Repeat?state=0',
        ]),
      );
    });

    test('a CI580 shows each of its players', () async {
      final c = SonosController()
        ..findSonos = (() async => <String>{})
        ..findRenderers = (() async => {'10.0.0.1', '10.0.0.1:11010'})
        ..httpClient = MockClient(
          (r) async => r.url.port != 11000 && r.url.port != 11010
              ? http.Response('', 404)
              : http.Response(
                  r.url.path == '/SyncStatus'
                      ? '<SyncStatus name="Zone ${r.url.port}"/>'
                      : '<status/>',
                  200,
                ),
        );
      addTearDown(c.dispose);
      await c.discover();
      expect(c.groups.map((g) => g.label), ['Zone 11000', 'Zone 11010']);
    });
  });

  group('SoundTouch', () {
    const playing =
        '<nowPlaying deviceID="AA" source="SPOTIFY"><ContentItem '
        'source="SPOTIFY"><itemName>Mix</itemName></ContentItem>'
        '<track>Song</track><artist>Band</artist><album>LP</album>'
        '<art artImageStatus="IMAGE_PRESENT">http://x/a.jpg</art>'
        '<time total="180">32</time><playStatus>PLAY_STATE</playStatus>'
        '</nowPlaying>';
    const volume =
        '<volume><targetvolume>30</targetvolume><actualvolume>30'
        '</actualvolume><muteenabled>false</muteenabled></volume>';

    test('reads what is playing, inputs and standby', () {
      final s = SoundTouchPlayer.parseStatus(playing, volume);
      expect(s.playState, PlayState.playing);
      expect(s.track!.title, 'Song');
      expect(s.track!.duration, const Duration(minutes: 3));
      expect((s.volume, s.muted), (30, false));
      final tv = SoundTouchPlayer.parseStatus(
        '<nowPlaying source="PRODUCT"><ContentItem source="PRODUCT" '
        'sourceAccount="TV"/></nowPlaying>',
        volume,
      );
      expect(tv.track!.title, 'TV');
      expect(tv.track!.canSkip, isFalse);
      expect(tv.playState, PlayState.playing);
      final off = SoundTouchPlayer.parseStatus(
        '<nowPlaying source="STANDBY"/>',
        volume,
      );
      expect(off.playState, PlayState.stopped);
      expect(off.track, isNull);
    });

    test('a follower does not claim the group', () {
      const zone =
          '<zone master="AA"><member ipaddress="10.0.0.1">AA</member>'
          '<member ipaddress="10.0.0.2">BB</member></zone>';
      expect(SoundTouchPlayer.parseZone(zone, 'aa'), ['soundtouch:10.0.0.2']);
      expect(SoundTouchPlayer.parseZone(zone, 'BB'), isEmpty);
      expect(SoundTouchPlayer.parseZone('<zone/>', 'BB'), isEmpty);
    });

    test('works as a room: play, presets, bass and groups', () async {
      final posts = <String>[];
      var zone = '<zone/>';
      final c = SonosController()
        ..httpClient = MockClient((r) async {
          final first = r.url.host == '10.0.0.1';
          if (r.url.port != 8090) return http.Response('', 404);
          if (r.method == 'POST') {
            posts.add('${r.url.path} ${r.body}');
            if (r.url.path == '/setZone') {
              zone =
                  '<zone master="AA"><member ipaddress="10.0.0.1">AA</member>'
                  '<member ipaddress="10.0.0.2">BB</member></zone>';
            }
            return http.Response('<status/>', 200);
          }
          return switch (r.url.path) {
            '/info' => http.Response(
              '<info deviceID="${first ? 'AA' : 'BB'}"><name>'
              '${first ? 'Den &amp; Bar' : 'Hall'}</name></info>',
              200,
            ),
            // Older firmware only knows /now_playing.
            '/now_playing' => http.Response(playing, 200),
            '/volume' => http.Response(volume, 200),
            '/getZone' => http.Response(zone, 200),
            '/presets' => http.Response(
              '<presets><preset id="2"><ContentItem><itemName>Jazz</itemName>'
              '</ContentItem></preset></presets>',
              200,
            ),
            '/sources' => http.Response(
              '<sources><sourceItem source="AUX" sourceAccount="AUX" '
              'status="READY">AUX IN</sourceItem><sourceItem source="TUNEIN" '
              'status="READY"/><sourceItem source="BLUETOOTH" '
              'status="UNAVAILABLE"/></sources>',
              200,
            ),
            '/bassCapabilities' => http.Response(
              '<bassCapabilities><bassAvailable>true</bassAvailable>'
              '<bassMin>-9</bassMin><bassMax>0</bassMax></bassCapabilities>',
              200,
            ),
            '/bass' => http.Response(
              '<bass><targetbass>-3</targetbass></bass>',
              200,
            ),
            _ => http.Response('', 404),
          };
        });
      addTearDown(c.dispose);
      expect(await c.addManualIp('10.0.0.1'), isTrue);
      expect(await c.addManualIp('10.0.0.2'), isTrue);
      final g = c.groups.first;
      expect(g.label, 'Den & Bar');
      await c.next(g);
      expect(posts, [
        '/key <key state="press" sender="Gabbo">NEXT_TRACK</key>',
        '/key <key state="release" sender="Gabbo">NEXT_TRACK</key>',
      ]);
      posts.clear();
      await c.toggleMuteGroup(g);
      expect(
        posts.single,
        '/volume <volume>30<muteenabled>true</muteenabled></volume>',
      );
      final menu = await c.browse(g);
      expect(menu.items.map((i) => i.title), [
        'Presets',
        'Jazz',
        'Inputs',
        'AUX IN',
      ]);
      posts.clear();
      await c.startMenuItem(g, menu.items[1].play!);
      await c.startMenuItem(g, menu.items[3].play!);
      expect(posts[0], contains('PRESET_2'));
      expect(
        posts[2],
        '/select <ContentItem source="AUX" sourceAccount="AUX"/>',
      );
      expect(await c.otherBass(g.coordinator), (value: -3, min: -9, max: 0));
      posts.clear();
      await c.toggleGroupAll();
      expect(
        posts.single,
        '/setZone <zone master="AA" senderIPAddress="10.0.0.1">'
        '<member ipaddress="10.0.0.2">BB</member></zone>',
      );
      expect(c.groups.single.label, 'Den & Bar + 1');
    });
  });

  test('different brands are never grouped together', () async {
    final den = FakeBlu('10.0.0.1', 'Den');
    final house = FakeHouse([den]);
    final c = SonosController()..httpClient = house.client;
    addTearDown(c.dispose);
    await c.addManualIp(den.ip);
    expect(c.canGroupAll, isFalse);
    await c.setGroupMembers(c.groups.single, {
      c.groups.single.coordinatorUuid,
      'soundtouch:10.0.0.2',
      'RINCON_1',
    });
    expect(house.seen.where((s) => s.contains('Slave')), isEmpty);
  });
}
