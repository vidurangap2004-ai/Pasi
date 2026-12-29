/// MyLife Feed: transparent local recommendation algorithm.
/// No dark patterns, no server profiling: the interest profile lives
/// only on the device and the user can inspect/reset it.
///
/// score = interest match + recency + usefulness
///         - diversity penalty (same type repeated)
///         - dismissed-topic penalty
class FeedCard {
  const FeedCard({
    required this.id,
    required this.type,
    required this.topic,
    required this.icon,
    required this.title,
    required this.body,
    required this.createdAt,
    this.usefulness = 0,
    this.action,
    this.nostrEventId,
    this.nostrPubkey,
  });
  final String id;

  /// word | grammar | finance | review | weather | transport | habit |
  /// community | digest
  final String type;
  final String topic;
  final String icon;
  final String title;
  final String body;
  final DateTime createdAt;

  /// 0..10 — due reviews/bills score high.
  final double usefulness;
  final String? action;
  final String? nostrEventId;
  final String? nostrPubkey;
}

class ScoredCard {
  const ScoredCard(this.card, this.score, this.reasons);
  final FeedCard card;
  final double score;
  final List<String> reasons;
}

List<ScoredCard> rankFeed(
  List<FeedCard> cards, {
  required Set<String> topics,
  required Map<String, double> interestProfile,
  required Set<String> dismissedTopics,
  bool chronological = false,
  DateTime? nowOverride,
}) {
  final now = nowOverride ?? DateTime.now();
  if (chronological) {
    final sorted = [...cards]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return [
      for (final c in sorted) ScoredCard(c, 0, const ['Chronological order']),
    ];
  }
  final scored = <ScoredCard>[];
  for (final card in cards) {
    var score = 0.0;
    final reasons = <String>[];
    if (topics.contains(card.topic)) {
      score += 30;
      reasons.add('Topic you picked: ${card.topic}');
    }
    final rawInterest = interestProfile[card.topic] ?? 0;
    final interest = rawInterest.isFinite ? rawInterest : 0.0;
    if (interest != 0) {
      score += interest * 5;
      reasons.add(interest > 0 ? 'Topic you liked' : 'Topic you liked less');
    }
    final ageHours = now.difference(card.createdAt).inMinutes / 60;
    final recency = ageHours <= 1
        ? 20.0
        : ageHours <= 24
        ? 12.0
        : ageHours <= 24 * 7
        ? 5.0
        : 0.0;
    score += recency;
    if (recency >= 12) reasons.add('Fresh update');
    if (card.usefulness.isFinite && card.usefulness > 0) {
      score += card.usefulness * 4;
      reasons.add('Useful right now');
    }
    if (dismissedTopics.contains(card.topic)) {
      score -= 50;
      reasons.add('Topic you dismissed');
    }
    scored.add(ScoredCard(card, score, reasons));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));
  // Diversity: penalize consecutive same-type cards by reordering.
  final out = <ScoredCard>[];
  final pool = [...scored];
  while (pool.isNotEmpty) {
    var pick = 0;
    if (out.isNotEmpty && pool.length > 1) {
      final lastType = out.last.card.type;
      if (pool.first.card.type == lastType) {
        final alt = pool.indexWhere((c) => c.card.type != lastType);
        // Only swap if the alternative is reasonably close in score.
        if (alt > 0 && pool.first.score - pool[alt].score <= 25) {
          pick = alt;
        }
      }
    }
    out.add(pool.removeAt(pick));
  }
  return out;
}

/// Spam heuristics for community posts (labelled, hideable).
bool looksLikeSpamPost(String content) {
  final lower = content.toLowerCase();
  final links = RegExp(r'https?://').allMatches(lower).length;
  if (links >= 3) return true;
  if (lower.contains('free money') || lower.contains('crypto giveaway')) {
    return true;
  }
  if (content.length > 20 &&
      content.replaceAll(RegExp(r'[^A-Z]'), '').length > content.length * 0.7) {
    return true; // mostly shouting
  }
  return false;
}
