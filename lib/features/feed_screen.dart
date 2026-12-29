import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/feed.dart';
import '../core/logic.dart'
    show formatMoney, monthEnd, monthStart, summarizeFinance;
import '../core/smart.dart';
import 'study_data.dart' show grammarData, vocabData;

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
  Future<Map<String, List<Map<String, Object?>>>>? _future;
  int? _futureRevision;
  Map<String, List<Map<String, Object?>>>? _lastData;
  final Set<String> _saving = {};

  Map<String, double> _profile(AppState app) {
    try {
      final decoded = jsonDecode(app.settings['feed_profile'] ?? '{}');
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is num) '${e.key}': (e.value as num).toDouble(),
      };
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
    if (vocabData.isEmpty || grammarData.isEmpty) return const [];
    final vocab = vocabData[dayIndex % vocabData.length];
    final grammar = grammarData[dayIndex % grammarData.length];
    final cards = <FeedCard>[
      FeedCard(
        id: 'word:$dayIndex',
        type: 'word',
        topic: 'japanese',
        icon: '🎌',
        title:
            '${app.l.tr('අද වචනය', "Today's word", '今日の単語')}: ${vocab.word} (${vocab.reading})',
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
        title: '${app.l.tr('ව්‍යාකරණ', 'Grammar', '文法')}: ${grammar.pattern}',
        body: '${grammar.si}\n${grammar.example}',
        createdAt: now,
        usefulness: 4,
        action: 'study',
      ),
    ];
    var insights = const <SmartInsight>[];
    try {
      insights = smartInsights(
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
    } catch (_) {
      insights = const [];
    }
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
    var monthIncome = 0.0, monthExpense = 0.0, monthBalance = 0.0;
    try {
      final month = summarizeFinance(
        d['tx']!,
        from: monthStart(now),
        to: monthEnd(now),
      );
      monthIncome = month.income;
      monthExpense = month.expense;
      monthBalance = month.balance;
    } catch (_) {}
    cards.add(
      FeedCard(
        id: 'digest:${now.year}-${now.month}-${now.day}',
        type: 'digest',
        topic: 'finance',
        icon: '📰',
        title: app.l.tr('දෛනික සාරාංශය', 'Daily digest', '今日のまとめ'),
        body:
            'This month: income ${formatMoney(monthIncome, app.currency)}, '
            'expense ${formatMoney(monthExpense, app.currency)}, '
            'balance ${formatMoney(monthBalance, app.currency)}',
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
    if (app.db == null) {
      return Center(child: Text(app.l.t('noData')));
    }
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = () async {
        final lists = await Future.wait([
          app.db!.list('transactions'),
          app.db!.list('budgets'),
          app.db!.list('bills'),
          app.db!.list('documents'),
          app.db!.list('study_progress'),
          app.db!.list('habits'),
          app.db!.list('work_shifts'),
          app.db!.list('transport_routes'),
        ]);
        const keys = [
          'tx',
          'budgets',
          'bills',
          'docs',
          'progress',
          'habits',
          'shifts',
          'routes',
        ];
        return {for (var i = 0; i < keys.length; i++) keys[i]: lists[i]};
      }();
    }
    return FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      future: _future,
      // Keep showing previous cards while a revision reload runs, so
      // like/dismiss feedback does not flash a spinner (reload loop feel).
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData) {
          if (snap.hasError) return Center(child: Text(app.l.t('noData')));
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
            ListTile(
              leading: const CircleAvatar(
                radius: 26,
                backgroundColor: Color(0xFFB6F09C),
                child: Icon(Icons.dynamic_feed, color: Color(0xFF142B0E)),
              ),
              title: Text(
                app.l.t('feed'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: Text(
                app.l.tr(
                  'විනිවිද පෙනෙන algorithm එකක් — profile එක දුරකථනයේ පමණි.',
                  'Transparent algorithm — your profile stays on this phone.',
                  '透明なアルゴリズム — プロフィールは端末内のみ。',
                ),
              ),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final topic in feedTopics)
                  FilterChip(
                    label: Text(switch (topic) {
                      'japanese' => app.l.tr('ජපන්', 'Japanese', '日本語'),
                      'finance' => app.l.t('finance'),
                      'study' => app.l.tr('අධ්‍යාපනය', 'Study', '学習'),
                      'weather' => app.l.tr('කාලගුණය', 'Weather', '天気'),
                      'transport' => app.l.t('transport'),
                      'habits' => app.l.t('habits'),
                      _ => topic,
                    }),
                    selected: topics.contains(topic),
                    onSelected: (v) async {
                      final next = {...topics};
                      v ? next.add(topic) : next.remove(topic);
                      await app.setSetting('feed_topics', next.join(','));
                    },
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      style: const ButtonStyle(
                        textStyle: WidgetStatePropertyAll(
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(value: true, label: Text('Smart')),
                        ButtonSegment(
                          value: false,
                          label: Text('Chronological'),
                        ),
                      ],
                      selected: {app.settings['feed_chronological'] != 'true'},
                      onSelectionChanged: (v) =>
                          app.setSetting('feed_chronological', '${!v.first}'),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await app.setSetting('feed_profile', '{}');
                      await app.setSetting('feed_dismissed', '');
                    },
                    child: const Text('Reset', style: TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),
            const Divider(),
            if (ranked.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  app.l.tr(
                    'පෙන්වන්න කාඩ්පත් නැත. මාතෘකාවක් තෝරන්න හෝ profile reset කරන්න.',
                    'No cards to show. Pick a topic or reset your profile.',
                    '表示するカードがありません。トピックを選ぶかリセットしてください。',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            for (final scored in ranked)
              Builder(
                builder: (context) {
                  try {
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${scored.card.icon} ${scored.card.title}',
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              scored.card.body,
                              style: const TextStyle(fontSize: 14, height: 1.4),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Why am I seeing this? ${scored.reasons.join(' · ')}',
                              style: const TextStyle(fontSize: 11),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.favorite_border),
                                  tooltip: 'කැමතියි Like',
                                  onPressed: () =>
                                      _feedback(app, scored.card, 1),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.bookmark_border),
                                  tooltip: app.l.t('save'),
                                  onPressed: _saving.contains(scored.card.id)
                                      ? null
                                      : () async {
                                          if (app.db == null) return;
                                          setState(
                                            () => _saving.add(scored.card.id),
                                          );
                                          try {
                                            await _feedback(
                                              app,
                                              scored.card,
                                              1,
                                            );
                                            await app.db!.insert(
                                              'library_items',
                                              {
                                                'title': scored.card.title,
                                                'category': 'Feed',
                                                'note': scored.card.body,
                                                'extra': '{}',
                                              },
                                            );
                                            app.bump();
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        app.l.tr(
                                                          'සුරකින ලදී',
                                                          'Saved',
                                                          '保存しました',
                                                        ),
                                                      ),
                                                    ),
                                                  );
                                            }
                                          } catch (_) {
                                          } finally {
                                            if (mounted) {
                                              setState(
                                                () => _saving.remove(
                                                  scored.card.id,
                                                ),
                                              );
                                            }
                                          }
                                        },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.visibility_off),
                                  tooltip: 'කැමති නැත Not interested',
                                  onPressed: () =>
                                      _feedback(app, scored.card, -2),
                                ),
                                if (scored.card.action != null)
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: TextButton(
                                        onPressed: () => widget.goTo(
                                          scored.card.action == 'study'
                                              ? 3
                                              : 2,
                                        ),
                                        child: Text(
                                          app.l.tr('අරින්න', 'Open', '開く'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  } catch (_) {
                    return const SizedBox.shrink();
                  }
                },
              ),
          ],
        );
      },
    );
  }
}
