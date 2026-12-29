import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/features/grammar_lessons.dart';
import 'package:mylife_os/features/study_data.dart';

void main() {
  group('grammar lessons data validity', () {
    test('N5 and N4 core sets exist, no N3-N1', () {
      expect(
        grammarLessons.where((g) => g.level == 'N5').length,
        greaterThanOrEqualTo(25),
      );
      expect(
        grammarLessons.where((g) => g.level == 'N4').length,
        greaterThanOrEqualTo(15),
      );
      expect(
        grammarLessons.every((g) => g.level == 'N5' || g.level == 'N4'),
        isTrue,
      );
    });
    test('every lesson complete with valid quiz', () {
      final ids = <String>{};
      for (final g in grammarLessons) {
        expect(ids.add(g.id), isTrue, reason: 'duplicate ${g.id}');
        for (final f in [
          g.title,
          g.pattern,
          g.meaningEn,
          g.meaningSi,
          g.formation,
          g.exampleJp,
          g.exampleRomaji,
          g.exampleEn,
          g.exampleSi,
          g.quizQuestion,
        ]) {
          expect(f.trim(), isNotEmpty, reason: g.id);
        }
        expect(g.quizOptions.length, greaterThanOrEqualTo(2));
        expect(g.quizAnswer, inInclusiveRange(0, g.quizOptions.length - 1));
        expect(
          g.quizOptions.toSet().length,
          g.quizOptions.length,
          reason: 'duplicate options ${g.id}',
        );
      }
    });
    test('particles and keiyoushi covered', () {
      final titles = grammarLessons.map((g) => g.title).join(' ');
      for (final k in ['は', 'を', 'に', 'へ', 'で', 'と', 'い形容詞', 'な形容詞']) {
        expect(titles, contains(k));
      }
    });
  });

  group('study data audit', () {
    test('no wrong N3-N1 classifications remain', () {
      expect(
        vocabData.every((v) => v.level == 'N5' || v.level == 'N4'),
        isTrue,
      );
      expect(
        kanjiData.every((k) => k.level == 'N5' || k.level == 'N4'),
        isTrue,
      );
      expect(
        grammarData.every((g) => g.level == 'N5' || g.level == 'N4'),
        isTrue,
      );
    });
    test('fixed classifications', () {
      expect(kanjiData.firstWhere((k) => k.char == '駅').level, 'N5');
      expect(
        grammarData.firstWhere((g) => g.pattern.contains('てもいい')).level,
        'N5',
      );
    });
    test('adjectives present both types', () {
      expect(
        vocabData.where((v) => v.type == 'i-adjective').length,
        greaterThanOrEqualTo(10),
      );
      expect(
        vocabData.where((v) => v.type == 'na-adjective').length,
        greaterThanOrEqualTo(10),
      );
    });
    test('no duplicate vocab words', () {
      final words = vocabData.map((v) => v.word).toList();
      expect(words.toSet().length, words.length);
    });
  });

  group('conjugation logic', () {
    test('i-adjective forms', () {
      expect(conjugateAdj('おおきい', AdjType.iAdj, AdjForm.negative), 'おおきくないです');
      expect(conjugateAdj('おおきい', AdjType.iAdj, AdjForm.past), 'おおきかったです');
      expect(conjugateAdj('おおきい', AdjType.iAdj, AdjForm.te), 'おおきくて');
      expect(conjugateAdj('おおきい', AdjType.iAdj, AdjForm.adverbial), 'おおきく');
    });
    test('いい irregular', () {
      expect(conjugateAdj('いい', AdjType.iAdj, AdjForm.negative), 'よくないです');
      expect(conjugateAdj('いい', AdjType.iAdj, AdjForm.past), 'よかったです');
      expect(
        conjugateAdj('かっこいい', AdjType.iAdj, AdjForm.negative),
        'かっこよくないです',
      );
    });
    test('na-adjective forms', () {
      expect(
        conjugateAdj('しずか', AdjType.naAdj, AdjForm.negative),
        'しずかではありません',
      );
      expect(conjugateAdj('しずか', AdjType.naAdj, AdjForm.past), 'しずかでした');
      expect(conjugateAdj('しずか', AdjType.naAdj, AdjForm.te), 'しずかで');
      expect(conjugateAdj('しずか', AdjType.naAdj, AdjForm.adverbial), 'しずかに');
    });
    test('te-form rules and exceptions', () {
      expect(teForm('飲む'), '飲んで');
      expect(teForm('書く'), '書いて');
      expect(teForm('泳ぐ'), '泳いで');
      expect(teForm('話す'), '話して');
      expect(teForm('買う'), '買って');
      expect(teForm('食べる'), '食べて');
      expect(teForm('行く'), '行って');
      expect(teForm('来る'), '来て');
      expect(teForm('する'), 'して');
    });
  });
}
