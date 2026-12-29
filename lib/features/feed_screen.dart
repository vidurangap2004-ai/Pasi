import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/feed.dart';
import '../core/logic.dart'
    show formatMoney, monthEnd, monthStart, summarizeFinance;
import '../core/smart.dart';
import 'study_data.dart' show grammarData, vocabData;
import 'tour.dart' show MiraMascot;

const feedTopics = [
  'japanese',
  'finance',
  'study',
  'weather',
  'transport',
  'habits',
];

/// MyLife Feed: transparent local algorithm, no dark patterns.
/// Personal tips only — no public social media.
class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key, required this.goTo});
  final void Function(int moduleIndex) goTo;
  @override
  ConsumerState<FeedScreen> createState() => _FeedState();
}

class _FeedState extends ConsumerState<FeedScreen> {
  Map<String, double> _profile(AppState app) {
    try {
      return (jsonDecode(app.settings['feed_profile'] ?? '{}') as Map).map(
        (k, v) => MapEntry('$k', (v as num).toDouble()),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _feedback(AppState app, FeedCard card, double delta) async {
    final profile = _profile(app);
    profile[card.topic] = (profile[card.topic] ?? 0) + delta;
    await app.setSetting('feed_profile', jsonEncode(profile));
    if (delta < 0) {
      final dismissed =
          (app.settings['feed_dismissed'] ?? '')
              .split(',')
              .where((e) => e.isNotEmpty)
              .toSet()
            ..add(card.id);
      await app.setSetting('feed_dismissed', dismissed.join(','));
    }
  }

  List<FeedCard> _localCards(
    AppState app,
    Map<String, List<Map<String, Object?>>> d,
  ) {
    final now = DateTime.now();
    final dayIndex = now.difference(DateTime(now.year)).inDays;
    final vocab = vocabData[dayIndex % vocabData.length];
    final grammar = grammarData[dayIndex % grammarData.length];
    final cards = <FeedCard>[
      FeedCard(
        id: 'word:$dayIndex',
        type: 'word',
        topic: 'japanese',
        icon: '🎌',
        title: 'අද වචනය: ${vocab.word} (${vocab.reading})',
        body: '${vocab.si} · ${vocab.en}\n${vocab.example}',
        createdAt: now,
        usefulness: 5,
        action: 'study',
      ),
      FeedCard(
        id: 'grammar:$dayIndex',
        type: 'grammar',
        topic: 'japanese',
        icon: '📝',
        title: 'ව්‍යාකරණ: ${grammar.pattern}',
        body: '${grammar.si}\n${grammar.example}',
        createdAt: now,
        usefulness: 4,
        action: 'study',
      ),
    ];
    final insights = smartInsights(
      transactions: d['tx']!,
      budgets: d['budgets']!,
      bills: d['bills']!,
      documents: d['docs']!,
      studyProgress: d['progress']!,
      habits: d['habits']!,
      shifts: d['shifts']!,
      routes: d['routes']!,
      currency: app.currency,
    );
    for (var i = 0; i < insights.length; i++) {
      final insight = insights[i];
      cards.add(
        FeedCard(
          id: 'insight:$i:${insight.title}',
          type: insight.title.contains('පුනරීක්ෂණ')
              ? 'review'
              : insight.title.contains('වැසි')
              ? 'weather'
              : insight.title.contains('පුරුදු')
              ? 'habit'
              : 'finance',
          topic: insight.title.contains('පුනරීක්ෂණ')
              ? 'study'
              : insight.title.contains('වැසි')
              ? 'weather'
              : insight.title.contains('පුරුදු')
              ? 'habits'
              : 'finance',
          icon: insight.icon,
          title: insight.title,
          body: insight.body,
          createdAt: now,
          usefulness: 8,
          action: insight.title.contains('පුනරීක්ෂණ') ? 'study' : 'finance',
        ),
      );
    }
    final month = summarizeFinance(
      d['tx']!,
      from: monthStart(now),
      to: monthEnd(now),
    );
    cards.add(
      FeedCard(
        id: 'digest:${now.year}-${now.month}-${now.day}',
        type: 'digest',
        topic: 'finance',
        icon: '📰',
        title: 'දෛනික සාරාංශය Daily digest',
        body:
            'මෙම මාසය: ආදායම ${formatMoney(month.income, app.currency)}, '
            'වියදම ${formatMoney(month.expense, app.currency)}, '
            'ශේෂය ${formatMoney(month.balance, app.currency)}',
        createdAt: now,
        usefulness: 6,
        action: 'finance',
      ),
    );
    return cards;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final topics =
        (app.settings['feed_topics'] ?? 'japanese,finance,study,weather,habits')
            .split(',')
            .toSet();
    final dismissedIds = (app.settings['feed_dismissed'] ?? '')
        .split(',')
        .toSet();
    return FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      key: ValueKey(app.revision),
      future: () async {
        return <String, List<Map<String, Object?>>>{
          'tx': await app.db!.list('transactions'),
          'budgets': await app.db!.list('budgets'),
          'bills': await app.db!.list('bills'),
          'docs': await app.db!.list('documents'),
          'progress': await app.db!.list('study_progress'),
          'habits': await app.db!.list('habits'),
          'shifts': await app.db!.list('work_shifts'),
          'routes': await app.db!.list('transport_routes'),
        };
      }(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final cards = _localCards(
          app,
          snap.data!,
        ).where((c) => !dismissedIds.contains(c.id)).toList();
        final ranked = rankFeed(
          cards,
          topics: topics,
          interestProfile: _profile(app),
          dismissedTopics: const {},
          chronological: app.settings['feed_chronological'] == 'true',
        );
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const ListTile(
              leading: MiraMascot(size: 52),
              title: Text('MyLife Feed'),
              subtitle: Text(
                'විනිවිද පෙනෙන algorithm එකක් — ඔබේ profile එක '
                'දුරකථනයේ පමණි, dark patterns නැත.',
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final topic in feedTopics)
                  FilterChip(
                    label: Text(topic),
                    selected: topics.contains(topic),
                    onSelected: (v) async {
                      final next = {...topics};
                      v ? next.add(topic) : next.remove(topic);
                      await app.setSetting('feed_topics', next.join(','));
                    },
                  ),
              ],
            ),
            Row(
              children: [
                const Text('Smart'),
                Switch(
                  value: app.settings['feed_chronological'] != 'true',
                  onChanged: (v) =>
                      app.setSetting('feed_chronological', '${!v}'),
                ),
                const Text('Chronological'),
                const Spacer(),
                TextButton(
                  onPressed: () async {
                    await app.setSetting('feed_profile', '{}');
                    await app.setSetting('feed_dismissed', '');
                  },
                  child: const Text('Profile reset'),
                ),
              ],
            ),
            const Divider(),
            for (final scored in ranked)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${scored.card.icon} ${scored.card.title}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      Text(scored.card.body),
                      const SizedBox(height: 6),
                      Text(
                        'ඇයි මේක පෙන්වන්නේ? ${scored.reasons.join(' · ')}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.favorite_border),
                            tooltip: 'කැමතියි Like',
                            onPressed: () => _feedback(app, scored.card, 1),
                          ),
                          IconButton(
                            icon: const Icon(Icons.bookmark_border),
                            tooltip: 'සුරකින්න Save',
                            onPressed: () async {
                              await _feedback(app, scored.card, 1);
                              await app.db!.insert('library_items', {
                                'title': scored.card.title,
                                'category': 'Feed',
                                'note': scored.card.body,
                                'extra': '{}',
                              });
                              app.bump();
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.visibility_off),
                            tooltip: 'කැමති නැත Not interested',
                            onPressed: () => _feedback(app, scored.card, -2),
                          ),
                          const Spacer(),
                          if (scored.card.action != null)
                            TextButton(
                              onPressed: () => widget.goTo(
                                scored.card.action == 'study' ? 3 : 2,
                              ),
                              child: const Text('අරින්න Open'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
