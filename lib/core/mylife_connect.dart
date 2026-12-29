import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// MyLife Connect client (blueprint §2.2–2.8) — our own backend gateway.
///
/// Honest shape: this is NOT a live connection to Muse. Questions and
/// reports are queued on the phone first (offline-safe), synced to the
/// Cloudflare Worker when a backend URL + device token are configured in
/// Settings, and Muse's answers come back on a later sync, labelled
/// "Muse" in chat. Instant answers still come from the app's own AI.
/// With no backend configured, everything simply stays queued locally
/// and nothing is sent anywhere.
class ConnectQueuedItem {
  const ConnectQueuedItem({
    required this.id,
    required this.type, // question | report | management
    required this.payload,
    required this.at,
    this.attempts = 0,
  });
  final String id;
  final String type;
  final Map<String, Object?> payload;
  final DateTime at;
  final int attempts;

  ConnectQueuedItem bumped() => ConnectQueuedItem(
    id: id,
    type: type,
    payload: payload,
    at: at,
    attempts: attempts + 1,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type,
    'payload': payload,
    'at': at.toIso8601String(),
    'attempts': attempts,
  };

  static ConnectQueuedItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['at'] ?? ''}');
    final id = '${raw['id'] ?? ''}';
    final type = '${raw['type'] ?? ''}';
    if (at == null || id.isEmpty || type.isEmpty) return null;
    final payload = raw['payload'];
    return ConnectQueuedItem(
      id: id,
      type: type,
      payload: payload is Map
          ? payload.cast<String, Object?>()
          : <String, Object?>{},
      at: at,
      attempts: raw['attempts'] is num && (raw['attempts'] as num).isFinite
          ? (raw['attempts'] as num).toInt()
          : int.tryParse('${raw['attempts'] ?? ''}') ?? 0,
    );
  }
}

/// One answer from Muse, synced from the backend.
class ConnectAnswer {
  const ConnectAnswer({
    required this.id,
    required this.questionId,
    required this.question,
    required this.answer,
    required this.createdAt,
  });
  final String id;
  final String questionId;
  final String question;
  final String answer;
  final DateTime createdAt;

  /// Chat label — the answer really came from Muse via the queue.
  String get sourceLabel => 'Muse';

  static ConnectAnswer? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['created_at'] ?? ''}');
    final answer = '${raw['answer'] ?? ''}'.trim();
    if (at == null || answer.isEmpty) return null;
    return ConnectAnswer(
      id: '${raw['id'] ?? ''}',
      questionId: '${raw['question_id'] ?? ''}',
      question: '${raw['question'] ?? ''}',
      answer: answer,
      createdAt: at,
    );
  }
}

class ConnectSuggestion {
  const ConnectSuggestion({
    required this.id,
    required this.title,
    required this.body,
    this.reason,
    required this.createdAt,
  });
  final String id;
  final String title;
  final String body;
  final String? reason;
  final DateTime createdAt;

  static ConnectSuggestion? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['created_at'] ?? ''}');
    final title = '${raw['title'] ?? ''}'.trim();
    if (at == null || title.isEmpty) return null;
    final reason = '${raw['reason'] ?? ''}'.trim();
    return ConnectSuggestion(
      id: '${raw['id'] ?? ''}',
      title: title,
      body: '${raw['body'] ?? ''}',
      reason: reason.isEmpty ? null : reason,
      createdAt: at,
    );
  }
}

class ConnectSyncResult {
  const ConnectSyncResult({
    required this.configured,
    required this.sent,
    required this.answers,
    required this.suggestions,
    this.error,
  });
  final bool configured;
  final int sent;
  final List<ConnectAnswer> answers;
  final List<ConnectSuggestion> suggestions;
  final String? error;
  bool get ok => error == null;
}

class MyLifeConnect {
  MyLifeConnect({
    required String? Function(String key) readSetting,
    required Future<void> Function(String key, String value) writeSetting,
    http.Client? client,
    DateTime Function()? now,
    String Function()? newId,
  }) : _read = readSetting,
       _write = writeSetting,
       _client = client ?? http.Client(),
       _now = now ?? DateTime.now,
       _newId = newId ?? _defaultId;

  final String? Function(String key) _read;
  final Future<void> Function(String key, String value) _write;
  final http.Client _client;
  final DateTime Function() _now;
  final String Function() _newId;

  static const queueKey = 'connect_queue';
  static const lastSyncKey = 'connect_last_sync';
  static const urlKey = 'connect_backend_url';
  static const tokenKey = 'connect_device_token';
  static const enabledKey = 'connect_enabled';
  static const timeout = Duration(seconds: 12);
  static const maxQueue = 100;

  static int _counter = 0;
  static String _defaultId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_counter++}';

  /// Backend URL from Settings; only HTTPS is accepted.
  String? get backendUrl {
    final raw = (_read(urlKey) ?? '').trim().replaceAll(RegExp(r'/+$'), '');
    if (raw.isEmpty) return null;
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return raw;
  }

  String? get deviceToken {
    final raw = (_read(tokenKey) ?? '').trim();
    return raw.isEmpty ? null : raw;
  }

  /// Default ON once configured (user permission), Settings can turn off.
  bool get enabled => _read(enabledKey) != 'false';
  bool get configured => enabled && backendUrl != null && deviceToken != null;

  List<ConnectQueuedItem> get queue {
    try {
      final raw = jsonDecode(_read(queueKey) ?? '[]');
      if (raw is! List) return const [];
      return raw
          .map(ConnectQueuedItem.fromJson)
          .whereType<ConnectQueuedItem>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveQueue(List<ConnectQueuedItem> items) => _write(
    queueKey,
    jsonEncode(items.take(maxQueue).map((i) => i.toJson()).toList()),
  );

  /// Queue a question for Muse. Always saved locally first; sync sends it
  /// when the backend is configured. Returns the queue id.
  Future<String> queueQuestion(String question, {String? context}) async {
    final id = _newId();
    final items = [...queue];
    items.add(
      ConnectQueuedItem(
        id: id,
        type: 'question',
        payload: {
          'id': id,
          'question': question.trim(),
          if (context != null && context.trim().isNotEmpty)
            'context': context.trim(),
        },
        at: _now(),
      ),
    );
    await _saveQueue(items);
    return id;
  }

  /// Queue an error/problem report (no personal data).
  Future<String> queueReport({
    required String summary,
    String kind = 'problem',
    String? appVersion,
    String? detail,
  }) async {
    final id = _newId();
    final items = [...queue];
    items.add(
      ConnectQueuedItem(
        id: id,
        type: 'report',
        payload: {
          'id': id,
          'kind': kind,
          'summary': summary.trim(),
          'app_version': ?appVersion,
          if (detail != null && detail.trim().isNotEmpty) 'detail': detail,
        },
        at: _now(),
      ),
    );
    await _saveQueue(items);
    return id;
  }

  Map<String, String> get _headers => {
    'authorization': 'Bearer ${deviceToken ?? ''}',
    'content-type': 'application/json',
  };

  String _pathFor(String type) => switch (type) {
    'question' => '/v1/questions',
    'report' => '/v1/reports',
    'management' => '/v1/management',
    _ => '/v1/reports',
  };

  /// Push queued items, then pull Muse answers + suggestions since the
  /// last sync. Never throws: failures keep the queue for next time.
  Future<ConnectSyncResult> sync() async {
    if (!configured) {
      return const ConnectSyncResult(
        configured: false,
        sent: 0,
        answers: [],
        suggestions: [],
      );
    }
    final base = backendUrl!;
    var sent = 0;
    final remaining = <ConnectQueuedItem>[];
    String? error;
    for (final item in queue) {
      try {
        final res = await _client
            .post(
              Uri.parse('$base${_pathFor(item.type)}'),
              headers: _headers,
              body: jsonEncode(item.payload),
            )
            .timeout(timeout);
        if (res.statusCode >= 200 && res.statusCode < 300) {
          sent++;
        } else {
          error ??= 'Server said ${res.statusCode}';
          remaining.add(item.bumped());
        }
      } catch (e) {
        error ??= 'Could not reach the backend';
        remaining.add(item.bumped());
      }
    }
    await _saveQueue(remaining);

    final since = _read(lastSyncKey) ?? DateTime.utc(1970).toIso8601String();
    var answers = <ConnectAnswer>[];
    var suggestions = <ConnectSuggestion>[];
    try {
      final aRes = await _client
          .get(
            Uri.parse(
              '$base/v1/answers?since=${Uri.encodeQueryComponent(since)}',
            ),
            headers: _headers,
          )
          .timeout(timeout);
      if (aRes.statusCode == 200) {
        final decoded = jsonDecode(aRes.body);
        final list = decoded is Map ? decoded['answers'] : null;
        if (list is List) {
          answers = list
              .map(ConnectAnswer.fromJson)
              .whereType<ConnectAnswer>()
              .toList();
        }
        final serverTime = decoded is Map ? decoded['server_time'] : null;
        if (serverTime is String && serverTime.isNotEmpty) {
          await _write(lastSyncKey, serverTime);
        }
      } else {
        error ??= 'Server said ${aRes.statusCode}';
      }
      final sRes = await _client
          .get(
            Uri.parse(
              '$base/v1/suggestions?since=${Uri.encodeQueryComponent(since)}',
            ),
            headers: _headers,
          )
          .timeout(timeout);
      if (sRes.statusCode == 200) {
        final decoded = jsonDecode(sRes.body);
        final list = decoded is Map ? decoded['suggestions'] : null;
        if (list is List) {
          suggestions = list
              .map(ConnectSuggestion.fromJson)
              .whereType<ConnectSuggestion>()
              .toList();
        }
      }
    } catch (_) {
      error ??= 'Could not reach the backend';
    }
    return ConnectSyncResult(
      configured: true,
      sent: sent,
      answers: answers,
      suggestions: suggestions,
      error: error,
    );
  }
}
