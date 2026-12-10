import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/music.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/spotify/spotify_api.dart';
import 'package:sonso/spotify/spotify_auth.dart';
import 'package:sonso/ui/orbit/orbit_home.dart';
import 'package:sonso/ui/themes.dart';

class _Controller extends SonosController {
  final plays = <String>[];
  final regrouped = <String>[];
  @override
  Future<void> loadFavorites() async {}
  @override
  Future<List<TrackInfo>> loadQueue(SonosGroup g) async => const [
    TrackInfo(title: 'Queued Song', artist: 'Band', album: ''),
  ];
  @override
  Future<bool> playSpotify(
    SonosGroup g,
    SpotifyRef ref, {
    bool shuffle = false,
  }) async {
    plays.add('${ref.title} on ${g.coordinator.name}');
    return true;
  }

  @override
  Future<void> leaveGroup(SonosSpeaker sp) async => left.add(sp.name);
  final left = <String>[];

  @override
  Future<void> setGroupMembers(SonosGroup group, Set<String> uuids) async {
    regrouped.add('${group.coordinator.name}: ${(uuids.toList()..sort())}');
  }
}

class _Auth extends SpotifyAuth {
  @override
  bool get loggedIn => true;
}

class _Api extends SpotifyApi {
  _Api(super.auth);
  @override
  Future<List<SpotifyItem>> playlists() async => const [
    SpotifyItem(
      ref: SpotifyRef(type: 'playlist', id: 'p1', title: 'Road Trip'),
      name: 'Road Trip',
      subtitle: 'Demo',
    ),
  ];
  @override
  Future<List<SpotifyItem>> albums() async => const [];
  @override
  Future<String?> displayName() async => 'Demo';
  @override
  Future<List<String>> recentPlaylistIds() async => [];
}

const _a = SonosSpeaker(uuid: 'A', name: 'Kitchen', ip: '10.0.0.1');
const _b = SonosSpeaker(uuid: 'B', name: 'Bedroom', ip: '10.0.0.2');

void main() {
  testWidgets('Orbit: drop music on a room, drop one room on another', (
    t,
  ) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    final c = _Controller();
    addTearDown(c.dispose);
    final ga = SonosGroup(id: 'a', coordinatorUuid: 'A', members: const [_a]);
    final gb = SonosGroup(id: 'b', coordinatorUuid: 'B', members: const [_b]);
    c.groups = [ga, gb];
    final auth = _Auth();
    addTearDown(auth.dispose);

    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(AppThemeId.orbit, Brightness.dark),
        home: OrbitHome(controller: c, spotify: auth, spotifyApi: _Api(auth)),
      ),
    );
    // The orbs spin forever, so settle by hand.
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Kitchen'), findsOneWidget);
    expect(find.text('Bedroom'), findsOneWidget);
    expect(find.byTooltip('Road Trip'), findsOneWidget);

    // Every room has previous, next and queue buttons.
    expect(find.byTooltip('Previous'), findsNWidgets(2));
    expect(find.byTooltip('Next'), findsNWidgets(2));
    await t.tap(find.byTooltip('Queue').first);
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Queued Song'), findsOneWidget);
    await t.tapAt(const Offset(10, 10)); // close the sheet
    await t.pump(const Duration(seconds: 1));

    Future<void> drag(Finder from, Finder to) async {
      final g = await t.startGesture(t.getCenter(from));
      await t.pump(const Duration(milliseconds: 700)); // long press
      await g.moveTo(t.getCenter(to) - const Offset(0, 60));
      await t.pump(const Duration(milliseconds: 100));
      await g.up();
      await t.pump(const Duration(milliseconds: 100));
    }

    await drag(find.byTooltip('Road Trip'), find.text('Kitchen'));
    expect(c.plays, ['Road Trip on Kitchen']);

    await drag(find.text('Bedroom'), find.text('Kitchen'));
    expect(c.regrouped, ['Kitchen: [A, B]']);
  });

  testWidgets('Orbit: a group can be ungrouped', (t) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 2.75;
    addTearDown(t.view.reset);
    final c = _Controller();
    addTearDown(c.dispose);
    c.groups = [
      SonosGroup(id: 'a', coordinatorUuid: 'A', members: const [_a, _b]),
    ];
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(AppThemeId.orbit, Brightness.dark),
        home: OrbitHome(controller: c),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text('Ungroup'));
    await t.pump(const Duration(milliseconds: 100));
    expect(c.regrouped, ['Kitchen: [A]']);

    // Tapping a speaker's dot offers to take just that one out.
    await t.tap(find.byTooltip('Bedroom'));
    await t.pump(const Duration(seconds: 1));
    t.widget<PopupMenuItem<void>>(find.byType(PopupMenuItem<void>)).onTap!();
    await t.pump(const Duration(milliseconds: 400));
    expect(c.left, ['Bedroom']);
  });
}
