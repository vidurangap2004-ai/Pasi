// Part C code-review regression tests: crashes/leaks from malformed
// stored or network data, non-finite numbers, empty/short lists and
// infinite loops. Each test names the bug it guards.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/core/app_state.dart';
import 'package:mylife_os/core/chat_actions.dart';
import 'package:mylife_os/core/control_center.dart';
import 'package:mylife_os/core/dictionary.dart';
import 'package:mylife_os/core/feed.dart';
import 'package:mylife_os/core/games_logic.dart';
import 'package:mylife_os/core/integrations.dart';
import 'package:mylife_os/core/logic.dart';
import 'package:mylife_os/core/mylife_connect.dart';
import 'package:mylife_os/core/reminders.dart';
import 'package:mylife_os/core/report.dart';
import 'package:mylife_os/core/smart.dart';
import 'package:mylife_os/core/stroke_data.dart';
import 'package:mylife_os/core/transport_live.dart';
import 'package:mylife_os/features/generic_module.dart' show TabbedModule;

void main() {
  group('logic: non-finite / string amounts never crash', () {
    test('formatMoney NaN/Infinity shows 0 instead of throwing', () {
      expect(formatMoney(double.nan, 'JPY'), '¥0');
      expect(formatMoney(double.infinity, 'JPY'), '¥0');
      expect(formatMoney(-double.infinity, 'JPY'), '¥0');
    });

    test('finiteAmount coerces strings, rejects non-finite', () {
      expect(finiteAmount('500'), 500);
      expect(finiteAmount('Infinity'), 0);
      expect(finiteAmount(double.nan), 0);
      expect(finiteAmount(null), 0);
      expect(finiteAmount('abc'), 0);
    });

    test('summarizeFinance survives string/NaN amounts from an import', () {
      final s = summarizeFinance([
        {'type': 'income', 'amount': '1000', 'date': '2026-01-01'},
        {'type': 'expense', 'amount': double.nan, 'date': '2026-01-02'},
        {'type': 'expense', 'amount': '250', 'date': '2026-01-03'},
      ]);
      expect(s.income, 1000);
      expect(s.expense, 250);
    });

    test('estimateSalary sanitizes non-finite inputs', () {
      final e = estimateSalary(
        hourlyWage: double.infinity,
        regularHours: double.nan,
      );
      expect(e.gross.isFinite, isTrue);
      expect(e.netEstimate, 0);
    });

    test('SRS ease NaN/Infinity does not throw or run away', () {
      expect(
        nextReviewIntervalDays(10, double.nan, 1),
        inInclusiveRange(1, 3650),
      );
      expect(
        nextReviewIntervalDays(10, double.infinity, 2),
        inInclusiveRange(1, 3650),
      );
      expect(updatedEase(double.nan, 1), 2.5);
      expect(updatedEase(double.infinity, 2), 2.65);
    });

    test('completionRate clamps to 0..1 and handles zero total', () {
      expect(completionRate(5, 0), 0);
      expect(completionRate(15, 10), 1);
      expect(completionRate(-1, 10), 0);
    });

    test('csvEscape quotes carriage returns', () {
      expect(csvEscape('a\rb'), '"a\rb"');
    });
  });

  group('smart/report: corrupt rows', () {
    test('route duration with huge digits does not overflow int.parse', () {
      final insights = smartInsights(
        transactions: const [],
        budgets: const [],
        bills: const [],
        documents: const [],
        studyProgress: const [],
        habits: const [],
        shifts: [
          {
            'employer': 'X',
            'start_at': DateTime.now()
                .add(const Duration(days: 1))
                .toIso8601String(),
          },
        ],
        routes: [
          {'extra': '{"duration":"99999999999999999999999"}'},
        ],
        currency: 'JPY',
      );
      expect(insights, isNotEmpty);
    });

    test('CategoryRemaining with NaN/negative limit has no percent', () {
      expect(
        const CategoryRemaining(
          category: 'Food',
          spent: 100,
          limit: double.nan,
        ).percentUsed,
        isNull,
      );
      expect(
        const CategoryRemaining(
          category: 'Food',
          spent: 100,
          limit: -5,
        ).percentUsed,
        isNull,
      );
      expect(
        const CategoryRemaining(
          category: 'Food',
          spent: double.infinity,
          limit: 100,
        ).percentUsed,
        0,
      );
    });
  });

  group('games_logic: infinite loops / short boards', () {
    test('generateSudoku remove > 81 terminates', () {
      final (puzzle, solution) = generateSudoku(
        remove: 500,
        random: math.Random(1),
      );
      expect(puzzle.expand((r) => r).every((v) => v == 0), isTrue);
      expect(sudokuSolved(solution), isTrue);
    });

    test('Minesweeper more mines than cells / zero board terminates', () {
      final m = Minesweeper(2, 2, 99, random: math.Random(1));
      expect(m.mineCount, 4);
      final z = Minesweeper(0, 0, 5, random: math.Random(1));
      expect(z.rows, 1);
      expect(z.mineCount, 1);
    });

    test('tic-tac-toe / mastermind / 2048 / sudoku short inputs', () {
      expect(ticTacToeWinner(['X']), isNull);
      expect(ticTacToeBestMove(['X'], 'X'), -1);
      expect(mastermindScore([1, 2, 3], [1]), (1, 0));
      expect(
        move2048([
          [2, 2],
          [2],
        ], 0).$3,
        isFalse,
      );
      expect(
        sudokuValid([
          [1, 2],
        ]),
        isFalse,
      );
    });
  });

  group('stroke_data: malformed SVG', () {
    test('parseKanjiVgSvg skips huge/malformed numbers', () {
      const svg =
          '<path id="kvg:00000-s99999999999999999999" d="M1,1"/>'
          '<path id="kvg:00000-s1" d="M2,2"/>'
          '<text transform="matrix(1 0 0 1 1.2.3 4)">1</text>'
          '<text transform="matrix(1 0 0 1 5 6)">2</text>';
      final (paths, numbers) = parseKanjiVgSvg(svg, '00000');
      expect(paths, ['M2,2']);
      expect(numbers, [const Offset(5, 6)]);
    });

    test('parseSvgPath truncated path returns points so far', () {
      expect(parseSvgPath('M 10'), isEmpty);
      expect(parseSvgPath('M 10 10 L 20'), [const Offset(10, 10)]);
      expect(parseSvgPath('M 0 0 C 1 1 2'), [const Offset(0, 0)]);
    });

    test('parseSvgPath curveSteps 0 and non-finite coords', () {
      final pts = parseSvgPath('M 0 0 C 1 1 2 2 3 3', curveSteps: 0);
      expect(pts.every((p) => p.dx.isFinite && p.dy.isFinite), isTrue);
      expect(parseSvgPath('M 1e999 0'), isEmpty);
    });

    test('scoreStrokes with non-finite points returns finite score', () {
      final s = scoreStrokes(
        [
          [const Offset(0, 0), const Offset(10, 10)],
        ],
        [
          [const Offset(double.infinity, 0), const Offset(10, 10)],
        ],
      );
      expect(s.score, inInclusiveRange(0, 100));
    });

    test('StrokeData.load empty char throws IntegrationException', () async {
      await expectLater(
        StrokeData.load(''),
        throwsA(isA<IntegrationException>()),
      );
    });
  });

  group('chat_actions: invalid time / huge amount', () {
    final now = DateTime(2026, 1, 1, 8);
    test('99:99 reminder time is not normalised days later', () {
      final a = parseChatCommand('plan එකක් දාන්න හෙට 99:99ට', now);
      // Either no action or a sane same/next-day time, never +4 days.
      if (a != null) {
        expect(a.when.difference(now).inDays, lessThan(3));
        expect(a.when.hour, lessThan(24));
      }
    });

    test('shift range 99-99 falls back instead of normalising', () {
      final a = parseChatCommand('shift එක දාන්න හෙට 99-99', now);
      expect(a, isNotNull);
      expect(a!.when.hour, inInclusiveRange(0, 23));
      expect(a.when.difference(now).inDays, lessThan(3));
    });

    test('huge digit amount is not Infinity', () {
      final a = parseChatCommand('වියදම ${'9' * 400} කෑම දාන්න', now);
      if (a?.amount != null) expect(a!.amount!.isFinite, isTrue);
    });
  });

  group('network parsers: non-map / non-finite payloads', () {
    test('transport parsers skip non-map elements and string coords', () {
      expect(parseOdptTrainInfoList([42, 'x']), isEmpty);
      expect(parseOdptTrains([null]), isEmpty);
      expect(
        parseOdptStations([
          {'geo:lat': '35.0', 'geo:long': 139.0},
          {'geo:lat': double.infinity, 'geo:long': 139.0},
        ]),
        isEmpty,
      );
      expect(
        NearbyService.parseOverpass(
          {
            'elements': [
              42,
              {'lat': 'x', 'lon': 1},
            ],
          },
          35,
          139,
        ),
        isEmpty,
      );
    });

    test('haversine antipodes / non-finite is finite', () {
      expect(haversineMeters(0, 0, 0, 180).isFinite, isTrue);
      expect(haversineMeters(double.nan, 0, 0, 0), 0);
    });

    test('dictionary parsers skip malformed sub-entries', () {
      expect(parseJmdictWord({'kanji': 'notalist', 'kana': 42}), isNull);
      expect(
        parseTatoeba({
          'data': [
            42,
            {'text': 'hi', 'translations': 'nope'},
          ],
        }).single.japanese,
        'hi',
      );
      expect(DictEntry.fromRow({'id': '1', 'sinhala': 42}).sinhala, isNull);
    });

    test('weather/currency non-finite values are rejected', () {
      final w = parseWeather({
        'current': {
          'temperature_2m': double.infinity,
          'weather_code': double.nan,
        },
      }, 'Tokyo');
      expect(w.temperatureC, 0);
      expect(w.weatherCode, -1);
      const rates = CurrencyRates(
        base: 'JPY',
        rates: {'USD': double.infinity, 'LKR': 2},
        dateLabel: '',
        source: 'test',
      );
      expect(rates.convert(100, 'USD', 'JPY'), isNull);
      expect(rates.convert(double.nan, 'LKR', 'JPY'), isNull);
      expect(rates.convert(100, 'LKR', 'JPY'), 50);
      final parsed = parseErApiRates({
        'rates': {'USD': -1, 'EUR': 0, 'GBP': 2},
      });
      expect(parsed.rates, {'GBP': 2.0});
    });

    test('queue item attempts as string/Infinity does not throw', () {
      final at = DateTime.now().toIso8601String();
      expect(CcQueuedItem.fromJson({'at': at, 'attempts': '3'})!.attempts, 3);
      expect(
        ConnectQueuedItem.fromJson({
          'at': at,
          'id': '1',
          'type': 'x',
          'attempts': double.infinity,
        })!.attempts,
        0,
      );
    });
  });

  group('feed/reminders/db-null', () {
    test('rankFeed NaN interest/usefulness keeps finite scores', () {
      final ranked = rankFeed(
        [
          FeedCard(
            id: '1',
            type: 'word',
            topic: 'jp',
            icon: 'x',
            title: 't',
            body: 'b',
            createdAt: DateTime.now(),
            usefulness: double.nan,
          ),
        ],
        topics: const {},
        interestProfile: const {'jp': double.nan},
        dismissedTopics: const {},
      );
      expect(ranked.single.score.isFinite, isTrue);
    });

    test('FinanceReminders with no DB returns instead of db! crash', () async {
      final app = AppState(); // db == null (failed to open)
      expect(await FinanceReminders.scheduleAll(app), (0, 0));
      await FinanceReminders.checkBudgetAlert(app, 'Food');
    });
  });

  testWidgets('TabbedModule with no tabs does not crash in initState', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: TabbedModule(tabs: [])),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}
