import 'dart:async';

import 'integrations.dart';
import 'sinhala_ai.dart';

/// AI fallback chain with automatic switching.
///
/// Order for general questions (own key first — best Sinhala, and the
/// question is not sent to keyless services when the user's own key
/// answers in time):
///  1. User's own key providers, in saved priority order
///     (Gemini `gemini-2.5-flash` by default, Groq, OpenRouter `:free`)
///  2. Pollinations Classic (keyless, free, rate-limited)
///  3. LLM7 anonymous (keyless, free, limits unpublished)
///  4. On-device assistant (always available, handled by caller)
///
/// Personal-data questions never enter this chain — the on-device
/// assistant answers them locally. On 402/429/timeout/5xx a provider is
/// put in cooldown (respecting Retry-After) and the next is tried.
///
/// Speed: [AiChain.race] is a *hedged* race when called through
/// [askWithFallback] — the first provider gets a head start and the
/// next only starts if it fails, answers in the wrong language, or is
/// still silent after the hedge delay. Racing everybody at once (the
/// old behaviour) burned 3–5 providers' quota on every question and
/// sent the question to keyless services even when the user's own
/// Gemini key would have answered a second later.
class AiAttempt {
  const AiAttempt(this.id, this.label, this.run, {this.timeout});
  final String id;
  final String label;
  final Future<String> Function() run;

  /// Per-attempt cap; null uses the provider spec timeout below.
  final Duration? timeout;
}

class AiChainResult {
  const AiChainResult(
    this.text,
    this.providerId,
    this.providerLabel,
    this.triedProviders,
  );
  final String text;
  final String providerId;

  /// Honest source label shown under the answer, e.g.
  /// "Gemini · your key", "Pollinations · free (no key)".
  final String providerLabel;

  /// Providers that were actually started, in start order. Providers
  /// skipped for cooldown or never reached are not listed.
  final List<String> triedProviders;
}

/// Canonical provider order, source label and timeout. Timeouts cap
/// the whole attempt (including a possible Sinhala-retry call inside
/// it); the underlying HTTP POST timeout is 20s, so without these a
/// hung free service could hold the chat far longer than the overall
/// deadline. Own-key providers get a little longer: they give the
/// best Sinhala and a retry there is worth waiting for.
class AiProviderSpec {
  const AiProviderSpec(this.id, this.label, this.timeout, this.ownKey);
  final String id;
  final String label;
  final Duration timeout;
  final bool ownKey;
}

const aiProviderSpecs = <AiProviderSpec>[
  AiProviderSpec(
    'own_gemini',
    'Gemini · your key',
    Duration(seconds: 11),
    true,
  ),
  AiProviderSpec('own_groq', 'Groq · your key', Duration(seconds: 9), true),
  AiProviderSpec(
    'own_openrouter',
    'OpenRouter free · your key',
    Duration(seconds: 11),
    true,
  ),
  AiProviderSpec(
    'pollinations',
    'Pollinations · free (no key)',
    Duration(seconds: 9),
    false,
  ),
  AiProviderSpec('llm7', 'LLM7 · free (no key)', Duration(seconds: 9), false),
  AiProviderSpec(
    'on_device',
    'App AI (on-device)',
    Duration(seconds: 5),
    false,
  ),
];

AiProviderSpec? aiProviderSpec(String id) {
  for (final s in aiProviderSpecs) {
    if (s.id == id) return s;
  }
  return null;
}

/// Source label for [id]; unknown ids keep the caller's label.
String aiSourceLabel(String id, String fallbackLabel) =>
    aiProviderSpec(id)?.label ?? fallbackLabel;

/// Stable sort into tiers: own-key providers first (in the caller's
/// order, which is the user's saved priority), then keyless free
/// providers, then on-device. Unknown ids keep their relative order
/// in the keyless tier. This guarantees a working user key is tried
/// before keyless services without overriding the user's priority
/// among their own keys.
List<AiAttempt> sortAttemptsCanonically(List<AiAttempt> attempts) {
  int tier(AiAttempt a) {
    final spec = aiProviderSpec(a.id);
    if (spec == null) return 1;
    if (spec.ownKey) return 0;
    return a.id == 'on_device' ? 2 : 1;
  }

  final indexed = attempts.indexed.toList()
    ..sort((a, b) {
      final r = tier(a.$2).compareTo(tier(b.$2));
      return r != 0 ? r : a.$1.compareTo(b.$1);
    });
  return indexed.map((e) => e.$2).toList();
}

class AiChain {
  AiChain({
    required this.cooldowns,
    required this.saveCooldown,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// providerId -> cooldown-until epoch milliseconds (persisted by caller).
  final Map<String, int> cooldowns;
  final Future<void> Function(String providerId, int untilEpochMs) saveCooldown;
  final DateTime Function() _now;

  bool inCooldown(String id) {
    final until = cooldowns[id];
    return until != null && until > _now().millisecondsSinceEpoch;
  }

  /// Hard overall deadline so chat never hangs however many providers
  /// are tried (each provider also has its own timeout). Callers wrap
  /// this in 17–18s guards, so 16s leaves room for the on-device
  /// fallback text to be produced and shown.
  static const overallDeadline = Duration(seconds: 16);

  /// Head start the first provider gets in [askWithFallback] before
  /// the next one is started in parallel.
  static const hedgeDelay = Duration(milliseconds: 2500);

  /// Cooldown after a failure. Retry-After wins (clamped so a bogus
  /// header cannot ban a provider for a day); quota errors cool down
  /// longest, a rejected key longer than a transient 5xx, and a plain
  /// timeout shortest — slow is not the same as down.
  static int cooldownSecondsFor(Object error) {
    if (error is IntegrationException) {
      final retry = error.retryAfterSeconds;
      if (retry != null && retry > 0) return retry.clamp(5, 3600);
      return switch (error.statusCode) {
        402 || 429 => 600,
        401 || 403 => 900,
        _ => 120,
      };
    }
    if (error is TimeoutException) return 60;
    return 120;
  }

  Future<void> _saveCooldownSafe(String id, int until) async {
    try {
      await saveCooldown(id, until).timeout(const Duration(seconds: 2));
    } catch (_) {
      // Persisting a cooldown must never break the fallback chain.
    }
  }

  void _coolDown(String id, Object error) {
    final until = _now()
        .add(Duration(seconds: cooldownSecondsFor(error)))
        .millisecondsSinceEpoch;
    cooldowns[id] = until;
    unawaited(_saveCooldownSafe(id, until));
  }

  Duration _timeoutFor(AiAttempt attempt, Duration? perProvider) =>
      attempt.timeout ??
      perProvider ??
      aiProviderSpec(attempt.id)?.timeout ??
      const Duration(seconds: 9);

  /// Tries each attempt in order. Returns null when every provider is in
  /// cooldown or fails — caller then uses the on-device assistant.
  Future<AiChainResult?> ask(List<AiAttempt> attempts) async {
    final tried = <String>[];
    final deadline = _now().add(overallDeadline);
    for (final attempt in attempts) {
      if (inCooldown(attempt.id)) continue;
      final remaining = deadline.difference(_now());
      if (remaining <= const Duration(milliseconds: 500)) break;
      tried.add(attempt.id);
      try {
        final cap = _timeoutFor(attempt, null);
        final text = await attempt.run().timeout(
          cap < remaining ? cap : remaining,
        );
        if (text.trim().isEmpty) {
          // An empty answer is a failure, not a success: cool the
          // provider down briefly instead of asking it again next time.
          _coolDown(attempt.id, TimeoutException('empty answer'));
          continue;
        }
        return AiChainResult(
          text,
          attempt.id,
          aiSourceLabel(attempt.id, attempt.label),
          tried,
        );
      } catch (e) {
        _coolDown(attempt.id, e);
        continue;
      }
    }
    return null;
  }

  /// Hedged race: attempts start in order, each next one after
  /// [hedgeDelay] if no good answer yet, or immediately when the
  /// previous fails / answers empty / answers in the wrong language.
  /// The first GOOD answer wins (non-empty; Sinhala when
  /// [requireSinhala], otherwise kept only as a weak fallback while
  /// others finish). With [hedgeDelay] zero everybody starts at once
  /// (pure fastest-wins). Losers are abandoned; a loser that later
  /// times out does NOT get a cooldown — it may simply have been
  /// slower than the winner, not down.
  Future<AiChainResult?> race(
    List<AiAttempt> attempts, {
    bool requireSinhala = false,
    Duration? perProvider,
    Duration hedgeDelay = Duration.zero,
  }) async {
    final active = attempts.where((a) => !inCooldown(a.id)).toList();
    if (active.isEmpty) return null;
    final tried = <String>[];
    final done = Completer<AiChainResult?>();
    var nextToStart = 0;
    var running = 0;
    AiChainResult? weak;
    Timer? hedgeTimer;
    Timer? deadlineTimer;

    void finish(AiChainResult? result) {
      if (done.isCompleted) return;
      hedgeTimer?.cancel();
      deadlineTimer?.cancel();
      done.complete(result);
    }

    void maybeFinish() {
      if (running == 0 && nextToStart >= active.length) finish(weak);
    }

    void startNext() {
      if (done.isCompleted || nextToStart >= active.length) return;
      final attempt = active[nextToStart++];
      tried.add(attempt.id);
      running++;
      hedgeTimer?.cancel();
      if (nextToStart < active.length) {
        hedgeTimer = Timer(hedgeDelay, startNext);
      }
      () async {
        try {
          final text = await attempt.run().timeout(
            _timeoutFor(attempt, perProvider),
          );
          if (done.isCompleted) return;
          if (text.trim().isEmpty) {
            _coolDown(attempt.id, TimeoutException('empty answer'));
            startNext();
            return;
          }
          final r = AiChainResult(
            text,
            attempt.id,
            aiSourceLabel(attempt.id, attempt.label),
            List.of(tried),
          );
          if (requireSinhala && !isMostlySinhala(text)) {
            weak ??= r; // English answer: only if nobody gives Sinhala
            startNext();
            return;
          }
          finish(r);
        } catch (e) {
          if (!done.isCompleted) {
            _coolDown(attempt.id, e);
            startNext();
          }
        } finally {
          running--;
          maybeFinish();
        }
      }();
    }

    deadlineTimer = Timer(overallDeadline, () => finish(weak));
    startNext();
    return done.future;
  }
}

/// Orders provider ids by the user's saved priority, appending any
/// providers not yet in the list in their default order.
List<String> orderByPriority(List<String> allIds, String? savedPriority) {
  final seen = <String>{};
  final saved = (savedPriority ?? '')
      .split(',')
      .map((e) => e.trim())
      .where((e) => allIds.contains(e) && seen.add(e))
      .toList();
  return [...saved, ...allIds.where((id) => !saved.contains(id))];
}

/// Guaranteed visible answer when every online provider fails.
/// Pure function so it is unit-testable with fake clients.
///
/// Attempts are reordered canonically (own key before keyless) and
/// raced with a hedge, so a working user key normally answers alone.
/// If the winning answer is in English despite Sinhala being wanted,
/// a Sinhala on-device note is appended and the label says both
/// sources — it is never presented as a translation of the answer
/// above it, because the on-device text is generated independently.
Future<AiChainResult> askWithFallback(
  AiChain chain,
  List<AiAttempt> attempts, {
  required Future<String> Function() onDevice,
  bool requireSinhala = false,
}) async {
  final ordered = sortAttemptsCanonically(attempts);
  final eligible = ordered.where((a) => !chain.inCooldown(a.id)).toList();
  final result = await chain.race(
    ordered,
    requireSinhala: requireSinhala,
    hedgeDelay: AiChain.hedgeDelay,
  );
  if (result != null) {
    if (requireSinhala && !isMostlySinhala(result.text)) {
      var summary = '';
      try {
        summary = await onDevice().timeout(const Duration(seconds: 5));
      } catch (_) {}
      if (summary.trim().isNotEmpty && isMostlySinhala(summary)) {
        return AiChainResult(
          '${result.text}\n\nසිංහලෙන් කෙටියෙන් (app එකෙන්):\n$summary',
          result.providerId,
          '${result.providerLabel} + on-device',
          result.triedProviders,
        );
      }
    }
    return result;
  }
  var text = '';
  try {
    text = await onDevice().timeout(const Duration(seconds: 5));
  } catch (_) {
    text = '';
  }
  return AiChainResult(
    text.trim().isEmpty
        ? 'සමාවෙන්න, දැන් උත්තර දෙන්න බැරි වුණා. internet එක බලලා '
              'ටිකකින් නැවත උත්සාහ කරන්න.'
        : text,
    'on_device',
    aiSourceLabel('on_device', 'App AI (on-device)'),
    // Honest: only providers that were eligible to run. If all were
    // in cooldown this is empty and the on-device label stands alone.
    eligible.map((a) => a.id).toList(),
  );
}

/// Small answer cache for repeated general questions: bounded size,
/// TTL expiry, normalised keys. Personal or time-sensitive questions
/// (money, tasks, time, shifts…) are never cacheable — their answers
/// must always be recomputed from current data. The chat screen owns
/// an instance and checks [isCacheableAiQuestion] before storing.
class AiAnswerCache {
  AiAnswerCache({
    this.maxEntries = 30,
    this.ttl = const Duration(minutes: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int maxEntries;
  final Duration ttl;
  final DateTime Function() _now;
  final Map<String, (String, String, DateTime)> _entries = {};

  static String normalizeKey(String question) => question
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'[?？.!。]+$'), '')
      .trim();

  /// Returns (answer, providerLabel) or null when absent/expired.
  (String, String)? get(String question) {
    final key = normalizeKey(question);
    final entry = _entries.remove(key);
    if (entry == null) return null;
    if (_now().difference(entry.$3) > ttl) return null;
    _entries[key] = entry; // LRU refresh
    return (entry.$1, entry.$2);
  }

  void put(String question, String answer, String providerLabel) {
    if (!isCacheableAiQuestion(question)) return;
    final key = normalizeKey(question);
    _entries.remove(key);
    _entries[key] = (answer, providerLabel, _now());
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void clear() => _entries.clear();
  int get length => _entries.length;
}

/// False for questions whose answer depends on the user's current
/// data or the current time (Sinhala, Singlish and English markers).
bool isCacheableAiQuestion(String question) {
  final lower = question.toLowerCase();
  const volatile = [
    'වියදම',
    'වියදම්',
    'මුදල්',
    'ශේෂය',
    'ආදායම',
    'සල්ලි',
    'කාර්ය',
    'අද වැඩ',
    'වෙලාව',
    'දිනය',
    'shift',
    'ෂිෆ්ට්',
    'වැඩ මුරය',
    'wiyadam',
    'salli',
    'welawa',
    'ada weda',
    'balance',
    'expense',
    'spent',
    'tasks',
    'today',
    'tomorrow',
    'now',
    'weather',
    'කාලගුණ',
    'දුම්රිය',
    'train',
  ];
  // Latin markers match whole words only ("know" must not trip "now",
  // "training" must not trip "train"); Sinhala markers match as-is.
  return !volatile.any((w) {
    if (w.codeUnits.every((c) => c < 128)) {
      return RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(lower);
    }
    return question.contains(w);
  });
}
