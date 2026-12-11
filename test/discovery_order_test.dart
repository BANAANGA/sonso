import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/home_page.dart';

void main() {
  test('Sonos speakers do not wait for the search for other brands', () async {
    final others = Completer<Set<String>>();
    final c = SonosController()
      ..findSonos = (() async => {'127.0.0.1'})
      ..findRenderers = () => others.future;
    addTearDown(c.dispose);
    final done = c.discover();
    expect(c.discovering, isTrue);
    for (var i = 0; i < 100 && c.discovering; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(c.discovering, isFalse);
    expect(others.isCompleted, isFalse);
    others.complete({});
    await done;
  });

  test('a failing search for other brands is ignored', () async {
    final c = SonosController()
      ..findSonos = (() async => <String>{})
      ..findRenderers = () async => throw Exception('no network');
    addTearDown(c.dispose);
    await c.discover();
    expect(c.discovering, isFalse);
    expect(c.error, 'No speakers found on this network.');
  });

  test('other brands are still found without any Sonos', () async {
    final c = SonosController()
      ..findSonos = (() async => <String>{})
      ..findRenderers = (() async => {'10.0.0.5'})
      ..httpClient = MockClient(
        (r) async => r.url.path == '/SyncStatus'
            ? http.Response('<SyncStatus name="Den"/>', 200)
            : http.Response('<status><state>play</state></status>', 200),
      );
    addTearDown(c.dispose);
    await c.discover();
    expect(c.groups.single.label, 'Den');
    expect(c.error, isNull);
  });

  testWidgets('says it is searching, not that nothing was found', (t) async {
    final sonos = Completer<Set<String>>();
    final c = SonosController()
      ..findSonos = (() => sonos.future)
      ..findRenderers = () async => <String>{};
    addTearDown(c.dispose);
    final done = c.discover();
    await t.pumpWidget(
      MaterialApp(
        home: ListenableBuilder(
          listenable: c,
          builder: (_, _) => Scaffold(body: NoSpeakersView(controller: c)),
        ),
      ),
    );
    expect(find.text('Searching for speakers…'), findsOneWidget);
    expect(find.textContaining('No speakers found'), findsNothing);
    sonos.complete({});
    await done;
    await t.pump();
    expect(find.textContaining('No speakers found'), findsOneWidget);
  });
}
