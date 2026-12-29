import 'dart:async';
import 'dart:convert';

import 'suggestions.dart';

/// Control Center — the single place that controls errors, network,
/// suggestions, health and problem reports (blueprint §2.1).
///
/// Modules should route network/AI/translation calls through
/// [ControlCenter.runNetwork] so every call gets a timeout, retry,
/// an error-log entry and (when asked) an offline-queue entry.
/// Nothing here sends personal data anywhere: reports contain only
/// app version, error summaries and the user's own description, and
/// they stay on the phone until the user shares them (no backend yet).
class CcErrorEntry {
  const CcErrorEntry({
    required this.at,
    required this.area,
    required this.message,
    required this.userEn,
    required this.userSi,
  });
  final DateTime at;
  final String area;
  final String message;
  final String userEn;
  final String userSi;

  Map<String, Object?> toJson() => {
    'at': at.toIso8601String(),
    'area': area,
    'message': message,
    'user_en': userEn,
    'user_si': userSi,
  };

  static CcErrorEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['at'] ?? ''}');
    if (at == null) return null;
    return CcErrorEntry(
      at: at,
      area: '${raw['area'] ?? 'app'}',
      message: '${raw['message'] ?? ''}',
      userEn: '${raw['user_en'] ?? ''}',
      userSi: '${raw['user_si'] ?? ''}',
    );
  }
}

class CcQueuedItem {
  const CcQueuedItem({
    required this.id,
    required this.type,
    required this.payload,
    required this.at,
    this.attempts = 0,
  });
  final String id;
  final String type;
  final Map<String, Object?> payload;
  final DateTime at;
  final int attempts;

  CcQueuedItem bumped() => CcQueuedItem(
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

  static CcQueuedItem? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final at = DateTime.tryParse('${raw['at'] ?? ''}');
    if (at == null) return null;
    final payload = raw['payload'];
    return CcQueuedItem(
      id: '${raw['id'] ?? ''}',
      type: '${raw['type'] ?? ''}',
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

enum CcHealthStatus { ok, warning, problem }

class CcHealthItem {
  const CcHealthItem(this.label, this.status, this.detail);
  final String label;
  final CcHealthStatus status;
  final String detail;
}

class CcHealthReport {
  const CcHealthReport(this.items, this.checkedAt);
  final List<CcHealthItem> items;
  final DateTime checkedAt;
  bool get hasProblem => items.any((i) => i.status == CcHealthStatus.problem);
  bool get hasWarning => items.any((i) => i.status == CcHealthStatus.warning);
  bool get needsAttention => hasProblem || hasWarning;
}

class ControlCenter {
  ControlCenter({
    required String? Function(String key) readSetting,
    required Future<void> Function(String key, String value) writeSetting,
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
  }) : _read = readSetting,
       _write = writeSetting,
       _now = now ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed;

  final String? Function(String key) _read;
  final Future<void> Function(String key, String value) _write;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;

  static const appVersion = '1.1.0+16';
  static const errorLogKey = 'cc_error_log';
  static const queueKey = 'cc_offline_queue';
  static const reportQueueKey = 'cc_report_queue';
  static const dismissedKey = 'dismissed_suggestions';
  static const autoReportKey = 'auto_error_report';
  static const maxLogEntries = 50;
  static const maxQueueItems = 100;

  bool get autoReportEnabled => _read(autoReportKey) != 'false';

  // ---------------------------------------------------------------- errors
  /// Classifies an error into a clear English message plus a Sinhala
  /// line (interface is English; the Sinhala line helps the user).
  static (String en, String si) userMessage(Object error) {
    final text = '$error'.toLowerCase();
    if (error is TimeoutException || text.contains('timeout')) {
      return (
        'The connection timed out. Check your internet and tap Retry.',
        'සම්බන්ධය ප්‍රමාදයි. Internet එක බලලා නැවත උත්සාහ කරන්න.',
      );
    }
    if (text.contains('socket') ||
        text.contains('network') ||
        text.contains('connection') ||
        text.contains('offline') ||
        text.contains('failed host lookup')) {
      return (
        'No internet connection. You can keep using the app offline; '
            'this will retry when you are back online.',
        'Internet නැහැ. Offline වැඩ කරන්න පුළුවන්; internet ආවම '
            'නැවත උත්සාහ වෙනවා.',
      );
    }
    if (text.contains('429') ||
        text.contains('402') ||
        text.contains('quota') ||
        text.contains('rate limit')) {
      return (
        'The free service limit was reached. The app switched to a '
            'backup automatically.',
        'නොමිලේ සේවාවේ සීමාව ඉවරයි. App එක auto backup එකට මාරු වුණා.',
      );
    }
    if (text.contains('401') ||
        text.contains('403') ||
        text.contains('api key') ||
        text.contains('key rejected')) {
      return (
        'An API key was rejected. Check the key in Settings → '
            'Integrations.',
        'API key එක ප්‍රතික්ෂේප වුණා. Settings → Integrations වලින් '
            'යතුර පරීක්ෂා කරන්න.',
      );
    }
    return (
      'Something went wrong. Your data is safe — tap Retry, or use '
          'Report a problem in Settings.',
      'යමක් වැරදුණා. ඔබේ දත්ත ආරක්ෂිතයි — නැවත උත්සාහ කරන්න, '
          'නැත්නම් Settings වලින් Report a problem ඔබන්න.',
    );
  }

  List<CcErrorEntry> errorLog() {
    try {
      final raw = _read(errorLogKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return list.map(CcErrorEntry.fromJson).whereType<CcErrorEntry>().toList();
    } catch (_) {
      return [];
    }
  }

  /// Logs an error locally (capped). When auto-report is on, a report
  /// is also queued locally for sharing — never sent anywhere by
  /// itself, and never with personal data.
  Future<CcErrorEntry> logError(String area, Object error) async {
    final (en, si) = userMessage(error);
    final entry = CcErrorEntry(
      at: _now(),
      area: area,
      message: _sanitize('$error'),
      userEn: en,
      userSi: si,
    );
    try {
      final log = [entry, ...errorLog()].take(maxLogEntries).toList();
      await _write(
        errorLogKey,
        jsonEncode(log.map((e) => e.toJson()).toList()),
      );
      if (autoReportEnabled) {
        await _enqueueReport(
          buildReport(
            description: 'Auto error report: $area',
            log: log.take(10).toList(),
          ),
        );
      }
    } catch (_) {
      // Logging must never break the user flow.
    }
    return entry;
  }

  /// Strips anything that looks like a key/token from a message.
  static String _sanitize(String text) {
    var out = text;
    out = out.replaceAll(
      RegExp(
        r'(key|token|secret|password)[=: ]+[^\s,;]+',
        caseSensitive: false,
      ),
      r'$1=***',
    );
    out = out.replaceAll(RegExp(r'\b[A-Za-z0-9_\-]{32,}\b'), '***');
    return out.length > 300 ? out.substring(0, 300) : out;
  }

  // ---------------------------------------------------------------- network
  /// Runs a network operation with timeout + retry. On final failure
  /// the error is logged and, if [queueType] is given, the work is
  /// queued offline so it can be flushed later. Rethrows so callers
  /// can show the user message with a Retry button.
  Future<T> runNetwork<T>(
    String area,
    Future<T> Function() operation, {
    Duration timeout = const Duration(seconds: 20),
    int retries = 1,
    String? queueType,
    Map<String, Object?> queuePayload = const {},
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        return await operation().timeout(timeout);
      } catch (e) {
        lastError = e;
        if (attempt < retries) {
          await _delay(Duration(milliseconds: 600 * (attempt + 1)));
        }
      }
    }
    final error = lastError ?? StateError('Unknown network error');
    await logError(area, error);
    if (queueType != null) {
      await enqueue(queueType, queuePayload);
    }
    throw error;
  }

  // ---------------------------------------------------------------- queue
  List<CcQueuedItem> pendingQueue() {
    try {
      final raw = _read(queueKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return list.map(CcQueuedItem.fromJson).whereType<CcQueuedItem>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<CcQueuedItem> enqueue(
    String type,
    Map<String, Object?> payload,
  ) async {
    final item = CcQueuedItem(
      id: '${_now().millisecondsSinceEpoch}-${pendingQueue().length}',
      type: type,
      payload: payload,
      at: _now(),
    );
    final queue = [...pendingQueue(), item];
    final trimmed = queue.length > maxQueueItems
        ? queue.sublist(queue.length - maxQueueItems)
        : queue;
    await _write(queueKey, jsonEncode(trimmed.map((e) => e.toJson()).toList()));
    return item;
  }

  /// Tries each queued item with [handler]; successes are removed,
  /// failures stay queued with an attempt count. Returns how many
  /// were completed.
  Future<int> flushQueue(
    Future<bool> Function(CcQueuedItem item) handler,
  ) async {
    final queue = pendingQueue();
    if (queue.isEmpty) return 0;
    final remaining = <CcQueuedItem>[];
    var done = 0;
    for (final item in queue) {
      var ok = false;
      try {
        ok = await handler(item).timeout(const Duration(seconds: 20));
      } catch (_) {
        ok = false;
      }
      if (ok) {
        done++;
      } else {
        remaining.add(item.bumped());
      }
    }
    await _write(
      queueKey,
      jsonEncode(remaining.map((e) => e.toJson()).toList()),
    );
    return done;
  }

  // ------------------------------------------------------------- suggestions
  Set<String> dismissedSuggestions() =>
      (_read(dismissedKey) ?? '').split(',').where((e) => e.isNotEmpty).toSet();

  /// Dismissing teaches the engine: the suggestion (and others of the
  /// same kind) stop appearing.
  Future<void> dismissSuggestion(String id) async {
    final next = {...dismissedSuggestions(), id};
    await _write(dismissedKey, next.join(','));
  }

  /// Suggestion engine: habits/plans/study/money/time based, every
  /// suggestion carries the reason it was shown, dismissed ones are
  /// filtered out.
  List<Suggestion> suggestions({
    required List<Map<String, Object?>> transactions,
    required List<Map<String, Object?>> budgets,
    required List<Map<String, Object?>> bills,
    required List<Map<String, Object?>> pantry,
    required List<Map<String, Object?>> shopping,
    required List<Map<String, Object?>> purchases,
    required List<Map<String, Object?>> studyProgress,
    List<Map<String, Object?>> tasks = const [],
    List<Map<String, Object?>> habits = const [],
    required String currency,
    DateTime? nowOverride,
  }) {
    final now = nowOverride ?? _now();
    final dismissed = dismissedSuggestions();
    final out = buildSuggestions(
      transactions: transactions,
      budgets: budgets,
      bills: bills,
      pantry: pantry,
      shopping: shopping,
      purchases: purchases,
      studyProgress: studyProgress,
      currency: currency,
      nowOverride: now,
    ).where((s) => !dismissed.contains(s.id)).toList();

    // Time-of-day / plan based suggestions.
    final todayPending = tasks.where((t) {
      if ('${t['status']}' == 'done') return false;
      final due = DateTime.tryParse('${t['due_at'] ?? t['start_at'] ?? ''}');
      return due != null &&
          due.year == now.year &&
          due.month == now.month &&
          due.day == now.day;
    }).length;
    if (now.hour < 11 && todayPending > 0) {
      final id = 'morning-plan:${now.year}-${now.month}-${now.day}';
      if (!dismissed.contains(id)) {
        out.insert(
          0,
          Suggestion(
            id,
            '🌅',
            'Plan your day: $todayPending task(s) today',
            'Open Planner to check today\'s tasks.',
            'planner',
            reason: 'Shown because it is morning and you have tasks today.',
          ),
        );
      }
    }
    final habitsLeft = habits.where((h) => '${h['status']}' != 'done').length;
    if (now.hour >= 18 && habitsLeft > 0) {
      final id = 'evening-habits:${now.year}-${now.month}-${now.day}';
      if (!dismissed.contains(id)) {
        out.add(
          Suggestion(
            id,
            '🌙',
            '$habitsLeft habit(s) still open today',
            'Finish today\'s habits before the day ends.',
            'planner',
            reason: 'Shown because it is evening and habits are unfinished.',
          ),
        );
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- health
  /// Startup health check: database, network, AI providers. Probes
  /// are injected so this stays testable and never hangs (each probe
  /// is timed out; a failed probe is a warning, not a freeze).
  Future<CcHealthReport> healthCheck({
    required bool databaseOk,
    Future<bool> Function()? networkProbe,
    required bool aiAvailable,
    String aiDetail = '',
  }) async {
    final items = <CcHealthItem>[
      CcHealthItem(
        'Database',
        databaseOk ? CcHealthStatus.ok : CcHealthStatus.problem,
        databaseOk
            ? 'Your data is stored safely on this phone.'
            : 'Database could not open. Restart the app; your data file '
                  'is kept for recovery.',
      ),
    ];
    if (networkProbe != null) {
      var online = false;
      try {
        online = await networkProbe().timeout(const Duration(seconds: 6));
      } catch (_) {
        online = false;
      }
      items.add(
        CcHealthItem(
          'Internet',
          online ? CcHealthStatus.ok : CcHealthStatus.warning,
          online
              ? 'Online — live services can update.'
              : 'Offline — the app works offline and will retry later.',
        ),
      );
    }
    items.add(
      CcHealthItem(
        'AI assistant',
        aiAvailable ? CcHealthStatus.ok : CcHealthStatus.warning,
        aiAvailable
            ? (aiDetail.isEmpty ? 'AI chat is ready.' : aiDetail)
            : 'Online AI is off; the on-device assistant still answers.',
      ),
    );
    final queued = pendingQueue().length;
    if (queued > 0) {
      items.add(
        CcHealthItem(
          'Offline queue',
          CcHealthStatus.warning,
          '$queued item(s) waiting to sync when internet returns.',
        ),
      );
    }
    return CcHealthReport(items, _now());
  }

  // ---------------------------------------------------------------- reports
  /// Builds a problem report: version + error-log summary + the
  /// user's description. No personal data (no amounts, notes, plans,
  /// names, keys) is ever included.
  String buildReport({required String description, List<CcErrorEntry>? log}) {
    final entries = log ?? errorLog().take(10).toList();
    final b = StringBuffer()
      ..writeln('MyLife OS problem report')
      ..writeln('Version: $appVersion')
      ..writeln('Date: ${_now().toIso8601String()}')
      ..writeln('Interface: English')
      ..writeln()
      ..writeln('What happened (user description):')
      ..writeln(description.trim().isEmpty ? '(none)' : description.trim())
      ..writeln()
      ..writeln('Recent errors (summary, no personal data):');
    if (entries.isEmpty) {
      b.writeln('- none logged');
    } else {
      for (final e in entries) {
        b.writeln('- ${e.at.toIso8601String()} [${e.area}] ${e.message}');
      }
    }
    b
      ..writeln()
      ..writeln('Queued offline items: ${pendingQueue().length}');
    return b.toString();
  }

  List<String> queuedReports() {
    try {
      final raw = _read(reportQueueKey);
      if (raw == null || raw.isEmpty) return [];
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return list.map((e) => '$e').toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _enqueueReport(String report) async {
    final reports = [...queuedReports(), report];
    final trimmed = reports.length > 20
        ? reports.sublist(reports.length - 20)
        : reports;
    await _write(reportQueueKey, jsonEncode(trimmed));
  }

  /// Queues a user-written report locally (share/copy happens in UI).
  Future<String> queueUserReport(String description) async {
    final report = buildReport(description: description);
    await _enqueueReport(report);
    return report;
  }
}
