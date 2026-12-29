import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/features/ai_settings.dart';
import 'package:mylife_os/features/tour.dart';
import 'package:mylife_os/main.dart';

/// v0.9 chat experience: floating Ask Mira pill, always-alive Mira,
/// streaming-like answers, honest App AI labelling.
void main() {
  Future<ProviderContainer> pumpShell(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final app = container.read(appStateProvider);
    app.settings = {
      'language': 'en',
      'currency': 'JPY',
      'theme': 'dark',
      'onboarding_done': 'true',
      'tour_done': 'true',
    };
    app.ready = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Shell()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    return container;
  }

  testWidgets('Ask Mira pill is visible and opens chat instantly', (
    tester,
  ) async {
    await pumpShell(tester);
    expect(find.text('Ask Mira'), findsOneWidget);
    await tester.tap(find.text('Ask Mira'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(AiScreen), findsOneWidget);
    expect(find.textContaining('App AI'), findsWidgets);
    // Pill hides on the AI screen itself.
    expect(find.text('Ask Mira'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('alive Mira animates and thinking Mira pumps', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                MiraMascot(size: 52, alive: true),
                MiraMascot(size: 52, alive: true, thinking: true),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(MiraMascot), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('chat answer streams in and is labelled App AI', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final app = container.read(appStateProvider);
    app.settings = {'language': 'en', 'currency': 'JPY'};
    app.ready = true;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AiScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), 'ආයුබෝවන්');
    await tester.tap(find.byIcon(Icons.send));
    // Typing/thinking appears, then the answer streams word by word.
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('ආයුබෝවන්'), findsWidgets);
    expect(find.textContaining('App AI (on-device)'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
