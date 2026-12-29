import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/dictionary.dart';
import 'package:mylife_os/core/report.dart';

void main() {
  group('Remaining by category', () {
    final tx = [
      {
        'type': 'expense',
        'category': 'Food',
        'amount': 8000,
        'date': '2026-12-05',
      },
      {
        'type': 'expense',
        'category': 'Food',
        'amount': 4000,
        'date': '2026-12-06',
      },
      {
        'type': 'expense',
        'category': 'Rent',
        'amount': 50000,
        'date': '2026-12-01',
      },
      {
        'type': 'income',
        'category': 'Salary',
        'amount': 200000,
        'date': '2026-12-25',
      },
      {
        'type': 'expense',
        'category': 'Food',
        'amount': 9999,
        'date': '2026-11-30',
      },
    ];
    final budgets = [
      {'category': 'Food', 'amount': 10000},
    ];
    test('remaining, percent, over-budget negative, no-budget spent only', () {
      final r = remainingByCategory(
        tx,
        budgets,
        from: DateTime(2026, 12),
        to: DateTime(2026, 12, 31, 23, 59),
      );
      final food = r.firstWhere((c) => c.category == 'Food');
      expect(food.spent, 12000);
      expect(food.remaining, -2000);
      expect(food.percentUsed, 120);
      expect(food.state, 'over');
      final rent = r.firstWhere((c) => c.category == 'Rent');
      expect(rent.limit, isNull);
      expect(rent.remaining, isNull);
      expect(rent.state, 'no-budget');
    });
  });

  group('JMdict parsing + romaji', () {
    test('word fixture', () {
      final e = parseJmdictWord({
        'id': '1000001',
        'kanji': [
          {'common': true, 'text': '水', 'tags': []},
        ],
        'kana': [
          {
            'common': true,
            'text': 'みず',
            'tags': [],
            'appliesToKanji': ['*'],
          },
        ],
        'sense': [
          {
            'partOfSpeech': ['n'],
            'gloss': [
              {'lang': 'eng', 'text': 'water'},
            ],
          },
        ],
      });
      expect(e?.headword, '水');
      expect(e?.romaji, 'mizu');
      expect(e?.glossesEn, ['water']);
      expect(e?.common, isTrue);
    });

    test('romaji digraphs, sokuon, long vowel', () {
      expect(kanaToRomaji('がっこう'), 'gakkou');
      expect(kanaToRomaji('とうきょう'), 'toukyou');
      expect(kanaToRomaji('コーヒー'), 'koohii');
      expect(kanaToRomaji('でんしゃ'), 'densha');
    });

    test('Tatoeba parser filters eng/sin', () {
      final ex = parseTatoeba({
        'data': [
          {
            'text': '水をください。',
            'license': 'CC BY 2.0 FR',
            'owner': 'someone',
            'translations': [
              {'lang': 'eng', 'text': 'Water, please.'},
              {'lang': 'sin', 'text': 'වතුර දෙන්න.'},
              {'lang': 'spa', 'text': 'Agua, por favor.'},
            ],
          },
        ],
      });
      expect(ex.single.english, 'Water, please.');
      expect(ex.single.sinhala, 'වතුර දෙන්න.');
    });
  });

  test('Monthly PDF bytes have %PDF header', () async {
    final regular = await File('assets/fonts/NotoSansSinhala-Regular.ttf')
        .readAsBytes();
    final bold = await File('assets/fonts/NotoSansSinhala-Bold.ttf')
        .readAsBytes();
    final bytes = await buildMonthlyReportPdf(
      month: DateTime(2026, 12),
      currency: 'JPY',
      transactions: [
        {
          'type': 'income',
          'category': 'Salary',
          'title': 'Salary',
          'amount': 200000,
          'date': '2026-12-25',
        },
        {
          'type': 'expense',
          'category': 'Food',
          'title': 'Groceries',
          'amount': 12000,
          'date': '2026-12-05',
        },
      ],
      budgets: [
        {'category': 'Food', 'amount': 10000},
      ],
      balances: {'Cash': 5000, 'Bank': 100000},
      sinhalaRegular: Uint8List.fromList(regular),
      sinhalaBold: Uint8List.fromList(bold),
    );
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
