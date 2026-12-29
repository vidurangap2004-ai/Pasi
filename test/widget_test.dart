import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/main.dart';

void main() {
  testWidgets('app shell renders loading then title', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MyLifeApp()));
    // Database opens asynchronously; initial frame shows progress or shell.
    expect(find.byType(MaterialApp), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(Scaffold), findsWidgets);
  });

  testWidgets('home appears even if database init fails', (tester) async {
    // No sqflite plugin in test env: init must finish (ready=true) via
    // error/timeout path and show error screen with Continue, not spin.
    await tester.pumpWidget(const ProviderScope(child: MyLifeApp()));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byType(Scaffold), findsWidgets);
  });

  testWidgets('app shell fits narrow 360dp phone without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: MyLifeApp()));
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(Scaffold), findsWidgets);
  });

  test('17 modules are registered', () {
    expect(modules.length, 17);
    expect(modules.map((m) => m.key).toSet().length, 17);
  });
}
