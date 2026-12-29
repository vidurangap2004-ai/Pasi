import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/main.dart';

/// Regression tests for the black "Something went wrong" screen the
/// user hit when pressing back and when adding an item (v0.7).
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

  testWidgets('visit tabs, open add sheet, back through history: no crash', (
    tester,
  ) async {
    await pumpShell(tester);
    // Visit Planner + Finance so the keep-alive stack holds several
    // module FABs at once (duplicate hero tags used to crash here).
    await tester.tap(find.text('Planner').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Finance').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Japanese Study').last);
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    // System back through the whole history to the dashboard.
    for (var i = 0; i < 3; i++) {
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    // Quick-add sheet opens and dismisses without crashing.
    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    fab.onPressed?.call();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Task'), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.byType(NavigationBar), findsOneWidget);
    // Ask Mira pill Mira is always alive (endless gentle animation),
    // so pump frames instead of settling.
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('pushed route back does not crash with keep-alive FABs', (
    tester,
  ) async {
    await pumpShell(tester);
    await tester.tap(find.text('Planner').last);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Finance').last);
    await tester.pump(const Duration(milliseconds: 600));
    // Push search (PageRoute transition = hero flight territory), back.
    await tester.tap(find.byIcon(Icons.search));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('error screen Retry rebuilds the shell', (tester) async {
    // Simulate the global ErrorWidget with its Retry button.
    final before = shellReset.value;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => recoverableErrorWidget(
            FlutterErrorDetails(exception: Exception('boom')),
          ),
        ),
      ),
    );
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(shellReset.value, before + 1);
  });
}
