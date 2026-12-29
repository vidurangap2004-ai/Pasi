import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/features/grammar_lessons.dart';
import 'package:mylife_os/features/stroke_practice.dart';
import 'package:mylife_os/features/study.dart';
import 'package:mylife_os/features/study_data.dart';

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(320, 700);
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
      child: MaterialApp(home: Scaffold(body: child)),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  test('syllabus counts come from the real data, targets cumulative', () {
    final rows = syllabusChecklist();
    expect(rows.map((r) => r.level), ['N5', 'N4']);
    for (final r in rows) {
      expect(
        r.vocab,
        vocabData.where((v) => v.level == r.level).length,
      );
      expect(
        r.adjectives,
        vocabData
            .where((v) => v.level == r.level && v.type.contains('adjective'))
            .length,
      );
      expect(
        r.verbs,
        vocabData.where((v) => v.level == r.level && v.type == 'verb').length,
      );
      expect(
        r.grammar,
        allGrammarLessons.where((g) => g.level == r.level).length,
      );
      expect(r.kanji, kanjiData.where((k) => k.level == r.level).length);
      // Adjectives/verbs are subsets of vocabulary, never extra items.
      expect(r.adjectives + r.verbs, lessThanOrEqualTo(r.vocab));
    }
    final n5 = rows.first, n4 = rows.last;
    expect((n5.vocabTarget, n5.grammarTarget, n5.kanjiTarget), (800, 100, 100));
    expect(
      (n4.vocabTarget, n4.grammarTarget, n4.kanjiTarget),
      (1500, 180, 300),
    );
    expect(n4.cumulativeVocab, n5.vocab + n4.vocab);
    expect(n4.cumulativeGrammar, n5.grammar + n4.grammar);
    expect(n4.cumulativeKanji, kanjiData.length);
    expect(kanjiData.length, 320);
  });

  test('kanjiInfoFor resolves every listed kanji, honest null otherwise', () {
    for (final k in kanjiData) {
      expect(kanjiInfoFor(k.char), same(k));
    }
    expect(kanjiInfoFor('日')!.examples, isNotEmpty);
    expect(kanjiInfoFor('あ'), isNull); // kana, not in kanjiData
    expect(kanjiInfoFor('鬱'), isNull); // beyond the N5/N4 list
  });

  testWidgets('stroke practice at 320px: info, filter, draw, undo, clear',
      (tester) async {
    await _pump(tester, const StrokePractice(initialChar: '日'));
    // Bundled stroke asset loads over real async IO in tests.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    // Readings, both meanings and an example word from kanjiData.
    final info = kanjiInfoFor('日')!;
    expect(find.textContaining('On-yomi: ${info.onYomi}'), findsOneWidget);
    expect(find.textContaining(info.si), findsWidgets);
    expect(find.textContaining(info.en), findsWidgets);
    expect(find.textContaining(info.examples), findsWidgets);
    // Compact level filter instead of 320 chips at once.
    expect(find.text('N5 (141)'), findsOneWidget);
    expect(find.text('N4 (179)'), findsOneWidget);
    expect(find.text('All (320)'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('N4 (179)'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    final firstN4 = kanjiData.firstWhere((k) => k.level == 'N4').char;
    expect(find.text(firstN4), findsWidgets);
    expect(tester.takeException(), isNull);

    // Scroll to the canvas and draw with a finger-like gesture.
    // Taller viewport (still 320 wide) so canvas + buttons are built.
    tester.view.physicalSize = const Size(320, 1200);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('draw with your finger'), findsOneWidget);
    final canvas = find.byType(AspectRatio).last;
    final start = tester.getTopLeft(canvas) + const Offset(40, 60);
    final gesture = await tester.startGesture(start);
    await gesture.moveBy(const Offset(35, 15));
    await gesture.moveBy(const Offset(35, 15));
    await gesture.moveBy(const Offset(30, 10));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 300));

    final undo = find.widgetWithText(OutlinedButton, 'Undo');
    await tester.ensureVisible(undo);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<OutlinedButton>(undo).onPressed,
      isNotNull,
      reason: 'drawing a stroke enables Undo',
    );
    await tester.tap(find.text('Check'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Score:'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Check'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Draw the character first'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('kanji tile: long-press and dialog button open practice',
      (tester) async {
    await _pump(tester, const StudyScreen());
    await tester.drag(find.byType(ListView).first, const Offset(0, -320));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('漢'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('一'), findsWidgets);
    expect(tester.takeException(), isNull);

    // Long-press goes straight to writing practice for that kanji.
    await tester.longPress(find.text('一').first);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(StrokePractice), findsOneWidget);
    expect(find.textContaining('On-yomi:'), findsOneWidget);
    expect(find.textContaining('Example word:'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));

    // Tap opens the detail dialog, which also offers practice.
    await tester.tap(find.text('一').first);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Write / Practice'), findsOneWidget);
    await tester.tap(find.text('Write / Practice'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(StrokePractice), findsOneWidget);
    expect(find.textContaining('On-yomi:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown character shows honest fallback, no invented data',
      (tester) async {
    await _pump(tester, const StrokePractice(initialChar: '鬱'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(
      find.textContaining('Not in the built-in N5/N4 list'),
      findsOneWidget,
    );
    expect(find.textContaining('On-yomi:'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('syllabus tab shows counts vs targets at 320px',
      (tester) async {
    await _pump(tester, const StudyScreen());
    final chip = find.widgetWithText(ActionChip, 'Syllabus');
    await tester.scrollUntilVisible(
      chip,
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(chip);
    await tester.pump(const Duration(milliseconds: 2000));

    final rows = syllabusChecklist();
    expect(find.textContaining('no official'), findsWidgets);
    expect(find.text('JLPT N5 syllabus'), findsOneWidget);
    expect(
      find.textContaining(
        '${rows.first.cumulativeVocab} / ~${rows.first.vocabTarget}',
      ),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('JLPT N4 syllabus'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('JLPT N4 syllabus'), findsOneWidget);
    expect(
      find.textContaining(
        '${rows.last.cumulativeKanji} / ~${rows.last.kanjiTarget}',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
