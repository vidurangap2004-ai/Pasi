import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/features/study_data.dart';

void main() {
  group('dictionary starter search', () {
    test('Sinhala query finds Japanese word', () {
      final r = searchStarterVocab('වතුර');
      expect(r, isNotEmpty);
      expect(r.first.word, '水');
      expect(r.first.reading, 'みず');
    });

    test('English query finds Japanese word', () {
      final r = searchStarterVocab('water');
      expect(r, isNotEmpty);
      expect(r.first.word, '水');
    });

    test('English query is case-insensitive', () {
      expect(searchStarterVocab('SCHOOL').first.word, '学校');
    });

    test('kana and romaji queries work', () {
      expect(searchStarterVocab('みず').first.word, '水');
      expect(searchStarterVocab('mizu').first.word, '水');
      expect(searchStarterVocab('水').first.si, contains('වතුර'));
    });

    test('Sinhala partial query works', () {
      expect(searchStarterVocab('පාස').map((v) => v.word), contains('学校'));
    });

    test('empty query returns nothing', () {
      expect(searchStarterVocab('  '), isEmpty);
    });
  });
}
