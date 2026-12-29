import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/feed.dart';

void main() {
  final now = DateTime(2026, 12, 29, 12);
  FeedCard card(
    String id,
    String type,
    String topic, {
    double usefulness = 0,
    DateTime? at,
  }) => FeedCard(
    id: id,
    type: type,
    topic: topic,
    icon: 'x',
    title: id,
    body: id,
    createdAt: at ?? now,
    usefulness: usefulness,
  );

  test('interest + usefulness outrank generic, reasons explained', () {
    final ranked = rankFeed(
      [
        card('generic', 'word', 'other'),
        card('review', 'review', 'study', usefulness: 10),
        card('word', 'word', 'japanese'),
      ],
      topics: {'japanese', 'study'},
      interestProfile: {'japanese': 2},
      dismissedTopics: const {},
      nowOverride: now,
    );
    expect(ranked.first.card.id, isNot('generic'));
    expect(ranked.last.card.id, 'generic');
    expect(ranked.first.reasons, isNotEmpty);
  });

  test('dismissed topic is heavily penalized', () {
    final ranked = rankFeed(
      [card('a', 'word', 'japanese'), card('b', 'word', 'finance')],
      topics: {'japanese', 'finance'},
      interestProfile: const {},
      dismissedTopics: {'japanese'},
      nowOverride: now,
    );
    expect(ranked.first.card.id, 'b');
  });

  test('diversity avoids same type consecutively when close', () {
    final ranked = rankFeed(
      [
        card('w1', 'word', 'japanese', usefulness: 5),
        card('w2', 'word', 'japanese', usefulness: 5),
        card('f1', 'finance', 'finance', usefulness: 5),
      ],
      topics: {'japanese', 'finance'},
      interestProfile: const {},
      dismissedTopics: const {},
      nowOverride: now,
    );
    expect(ranked[0].card.type, isNot(ranked[1].card.type));
  });

  test('chronological mode sorts by time only', () {
    final ranked = rankFeed(
      [
        card(
          'old',
          'word',
          'japanese',
          at: now.subtract(const Duration(days: 2)),
        ),
        card('new', 'word', 'other'),
      ],
      topics: {'japanese'},
      interestProfile: const {},
      dismissedTopics: const {},
      chronological: true,
      nowOverride: now,
    );
    expect(ranked.first.card.id, 'new');
  });

  test('spam heuristics', () {
    expect(
      looksLikeSpamPost('free money https://a https://b https://c'),
      isTrue,
    );
    expect(looksLikeSpamPost('ආයුබෝවන්, අද ජපන් ඉගෙන ගත්තා'), isFalse);
  });
}
