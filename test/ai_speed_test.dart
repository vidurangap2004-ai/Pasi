import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/ai_chain.dart';
import 'package:mylife_os/core/chat_actions.dart';

void main() {
  group('v1.0 AI race', () {
    test('fastest good answer wins', () async {
      final chain = AiChain(cooldowns: {}, saveCooldown: (_, _) async {});
      final r = await chain.race([
        AiAttempt('slow', 'Slow', () async {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          return 'හෙමින් උත්තරය';
        }),
        AiAttempt('fast', 'Fast', () async {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return 'ඉක්මන් උත්තරය';
        }),
      ], requireSinhala: true);
      expect(r!.providerId, 'fast');
    });
    test('english answer is weak fallback, sinhala wins', () async {
      final chain = AiChain(cooldowns: {}, saveCooldown: (_, _) async {});
      final r = await chain.race([
        AiAttempt('en', 'EN', () async => 'English only answer here'),
        AiAttempt('si', 'SI', () async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return 'මේක සිංහල උත්තරයක්';
        }),
      ], requireSinhala: true);
      expect(r!.providerId, 'si');
    });
    test('all fail returns null', () async {
      final chain = AiChain(cooldowns: {}, saveCooldown: (_, _) async {});
      final r = await chain.race([
        AiAttempt('a', 'A', () async => throw Exception('x')),
      ]);
      expect(r, isNull);
    });
  });

  group('v1.0 chat actions', () {
    final now = DateTime(2026, 12, 29, 18);
    test('note', () {
      final a = parseChatCommand('සටහනක් දාන්න හෙට බෙහෙත් ගන්න', now);
      expect(a!.kind, ChatActionKind.note);
      expect(a.table, 'library_items');
    });
    test('shopping', () {
      final a = parseChatCommand('සාප්පු ලැයිස්තුවට කිරි දාන්න', now);
      expect(a!.kind, ChatActionKind.shopping);
      expect(a.title, contains('කිරි'));
    });
    test('reminder', () {
      final a = parseChatCommand('හෙට උදේ 9ට මතක් කරන්න බෙහෙත් බොන්න', now);
      expect(a!.kind, ChatActionKind.reminder);
      expect(a.when.day, 30);
      expect(a.when.hour, 9);
    });
    test('delete expense', () {
      final a = parseChatCommand('අන්තිම වියදම මකන්න', now);
      expect(a!.kind, ChatActionKind.deleteExpense);
    });
    test('edit expense amount', () {
      final a = parseChatCommand('වියදම වෙනස් කරන්න 800', now);
      expect(a!.kind, ChatActionKind.editExpense);
      expect(a.amount, 800);
    });
  });
}
