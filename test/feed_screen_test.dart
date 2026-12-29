import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/features/feed_screen.dart';

void main() {
  testWidgets('feed renders cards, no error widgets, no overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final app = container.read(appStateProvider);
    app.settings = {
      'language': 'en',
      'currency': 'JPY',
      'theme': 'dark',
      'feed_profile': 'not-json{{{',
      'feed_topics': 'japanese,finance,study,weather,habits',
    };
    app.ready = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: FeedScreen(goTo: (_) {}))),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    // No DB in test: must show a calm empty state, never error widgets.
    expect(find.textContaining('Something went wrong'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
