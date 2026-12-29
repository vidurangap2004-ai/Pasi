import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/sinhala_ai.dart';
import 'package:mylife_os/features/grammar_lessons.dart';
import 'package:mylife_os/features/study_data.dart';

void main() {
  test('kanji core lists are complete-ish and unique', () {
    final n5 = kanjiData.where((k) => k.level == 'N5').toList();
    final n4 = kanjiData.where((k) => k.level == 'N4').toList();
    expect(n5.length, greaterThanOrEqualTo(100));
    expect(n4.length, greaterThanOrEqualTo(150));
    final chars = kanjiData.map((k) => k.char).toSet();
    expect(chars.length, kanjiData.length, reason: 'no duplicate kanji');
    for (final k in kanjiData) {
      expect(k.en, isNotEmpty);
      expect(k.si, isNotEmpty);
      expect(k.examples, isNotEmpty);
    }
  });

  test('grammar lessons visible count', () {
    expect(grammarLessons.length, greaterThanOrEqualTo(49));
  });

  test('how-to-say Sinhala questions are translation, never stats', () {
    const q = 'ජීවන් වෙනවා කියන්නෙ ජපන්වලින් කොහොමද';
    expect(detectSiIntent(q), SiIntent.translation);
    expect(isTranslationQuestion(q), isTrue);
    final answer = translationAnswerSi(q);
    expect(answer, isNotNull);
    expect(answer, contains('生きる'));
    expect(answer, contains('生活する'));
    expect(answer, isNot(contains('ඉගෙනගත් අයිතම')));
  });

  test('other translation questions', () {
    expect(
      detectSiIntent('වැඩ කරනවා ජපන් වලින් කොහොමද කියන්නේ'),
      SiIntent.translation,
    );
    expect(translationAnswerSi('කනවා කියන්නෙ ජපන්වලින් කොහොමද'),
        contains('食べる'));
    expect(detectSiIntent('how do you say water in japanese'),
        SiIntent.translation);
    // Study progress question still works.
    expect(detectSiIntent('මගේ ජපන් පාඩම් කොහොමද'), SiIntent.studyProgress);
  });
}
