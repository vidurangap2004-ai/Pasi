import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/dictionary.dart';

DictEntry entry({
  String id = '1',
  List<String> kanji = const ['水'],
  List<String> kana = const ['みず'],
  String romaji = 'mizu',
  List<String> glosses = const ['water'],
  bool common = true,
  String? sinhala,
}) => DictEntry(
  id: id,
  kanjiForms: kanji,
  kanaForms: kana,
  romaji: romaji,
  pos: const ['n'],
  glossesEn: glosses,
  common: common,
  sinhala: sinhala,
);

void main() {
  group('parseJmdictWord', () {
    test('parses forms, common flag, POS and English glosses only', () {
      final e = parseJmdictWord({
        'id': '1000001',
        'kanji': [
          {'common': true, 'text': '水'},
          {'common': false, 'text': '水'},
        ],
        'kana': [
          {'common': true, 'text': 'みず'},
        ],
        'sense': [
          {
            'partOfSpeech': ['n', 'n'],
            'gloss': [
              {'lang': 'eng', 'text': 'water'},
              {'lang': 'eng', 'text': 'water'},
              {'lang': 'ger', 'text': 'Wasser'},
              {'lang': 'eng', 'text': ''},
            ],
          },
        ],
      });
      expect(e, isNotNull);
      expect(e!.kanjiForms, ['水']);
      expect(e.kanaForms, ['みず']);
      expect(e.romaji, 'mizu');
      expect(e.pos, ['n']);
      expect(e.glossesEn, ['water']);
      expect(e.common, isTrue);
    });

    test('kana-only word and missing id do not throw', () {
      final e = parseJmdictWord({
        'kana': [
          {'common': false, 'text': 'ありがとう'},
        ],
        'sense': [
          {
            'partOfSpeech': ['int'],
            'gloss': [
              {'lang': 'eng', 'text': 'thank you'},
            ],
          },
        ],
      });
      expect(e!.headword, 'ありがとう');
      expect(e.id, '');
      expect(e.common, isFalse);
    });

    test('malformed sub-entries are skipped, empty word is null', () {
      expect(parseJmdictWord({'kanji': [], 'kana': []}), isNull);
      final e = parseJmdictWord({
        'id': '2',
        'kanji': ['junk', {'text': '山'}],
        'kana': [
          {'text': 'やま'},
        ],
        'sense': [
          'junk',
          {
            'partOfSpeech': ['n'],
            'gloss': ['junk', {'lang': 'eng', 'text': 'mountain'}],
          },
        ],
      });
      expect(e!.headword, '山');
      expect(e.glossesEn, ['mountain']);
    });
  });

  group('normalizeDictQuery / kanji chars', () {
    test('katakana to hiragana, trim, lowercase', () {
      expect(normalizeDictQuery('  ミズ '), 'みず');
      expect(normalizeDictQuery('MIZU'), 'mizu');
      expect(normalizeDictQuery('水'), '水');
    });

    test('kanjiCharsOf keeps kanji + 々, drops kana, de-dupes', () {
      expect(kanjiCharsOf('学校'), ['学', '校']);
      expect(kanjiCharsOf('人々'), ['人', '々']);
      expect(kanjiCharsOf('ありがとう'), isEmpty);
      expect(kanjiCharsOf('水水'), ['水']);
      expect(isKanjiChar('あ'), isFalse);
    });
  });

  group('Sinhala merge from bundled vocab', () {
    const starter = <StarterWord>[
      (word: '水', reading: 'みず', si: 'වතුර'),
      (word: '橋', reading: 'はし', si: 'පාලම'),
      (word: '箸', reading: 'はし', si: 'චොප්ස්ටික්'),
    ];

    test('word+reading match fills Sinhala', () {
      final out = mergeSinhala([entry()], starter);
      expect(out.single.sinhala, 'වතුර');
    });

    test('homophone guard: reading alone never matches', () {
      // 端 (はし, edge) is not in starter vocab; must not inherit
      // 橋/箸 Sinhala just because the reading matches.
      final edge = entry(
        id: '3',
        kanji: ['端'],
        kana: ['はし'],
        romaji: 'hashi',
        glosses: ['edge'],
      );
      expect(sinhalaForEntry(edge, starter), isNull);
      // The right homophone still resolves by written form.
      final bridge = entry(
        id: '4',
        kanji: ['橋'],
        kana: ['はし'],
        romaji: 'hashi',
        glosses: ['bridge'],
      );
      expect(sinhalaForEntry(bridge, starter), 'පාලම');
    });

    test('user-saved Sinhala wins over bundled', () {
      final out = mergeSinhala([entry(sinhala: 'මගේ වචනය')], starter);
      expect(out.single.sinhala, 'මගේ වචනය');
    });

    test('alternate kanji form can match', () {
      final e = entry(kanji: ['みず', '水']);
      expect(sinhalaForEntry(e, starter), 'වතුර');
    });
  });

  group('search ranking', () {
    test('exact JP > exact romaji/EN > prefix > substring', () {
      final exact = entry(id: 'a');
      final prefix = entry(
        id: 'b',
        kanji: ['水泳'],
        kana: ['すいえい'],
        romaji: 'suiei',
        glosses: ['swimming'],
      );
      final substring = entry(
        id: 'c',
        kanji: ['飲み水'],
        kana: ['のみみず'],
        romaji: 'nomimizu',
        glosses: ['drinking water'],
      );
      final ranked = rankDictResults([substring, prefix, exact], '水');
      expect(ranked.first.id, 'a');
      expect(ranked.last.id, 'c');

      expect(dictMatchScore(exact, 'mizu'), 1);
      expect(dictMatchScore(exact, 'water'), 1);
      expect(dictMatchScore(exact, 'みず'), 0);
      expect(dictMatchScore(exact, 'ミズ'), 0);
      expect(dictMatchScore(substring, 'water'), 5);
    });

    test('Sinhala exact ranks high; dedupe keeps richer entry', () {
      final plain = entry(id: 'x');
      final rich = entry(id: 'y', sinhala: 'වතුර');
      final ranked = rankDictResults([plain, rich], 'වතුර');
      expect(ranked, hasLength(1));
      expect(ranked.single.sinhala, 'වතුර');
      expect(dictMatchScore(rich, 'වතුර'), 1);
    });

    test('common wins within same score', () {
      final rare = entry(
        id: 'r',
        kanji: ['水田'],
        kana: ['すいでん'],
        romaji: 'suiden',
        glosses: ['paddy field'],
        common: false,
      );
      final common = entry(
        id: 'k',
        kanji: ['水道'],
        kana: ['すいどう'],
        romaji: 'suidou',
        glosses: ['water supply'],
      );
      final ranked = rankDictResults([rare, common], '水');
      expect(ranked.first.id, 'k');
    });
  });

  group('pack options / asset picking', () {
    test('labels are approx and honest', () {
      expect(dictPackOptions, hasLength(2));
      expect(dictPackOptions.first.approxLabel, contains('approx'));
      expect(dictPackOptions.first.approxWords, inInclusiveRange(15000, 30000));
      expect(dictPackOptions.last.approxWords, greaterThan(150000));
      expect(
        dictPackOptions.last.approxDownloadMb,
        greaterThan(dictPackOptions.first.approxDownloadMb),
      );
    });

    test('pickJmdictAssetName avoids common/examples for full', () {
      const names = [
        'jmdict-eng-common-3.6.2.json.zip',
        'jmdict-examples-eng-3.6.2.json.zip',
        'jmdict-eng-3.6.2.json.zip',
        'jmdict-all-3.6.2.json.zip',
        'kanjidic2-en-3.6.2.json.zip',
      ];
      expect(
        pickJmdictAssetName(names, commonOnly: true),
        'jmdict-eng-common-3.6.2.json.zip',
      );
      expect(
        pickJmdictAssetName(names, commonOnly: false),
        'jmdict-eng-3.6.2.json.zip',
      );
      expect(pickJmdictAssetName(const [], commonOnly: true), isNull);
    });

    test('formatApproxBytes', () {
      expect(formatApproxBytes(0), '');
      expect(formatApproxBytes(840 * 1024), '840 KB');
      expect(formatApproxBytes(1572864), '~1.5 MB');
      expect(formatApproxBytes(11 * 1024 * 1024), '~11 MB');
    });
  });
}
