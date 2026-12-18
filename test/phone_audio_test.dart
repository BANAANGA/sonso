import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/share/phone_audio.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/other_players.dart';
import 'package:sonso/sonos/sonos_api.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/more_sources.dart';

const _channel = MethodChannel('sonso/phoneaudio');

void _answer(Object? Function(MethodCall) reply) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_channel, (call) async => reply(call));
}

SonosController _controller() {
  final c = SonosController();
  c.groups = [
    SonosGroup(
      id: 'g',
      coordinatorUuid: 'A',
      members: [const SonosSpeaker(uuid: 'A', name: 'Kitchen', ip: '10.0.0.1')],
    ),
  ];
  c.phoneAudio.supported = true;
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => _answer((_) => null));

  test('the speaker gets a WAV stream with escaped details', () {
    final m = SonosApi.streamMetadata('http://10.0.0.5:4000/a.wav?x&y', 'A&B');
    expect(m, contains('<dc:title>A&amp;B</dc:title>'));
    expect(m, contains('protocolInfo="http-get:*:audio/wav:*"'));
    expect(m, contains('http://10.0.0.5:4000/a.wav?x&amp;y'));
    expect(m, contains('audioBroadcast'));
  });

  test('every failure explains itself', () {
    for (final code in ['no-permission', 'declined', 'old-android', null]) {
      expect(phoneAudioMessage(code), isNotEmpty);
    }
    expect(phoneAudioMessage('no-permission'), contains('microphone'));
  });

  test('start passes the speaker and keeps the address', () async {
    MethodCall? asked;
    _answer((call) {
      asked = call;
      return {'url': 'http://10.0.0.5:4000/s.wav'};
    });
    final p = PhoneAudio();
    final url = await p.start(
      speakerIp: '10.0.0.1',
      room: 'Kitchen',
      coordinatorUuid: 'A',
    );
    expect(asked!.method, 'start');
    expect(asked!.arguments, {'speaker': '10.0.0.1', 'room': 'Kitchen'});
    expect(url, 'http://10.0.0.5:4000/s.wav');
    expect(p.on, isTrue);
    expect(p.room, 'Kitchen');
    await p.stop();
    expect(p.on, isFalse);
    expect(p.room, isNull);
  });

  test('a refusal becomes a readable error', () async {
    _answer((_) => {'error': 'declined'});
    final c = _controller();
    addTearDown(c.dispose);
    final err = await c.playPhone(c.groups.first);
    expect(err, phoneAudioMessage('declined'));
    expect(c.phoneAudio.on, isFalse);
  });

  test('other brands cannot play the phone', () async {
    final c = _controller();
    addTearDown(c.dispose);
    c.groups = [
      SonosGroup(
        id: 'b',
        coordinatorUuid: 'X',
        members: [const SonosSpeaker(uuid: 'X', name: 'Node', ip: '10.0.0.9')],
      ),
    ];
    // Not a Sonos: no player of another brand is known for it either, so
    // isSonos is true by brand; give it another brand to check the guard.
    final g = SonosGroup(
      id: 'b',
      coordinatorUuid: 'X',
      members: [
        const SonosSpeaker(
          uuid: 'X',
          name: 'Node',
          ip: '10.0.0.9',
          brand: Brand.bluos,
        ),
      ],
    );
    expect(await c.playPhone(g), contains('only works on Sonos'));
  });

  testWidgets('the view starts and stops', (tester) async {
    final calls = <String>[];
    _answer((call) {
      calls.add(call.method);
      return call.method == 'start'
          ? {'url': 'http://10.0.0.5:4000/s.wav'}
          : null;
    });
    final c = _controller();
    addTearDown(c.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PhoneAudioView(controller: c, group: () => c.groups.first),
        ),
      ),
    );
    expect(find.text('Play this phone on Kitchen'), findsOneWidget);
    expect(find.textContaining('never uses the microphone'), findsOneWidget);
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    // No speaker in tests: Sonso stops recording again and says why.
    expect(calls, ['start', 'stop']);
    expect(find.textContaining('Could not start playback'), findsOneWidget);
    expect(c.phoneAudio.on, isFalse);

    // Playing (as if the speaker took the stream): Stop ends it.
    c.phoneAudio
      ..url = 'http://10.0.0.5:4000/s.wav'
      ..room = 'Kitchen'
      ..coordinatorUuid = 'A'
      ..notifyListeners();
    await tester.pump();
    expect(find.text('This phone plays on Kitchen'), findsOneWidget);
    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(calls.last, 'stop');
    expect(find.text('Play this phone on Kitchen'), findsOneWidget);
  });
}
