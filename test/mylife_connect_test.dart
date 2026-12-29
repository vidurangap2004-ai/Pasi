import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mylife_os/core/mylife_connect.dart';

void main() {
  group('MyLifeConnect', () {
    late Map<String, String> settings;
    MyLifeConnect make(http.Client client) => MyLifeConnect(
      readSetting: (k) => settings[k],
      writeSetting: (k, v) async => settings[k] = v,
      client: client,
      now: () => DateTime.utc(2026, 12, 29),
      newId: () => 'test-id-1',
    );

    setUp(() => settings = {});

    test('unconfigured: queues locally, sync sends nothing', () async {
      var calls = 0;
      final c = make(
        MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      await c.queueQuestion('ප්‍රශ්නයක්');
      expect(c.queue.length, 1);
      final r = await c.sync();
      expect(r.configured, isFalse);
      expect(calls, 0);
      expect(c.queue.length, 1); // still queued, not lost
    });

    test('non-HTTPS backend URL is rejected', () {
      settings = {
        'connect_backend_url': 'http://example.com',
        'connect_device_token': 'tok',
      };
      final c = make(MockClient((_) async => http.Response('{}', 200)));
      expect(c.backendUrl, isNull);
      expect(c.configured, isFalse);
    });

    test('configured: pushes queue, pulls Muse answers + suggestions',
        () async {
      settings = {
        'connect_backend_url': 'https://mylife-connect.example.workers.dev/',
        'connect_device_token': 'device-secret',
      };
      final seen = <String>[];
      final c = make(
        MockClient((req) async {
          seen.add('${req.method} ${req.url.path}');
          expect(req.headers['authorization'], 'Bearer device-secret');
          if (req.url.path == '/v1/questions') {
            final body = jsonDecode(req.body) as Map;
            expect(body['question'], 'අමාරු ප්‍රශ්නය');
            return http.Response('{"ok":true}', 201);
          }
          if (req.url.path == '/v1/answers') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'server_time': '2026-12-29T12:00:00.000Z',
                'answers': [
                  {
                    'id': 'a1',
                    'question_id': 'test-id-1',
                    'question': 'අමාරු ප්‍රශ්නය',
                    'answer': 'මෙන්න උත්තරය',
                    'created_at': '2026-12-29T11:00:00.000Z',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (req.url.path == '/v1/suggestions') {
            return http.Response(
              jsonEncode({
                'ok': true,
                'suggestions': [
                  {
                    'id': 's1',
                    'title': 'Study tip',
                    'body': 'Review N5 verbs',
                    'reason': 'You asked about verbs',
                    'created_at': '2026-12-29T11:00:00.000Z',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          return http.Response('{}', 404);
        }),
      );
      await c.queueQuestion('අමාරු ප්‍රශ්නය');
      final r = await c.sync();
      expect(r.ok, isTrue);
      expect(r.sent, 1);
      expect(c.queue, isEmpty);
      expect(r.answers.single.answer, 'මෙන්න උත්තරය');
      expect(r.answers.single.sourceLabel, 'Muse');
      expect(r.suggestions.single.title, 'Study tip');
      expect(settings['connect_last_sync'], '2026-12-29T12:00:00.000Z');
      expect(seen, contains('POST /v1/questions'));
    });

    test('server failure keeps queue with attempts, never throws', () async {
      settings = {
        'connect_backend_url': 'https://mylife-connect.example.workers.dev',
        'connect_device_token': 'tok',
      };
      final c = make(
        MockClient((_) async => http.Response('{"ok":false}', 500)),
      );
      await c.queueReport(summary: 'Crash on back', kind: 'crash');
      final r = await c.sync();
      expect(r.ok, isFalse);
      expect(c.queue.length, 1);
      expect(c.queue.single.attempts, 1);
    });

    test('disabled in settings: configured is false', () {
      settings = {
        'connect_backend_url': 'https://mylife-connect.example.workers.dev',
        'connect_device_token': 'tok',
        'connect_enabled': 'false',
      };
      final c = make(MockClient((_) async => http.Response('{}', 200)));
      expect(c.configured, isFalse);
    });
  });
}
