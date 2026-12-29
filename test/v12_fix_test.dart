import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/features/grammar_lessons.dart';
import 'package:mylife_os/features/study.dart';
import 'package:mylife_os/features/study_data.dart';
import 'package:mylife_os/main.dart';

void main() {
  test('complete N4 core counts, unique, level-separated', () {
    int n(String level, bool Function(Vocab) f) =>
        vocabData.where((v) => v.level == level && f(v)).length;
    final adjN5 = n('N5', (v) => v.type.contains('adjective'));
    final adjN4 = n('N4', (v) => v.type.contains('adjective'));
    final verbN5 = n('N5', (v) => v.type == 'verb');
    final verbN4 = n('N4', (v) => v.type == 'verb');
    // ignore: avoid_print
    print('vocab total=${vocabData.length} '
        'N5=${vocabData.where((v) => v.level == 'N5').length} '
        'N4=${vocabData.where((v) => v.level == 'N4').length} '
        'adj=$adjN5+$adjN4 verb=$verbN5+$verbN4 '
        'grammar=${allGrammarLessons.length} kanji=${kanjiData.length}');
    expect(adjN5, greaterThanOrEqualTo(50));
    expect(adjN4, greaterThanOrEqualTo(50));
    expect(verbN5, greaterThanOrEqualTo(100));
    expect(verbN4, greaterThanOrEqualTo(120));
    expect(vocabData.length, greaterThanOrEqualTo(900));
    expect(allGrammarLessons.length, greaterThanOrEqualTo(100));
    final keys = vocabData.map((v) => '${v.word}|${v.reading}').toSet();
    expect(keys.length, vocabData.length);
    for (final v in vocabData) {
      expect(v.si, isNotEmpty);
      expect(v.en, isNotEmpty);
      expect(v.example, isNotEmpty);
      expect(['N5', 'N4'], contains(v.level));
    }
  });

  test('verb conjugation', () {
    expect(conjugateVerb('かく').te, 'かいて');
    expect(conjugateVerb('のむ').te, 'のんで');
    expect(conjugateVerb('いく').te, 'いって');
    expect(conjugateVerb('たべる').nai, 'たべない');
    expect(conjugateVerb('かえる').masu, 'かえります');
    expect(conjugateVerb('する').potential, 'できる');
    expect(conjugateVerb('くる').nai, 'こない');
    expect(conjugateVerb('はなす').ta, 'はなした');
  });

  testWidgets('error widget is full-width, never narrow column', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Row(children: [
        const SizedBox(width: 200, child: Text('left')),
        Expanded(child: recoverableErrorWidget(FlutterErrorDetails(exception: 'x'))),
      ]),
    ));
    final text = tester.getSize(find.text('Something went wrong. Your data is safe.'));
    expect(text.width, greaterThan(100));
    expect(tester.takeException(), isNull);
  });

  testWidgets('study at small size: no overflow, level filter separate', (tester) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final app = container.read(appStateProvider);
    app.settings = {'language': 'en', 'currency': 'JPY', 'theme': 'dark', 'onboarding_done': 'true', 'tour_done': 'true'};
    app.ready = true;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: StudyScreen())),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    // Quick Study N4 -> grammar N4 only
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('JLPT N4').first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('N4'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back walks module history one by one', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final app = container.read(appStateProvider);
    app.settings = {'language': 'en', 'currency': 'JPY', 'theme': 'dark', 'onboarding_done': 'true', 'tour_done': 'true'};
    app.ready = true;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Shell()),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Planner').last);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Japanese Study').last);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.binding.handlePopRoute(); // back to Planner
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);
    await tester.binding.handlePopRoute(); // back to Dashboard
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byIcon(Icons.arrow_back), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
