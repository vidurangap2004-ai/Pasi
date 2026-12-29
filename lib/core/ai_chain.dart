import 'dart:async';

import 'integrations.dart';
import 'sinhala_ai.dart';

/// AI fallback chain with automatic switching.
///
/// Order for general questions:
///  1. User's own key provider (Gemini primary when its key is entered,
///     or Groq/OpenRouter/custom as selected in Settings)
///  2. Pollinations Classic (keyless, free, rate-limited)
///  3. LLM7 anonymous (keyless, free, limits unpublished)
///  4. On-device assistant (always available, handled by caller)
///
/// Personal-data questions never enter this chain — the on-device
/// assistant answers them locally. On 402/429/timeout/5xx a provider is
/// put in cooldown (respecting Retry-After) and the next is tried.
class AiAttempt {
  const AiAttempt(this.id, this.label, this.run);
  final String id;
  final String label;
  final Future<String> Function() run;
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
  final String providerLabel;
  final List<String> triedProviders;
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

  /// Tries each attempt in order. Returns null when every provider is in
  /// cooldown or fails — caller then uses the on-device assistant.
  /// Hard overall deadline so chat never hangs >~28s however many
  /// providers are tried (each provider also has its own HTTP timeout).
  static const overallDeadline = Duration(seconds: 16);

  Future<void> _saveCooldownSafe(String id, int until) async {
    try {
      await saveCooldown(id, until).timeout(const Duration(seconds: 2));
    } catch (_) {
      // Persisting a cooldown must never break the fallback chain.
    }
  }

  Future<AiChainResult?> ask(List<AiAttempt> attempts) async {
    final tried = <String>[];
    final deadline = _now().add(overallDeadline);
    for (final attempt in attempts) {
      if (inCooldown(attempt.id)) continue;
      final remaining = deadline.difference(_now());
      if (remaining <= const Duration(milliseconds: 500)) break;
      tried.add(attempt.id);
      try {
        final text = await attempt.run().timeout(remaining);
        if (text.trim().isEmpty) continue;
        return AiChainResult(text, attempt.id, attempt.label, tried);
      } on IntegrationException catch (e) {
        final retry = e.retryAfterSeconds;
        final seconds = retry != null && retry > 0
            ? retry
            : (e.statusCode == 402 || e.statusCode == 429)
            ? 600
            : 120;
        final until = _now()
            .add(Duration(seconds: seconds))
            .millisecondsSinceEpoch;
        cooldowns[attempt.id] = until;
        await _saveCooldownSafe(attempt.id, until);
        continue;
      } catch (_) {
        final until = _now()
            .add(const Duration(minutes: 2))
            .millisecondsSinceEpoch;
        cooldowns[attempt.id] = until;
        await _saveCooldownSafe(attempt.id, until);
        continue;
      }
    }
    return null;
  }
  /// Parallel race (v1.0 speed): all attempts start together, the
  /// first GOOD answer wins (non-empty; Sinhala when [requireSinhala],
  /// otherwise kept only as fallback while others finish). Losers are
  /// abandoned (their HTTP may finish in background, result ignored).
  /// Per-provider timeout [perProvider] keeps one slow free service
  /// from holding the chat hostage.
  Future<AiChainResult?> race(
    List<AiAttempt> attempts, {
    bool requireSinhala = false,
    Duration perProvider = const Duration(seconds: 9),
  }) async {
    final active = attempts.where((a) => !inCooldown(a.id)).toList();
    if (active.isEmpty) return null;
    final tried = active.map((a) => a.id).toList();
    final done = Completer<AiChainResult?>();
    var remaining = active.length;
    AiChainResult? weak;
    void finishOne() {
      remaining--;
      if (remaining <= 0 && !done.isCompleted) done.complete(weak);
    }
    for (final attempt in active) {
      () async {
        try {
          final text = await attempt.run().timeout(perProvider);
          if (text.trim().isEmpty) return;
          final r = AiChainResult(text, attempt.id, attempt.label, tried);
          if (requireSinhala && !isMostlySinhala(text)) {
            weak ??= r; // English answer: only if nobody gives Sinhala
            return;
          }
          if (!done.isCompleted) done.complete(r);
        } catch (e) {
          final seconds = e is IntegrationException &&
                  (e.statusCode == 402 || e.statusCode == 429)
              ? 600
              : 120;
          final until =
              _now().add(Duration(seconds: seconds)).millisecondsSinceEpoch;
          cooldowns[attempt.id] = until;
          unawaited(_saveCooldownSafe(attempt.id, until));
        } finally {
          finishOne();
        }
      }();
    }
    return done.future.timeout(
      overallDeadline,
      onTimeout: () => weak,
    );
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
Future<AiChainResult> askWithFallback(
  AiChain chain,
  List<AiAttempt> attempts, {
  required Future<String> Function() onDevice,
  bool requireSinhala = false,
}) async {
  final result = await chain.race(attempts, requireSinhala: requireSinhala);
  if (result != null) {
    if (requireSinhala && !isMostlySinhala(result.text)) {
      // Provider answered in English despite Sinhala input: append a
      // Sinhala on-device summary so the user always gets Sinhala.
      var summary = '';
      try {
        summary = await onDevice().timeout(const Duration(seconds: 5));
      } catch (_) {}
      if (summary.trim().isNotEmpty) {
        return AiChainResult(
          '${result.text}\n\nසිංහලෙන් කෙටියෙන්:\n$summary',
          result.providerId,
          result.providerLabel,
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
        ? 'සමාවෙන්න, දැන් උත්තර දෙන්න බැරි වුණා. නැවත උත්සාහ කරන්න.'
        : text,
    'on_device',
    'App AI (on-device)',
    attempts.map((a) => a.id).toList(),
  );
}
