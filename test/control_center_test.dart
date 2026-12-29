import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/control_center.dart';
import 'package:mylife_os/core/l10n.dart';

void main() {
  group('English-only interface', () {
    test('labels, menus and snackbars are English for any saved language', () {
      for (final lang in ['si', 'ja', 'en', 'xx']) {
        final l = L10n(lang);
        expect(l.lang, 'en');
        expect(l.t('dashboard'), 'Dashboard');
        expect(l.t('planner'), 'Planner');
        expect(l.t('finance'), 'Finance');
        expect(l.t('settings'), 'Settings');
        expect(l.tr('සුරකින ලදී ✓', 'Saved ✓', '保存しました ✓'), 'Saved ✓');
        expect(l.tr('ආපසු', 'Back', '戻る'), 'Back');
      }
      expect(L10n.languages, {'en': 'English'});
    });
  });

  group('Control Center', () {
    late Map<String, String> store;
    late ControlCenter cc;

    setUp(() {
      store = {};
      cc = ControlCenter(
        readSetting: (k) => store[k],
        writeSetting: (k, v) async => store[k] = v,
        now: () => DateTime(2026, 12, 29, 9),
        delay: (_) async {},
      );
    });

    test('error log persists, caps and sanitizes secrets', () async {
      await cc.logError('ai_chat', Exception('failed key=supersecretvalue'));
      final log = cc.errorLog();
      expect(log, hasLength(1));
      expect(log.first.area, 'ai_chat');
      expect(log.first.message, isNot(contains('supersecretvalue')));
      expect(log.first.userEn, isNotEmpty);
      expect(log.first.userSi, isNotEmpty);
    });

    test('auto report queues locally by default, off switch stops it',
        () async {
      expect(cc.autoReportEnabled, isTrue);
      await cc.logError('network', TimeoutException('slow'));
      expect(cc.queuedReports(), hasLength(1));
      expect(cc.queuedReports().first, contains('MyLife OS problem report'));
      expect(cc.queuedReports().first, contains(ControlCenter.appVersion));

      store[ControlCenter.autoReportKey] = 'false';
      await cc.logError('network', TimeoutException('slow again'));
      expect(cc.queuedReports(), hasLength(1)); // no new auto report
      expect(cc.errorLog(), hasLength(2)); // log still kept
    });

    test('user report has description + error summary, no personal data',
        () async {
      await cc.logError('finance', Exception('boom'));
      final report = await cc.queueUserReport('Save button did not work');
      expect(report, contains('Save button did not work'));
      expect(report, contains('[finance]'));
      expect(report, contains('no personal data'));
    });

    test('runNetwork retries then succeeds', () async {
      var calls = 0;
      final result = await cc.runNetwork('test', () async {
        calls++;
        if (calls < 2) throw Exception('network down');
        return 'ok';
      });
      expect(result, 'ok');
      expect(calls, 2);
      expect(cc.errorLog(), isEmpty);
    });

    test('runNetwork failure logs error and queues offline work', () async {
      await expectLater(
        cc.runNetwork(
          'translation',
          () async => throw Exception('SocketException: offline'),
          retries: 0,
          queueType: 'translation',
          queuePayload: {'text': 'hello'},
        ),
        throwsException,
      );
      expect(cc.errorLog(), hasLength(1));
      expect(cc.pendingQueue(), hasLength(1));
      expect(cc.pendingQueue().first.type, 'translation');
    });

    test('offline queue flush removes successes, keeps failures', () async {
      await cc.enqueue('a', {'n': 1});
      await cc.enqueue('b', {'n': 2});
      final done = await cc.flushQueue((item) async => item.type == 'a');
      expect(done, 1);
      expect(cc.pendingQueue(), hasLength(1));
      expect(cc.pendingQueue().first.type, 'b');
      expect(cc.pendingQueue().first.attempts, 1);
    });

    test('user messages are English with a Sinhala line', () {
      final (en, si) = ControlCenter.userMessage(
        TimeoutException('x'),
      );
      expect(en, contains('timed out'));
      expect(si, contains('නැවත උත්සාහ'));
      final (en2, _) = ControlCenter.userMessage(Exception('429 quota'));
      expect(en2, contains('free service limit'));
    });

    test('suggestions carry reasons and dismiss learns', () async {
      final suggestions = cc.suggestions(
        transactions: const [],
        budgets: const [],
        bills: const [],
        pantry: const [
          {'title': 'Rice', 'amount': 0, 'status': 'low'},
        ],
        shopping: const [],
        purchases: const [],
        studyProgress: const [],
        tasks: const [
          {'title': 'Work', 'status': 'pending', 'due_at': '2026-12-29'},
        ],
        currency: 'JPY',
      );
      expect(suggestions, isNotEmpty);
      expect(suggestions.every((s) => s.reason.isNotEmpty), isTrue);
      expect(
        suggestions.any((s) => s.title.contains('Running low')),
        isTrue,
      );
      // Morning plan suggestion (now = 09:00, task today).
      expect(suggestions.first.id, startsWith('morning-plan'));

      await cc.dismissSuggestion(suggestions.first.id);
      final after = cc.suggestions(
        transactions: const [],
        budgets: const [],
        bills: const [],
        pantry: const [],
        shopping: const [],
        purchases: const [],
        studyProgress: const [],
        tasks: const [
          {'title': 'Work', 'status': 'pending', 'due_at': '2026-12-29'},
        ],
        currency: 'JPY',
      );
      expect(after.any((s) => s.id.startsWith('morning-plan')), isFalse);
    });

    test('health check reports problems without hanging', () async {
      final report = await cc.healthCheck(
        databaseOk: false,
        networkProbe: () async => false,
        aiAvailable: true,
      );
      expect(report.hasProblem, isTrue);
      expect(report.needsAttention, isTrue);
      expect(report.items.first.label, 'Database');

      final ok = await cc.healthCheck(
        databaseOk: true,
        networkProbe: () async => true,
        aiAvailable: true,
      );
      expect(ok.needsAttention, isFalse);
    });
  });
}
