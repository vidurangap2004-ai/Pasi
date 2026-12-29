import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/chat_actions.dart';

void main() {
  final now = DateTime(2026, 12, 29, 18, 0); // Tuesday evening

  group('parseChatCommand', () {
    test('Sinhala expense with category', () {
      final a = parseChatCommand('වියදම 500 කෑම දාන්න', now)!;
      expect(a.kind, ChatActionKind.expense);
      expect(a.amount, 500);
      expect(a.category, 'Food');
      expect(a.table, 'transactions');
      final row = a.toRow();
      expect(row['type'], 'expense');
      expect(row['amount'], 500);
      expect(row['date'], '2026-12-29');
    });

    test('expense with comma amount', () {
      final a = parseChatCommand('වියදම 1,250 ගමන් දාන්න', now)!;
      expect(a.amount, 1250);
      expect(a.category, 'Transport');
    });

    test('English income salary', () {
      final a = parseChatCommand('income 100000 salary', now)!;
      expect(a.kind, ChatActionKind.income);
      expect(a.amount, 100000);
      expect(a.category, 'Salary');
      expect(a.toRow()['type'], 'income');
    });

    test('Sinhala income', () {
      final a = parseChatCommand('ආදායම 50000 දාන්න', now)!;
      expect(a.kind, ChatActionKind.income);
      expect(a.amount, 50000);
    });

    test('plan tomorrow 9', () {
      final a = parseChatCommand('හෙට 9ට plan එකක් දාන්න', now)!;
      expect(a.kind, ChatActionKind.plan);
      expect(a.when, DateTime(2026, 12, 30, 9));
      expect(a.table, 'tasks');
      expect(a.toRow()['status'], 'pending');
    });

    test('plan evening time converts to 17:00', () {
      final a = parseChatCommand('හෙට හවස 5ට plan එකක් දාන්න බෙහෙත් ගන්න', now)!;
      expect(a.when.hour, 17);
      expect(a.title, contains('බෙහෙත්'));
    });

    test('shift tomorrow 9-5', () {
      final a = parseChatCommand('shift එක දාන්න හෙට 9-5', now)!;
      expect(a.kind, ChatActionKind.shift);
      expect(a.when, DateTime(2026, 12, 30, 9));
      expect(a.endWhen, DateTime(2026, 12, 30, 17));
      expect(a.table, 'work_shifts');
    });

    test('shift with wage and employer', () {
      final a = parseChatCommand(
        'shift එක දාන්න හෙට 9:00-17:00 පැයට 1200 Factory',
        now,
      )!;
      expect(a.hourlyWage, 1200);
      expect(a.title, contains('Factory'));
      expect(a.toRow()['hourly_wage'], 1200);
    });

    test('questions are not commands', () {
      expect(parseChatCommand('මේ මාසේ වියදම කීයද?', now), isNull);
      expect(parseChatCommand('අද tasks මොනවද?', now), isNull);
      expect(parseChatCommand('ඊළඟ shift එක කවදාද?', now), isNull);
      expect(parseChatCommand('ජපන් වචනයක් කියන්න', now), isNull);
      expect(parseChatCommand('ආයුබෝවන්', now), isNull);
    });

    test('summary is Sinhala with amount', () {
      final a = parseChatCommand('වියදම 500 කෑම දාන්න', now)!;
      expect(a.summarySi('JPY'), contains('වියදම'));
      expect(a.summarySi('JPY'), contains('500'));
    });
  });

  group('Sinhala test set: typo / mixed / Singlish', () {
    test('Singlish expense', () {
      final a = parseChatCommand('mata viyadama 500 kama dannako', now)!;
      expect(a.kind, ChatActionKind.expense);
      expect(a.amount, 500);
      expect(a.category, 'Food');
    });
    test('mixed plan', () {
      final a = parseChatCommand('heta 9ta plan eka dannako', now);
      // 9ta has no Sinhala ට; Singlish time may not parse, plan still made
      expect(a?.kind, ChatActionKind.plan);
    });
    test('typo expense', () {
      final a = parseChatCommand('වියදන් 750 කෑම දාන්නකො', now)!;
      expect(a.amount, 750);
    });
    test('typo shift', () {
      final a = parseChatCommand('ශිෆ්ට් එක දාන්න හෙට 9-5', now)!;
      expect(a.kind, ChatActionKind.shift);
    });
    test('short mixed income', () {
      final a = parseChatCommand('salary eka 120000 danna', now)!;
      expect(a.kind, ChatActionKind.income);
      expect(a.amount, 120000);
    });
    test('clarification when amount missing', () {
      expect(chatClarification('වියදම දාන්න'), isNotNull);
      expect(chatClarification('viyadama dannako'), isNotNull);
      expect(chatClarification('වියදම 500 කෑම දාන්න'), isNull);
      expect(chatClarification('මේ මාසේ වියදම කීයද?'), isNull);
    });
    test('normalize singlish words', () {
      expect(normalizeChatInput('mata eka dannako'), 'මට එක දාන්න');
    });
  });

  group('saveChatAction confirmation logic', () {
    test('inserts into right table and returns Saved', () async {
      final calls = <(String, Map<String, Object?>)>[];
      final a = parseChatCommand('වියදම 500 කෑම දාන්න', now)!;
      final text = await saveChatAction(
        a,
        insert: (table, row) async {
          calls.add((table, row));
          return 1;
        },
        currency: 'JPY',
      );
      expect(calls.single.$1, 'transactions');
      expect(calls.single.$2['amount'], 500);
      expect(text, startsWith('Saved ✓'));
    });

    test('plan saves to tasks, shift to work_shifts', () async {
      final tables = <String>[];
      Future<int> fake(String t, Map<String, Object?> r) async {
        tables.add(t);
        return 1;
      }

      await saveChatAction(
        parseChatCommand('හෙට 9ට plan එකක් දාන්න', now)!,
        insert: fake,
        currency: 'JPY',
      );
      await saveChatAction(
        parseChatCommand('shift එක දාන්න හෙට 9-5', now)!,
        insert: fake,
        currency: 'JPY',
      );
      expect(tables, ['tasks', 'work_shifts']);
    });

    test('insert failure throws (visible error, never silent)', () async {
      final a = parseChatCommand('වියදම 500 කෑම දාන්න', now)!;
      expect(
        () => saveChatAction(
          a,
          insert: (t, r) async => throw StateError('db full'),
          currency: 'JPY',
        ),
        throwsStateError,
      );
    });
  });
}
