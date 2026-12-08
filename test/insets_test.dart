import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sonso/sonos/models.dart';
import 'package:sonso/sonos/sonos_controller.dart';
import 'package:sonso/ui/home_page.dart';

/// Android 15+ draws apps edge to edge: the last card must still scroll
/// fully above the navigation bar.
void main() {
  testWidgets('last group card clears the navigation bar', (tester) async {
    const navBar = 48.0;
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    tester.view.padding = const FakeViewPadding(top: 90, bottom: navBar * 3);
    tester.view.viewPadding = const FakeViewPadding(
      top: 90,
      bottom: navBar * 3,
    );
    addTearDown(tester.view.reset);

    final c = SonosController();
    addTearDown(c.dispose);
    c.groups = [
      for (var i = 0; i < 8; i++)
        SonosGroup(
          id: 'g$i',
          coordinatorUuid: 'u$i',
          members: [
            SonosSpeaker(uuid: 'u$i', name: 'Room $i', ip: '10.0.0.$i'),
          ],
        ),
    ];

    await tester.pumpWidget(MaterialApp(home: HomePage(controller: c)));
    await tester.dragUntilVisible(
      find.text('Room 7'),
      find.byType(SingleChildScrollView),
      const Offset(0, -300),
    );
    // Scroll as far as it goes.
    await tester.fling(
      find.byType(SingleChildScrollView),
      const Offset(0, -3000),
      3000,
    );
    await tester.pumpAndSettle();

    final screenHeight = tester.view.physicalSize.height / 3;
    final lastCard = tester.getRect(find.byType(Card).last);
    expect(lastCard.bottom, lessThanOrEqualTo(screenHeight - navBar));
  });
}
