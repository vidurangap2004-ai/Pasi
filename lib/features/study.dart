import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_state.dart';
import '../core/logic.dart';
import 'generic_module.dart' show TabbedModule;
import 'integrations_screen.dart' show OnlineLookup;
import 'dictionary_screen.dart' show DictionaryScreen;
import 'extras.dart' show PomodoroScreen;
import 'stroke_practice.dart' show StrokePractice;
import 'study_data.dart';

const levels = ['N5', 'N4', 'N3', 'N2', 'N1'];

class StudyScreen extends StatelessWidget {
  const StudyScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return TabbedModule(
      tabs: [
        ('ශබ්දකෝෂය Dictionary', const DictionaryScreen()),
        ('කනා Kana', const _Kana()),
        ('වචන Vocab', const _VocabList()),
        ('ව්‍යාකරණ Grammar', const _GrammarList()),
        ('කන්ජි Kanji', const _KanjiList()),
        ('Flashcards', const _Flashcards()),
        ('Quiz / ප්‍රශ්න', const _Quiz()),
        ('Progress / ප්‍රගතිය', const _Progress()),
        ('Online සෙවීම', const OnlineLookup()),
        ('ලිවීම Writing', const StrokePractice()),
        ('අවධානය Focus', const PomodoroScreen()),
      ],
    );
  }
}

Widget _notice(BuildContext context, String text) => Card(
  margin: const EdgeInsets.all(12),
  color: Theme.of(context).colorScheme.secondaryContainer,
  child: Padding(padding: const EdgeInsets.all(12), child: Text(text)),
);

const _starterNote =
    'Starter dataset / ආරම්භක දත්ත: original examples written for MyLife OS. '
    'This is not a complete JLPT N5–N1 dataset. Licensed data can be imported later (see docs). '
    'Listening/speaking practice needs device TTS/microphone integration — planned, not faked here.';

class _Kana extends StatefulWidget {
  const _Kana();
  @override
  State<_Kana> createState() => _KanaState();
}

class _KanaState extends State<_Kana> {
  bool _katakana = false;
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('ひらがな Hiragana')),
            ButtonSegment(value: true, label: Text('カタカナ Katakana')),
          ],
          selected: {_katakana},
          onSelectionChanged: (v) => setState(() => _katakana = v.first),
        ),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 5,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: kanaChart.length,
            itemBuilder: (context, i) {
              final k = kanaChart[i];
              return Card(
                child: InkWell(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: Text(
                        '${k.hiragana} / ${k.katakana}',
                        style: const TextStyle(fontSize: 40),
                      ),
                      content: Text('Romaji: ${k.romaji}'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        _katakana ? k.katakana : k.hiragana,
                        style: const TextStyle(fontSize: 26),
                      ),
                      Text(k.romaji, style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _LevelFilter extends StatelessWidget {
  const _LevelFilter(this.value, this.onChanged);
  final String? value;
  final void Function(String?) onChanged;
  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          ChoiceChip(
            label: const Text('All'),
            selected: value == null,
            onSelected: (_) => onChanged(null),
          ),
          for (final l in levels)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: ChoiceChip(
                label: Text(l),
                selected: value == l,
                onSelected: (_) => onChanged(l),
              ),
            ),
        ],
      ),
    );
  }
}

class _VocabList extends StatefulWidget {
  const _VocabList();
  @override
  State<_VocabList> createState() => _VocabState();
}

class _VocabState extends State<_VocabList> {
  String? _level;
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final items = vocabData
        .where(
          (v) =>
              (_level == null || v.level == _level) &&
              ('${v.word} ${v.reading} ${v.romaji} ${v.si} ${v.en}'
                  .toLowerCase()
                  .contains(_q)),
        )
        .toList();
    return Column(
      children: [
        _notice(context, _starterNote),
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search / සොයන්න',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => setState(() => _q = v.toLowerCase()),
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('No starter items at this level yet.'))
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final v = items[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: ExpansionTile(
                        title: Text('${v.word} (${v.reading})'),
                        subtitle: Text('${v.si} · ${v.en} · ${v.level}'),
                        children: [
                          ListTile(
                            title: Text(
                              'Romaji: ${v.romaji}\nType: ${v.type}\nExample: ${v.example}',
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _GrammarList extends StatefulWidget {
  const _GrammarList();
  @override
  State<_GrammarList> createState() => _GrammarState();
}

class _GrammarState extends State<_GrammarList> {
  String? _level;
  @override
  Widget build(BuildContext context) {
    final items = grammarData
        .where((g) => _level == null || g.level == _level)
        .toList();
    return Column(
      children: [
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final g = items[i];
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                child: ExpansionTile(
                  title: Text(g.pattern),
                  subtitle: Text('${g.si} · ${g.level}'),
                  children: [
                    ListTile(
                      title: Text(
                        'English: ${g.en}\nFormation: ${g.formation}\nUsage: ${g.usage}\n'
                        'Example: ${g.example}\nCommon mistake / පොදු වැරැද්ද: ${g.mistake}',
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _KanjiList extends StatefulWidget {
  const _KanjiList();
  @override
  State<_KanjiList> createState() => _KanjiState();
}

class _KanjiState extends State<_KanjiList> {
  String? _level;
  @override
  Widget build(BuildContext context) {
    final items = kanjiData
        .where((k) => _level == null || k.level == _level)
        .toList();
    return Column(
      children: [
        _LevelFilter(_level, (v) => setState(() => _level = v)),
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemCount: items.length,
            itemBuilder: (context, i) {
              final k = items[i];
              return Card(
                child: InkWell(
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: Text(k.char, style: const TextStyle(fontSize: 48)),
                      content: Text(
                        'On-yomi: ${k.onYomi}\nKun-yomi: ${k.kunYomi}\n'
                        'සිංහල: ${k.si}\nEnglish: ${k.en}\nExamples: ${k.examples}\n'
                        'Level (starter grouping): ${k.level}\n\n'
                        'Stroke-order data requires a licensed dataset — not included in v0.1.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(k.char, style: const TextStyle(fontSize: 32)),
                      Text(k.si, style: const TextStyle(fontSize: 11)),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

Future<void> _recordReview(
  AppState app,
  String key,
  String type,
  String level,
  int quality,
) async {
  final rows = await app.db!.list(
    'study_progress',
    where: 'item_key = ?',
    args: [key],
  );
  final now = DateTime.now();
  if (rows.isEmpty) {
    final interval = nextReviewIntervalDays(0, 2.5, quality);
    await app.db!.insert('study_progress', {
      'item_key': key,
      'item_type': type,
      'level': level,
      'interval_days': interval,
      'ease': updatedEase(2.5, quality),
      'repetitions': 1,
      'correct': quality > 0 ? 1 : 0,
      'wrong': quality == 0 ? 1 : 0,
      'next_review': fmtDate(now.add(Duration(days: interval))),
    });
  } else {
    final r = rows.first;
    final interval = nextReviewIntervalDays(
      (r['interval_days'] as num?)?.toInt() ?? 0,
      (r['ease'] as num?)?.toDouble() ?? 2.5,
      quality,
    );
    await app.db!.update('study_progress', r['id'] as int, {
      'interval_days': interval,
      'ease': updatedEase((r['ease'] as num?)?.toDouble() ?? 2.5, quality),
      'repetitions': ((r['repetitions'] as num?)?.toInt() ?? 0) + 1,
      'correct': ((r['correct'] as num?)?.toInt() ?? 0) + (quality > 0 ? 1 : 0),
      'wrong': ((r['wrong'] as num?)?.toInt() ?? 0) + (quality == 0 ? 1 : 0),
      'next_review': fmtDate(now.add(Duration(days: interval))),
    });
  }
  app.bump();
}

class _Flashcards extends ConsumerStatefulWidget {
  const _Flashcards();
  @override
  ConsumerState<_Flashcards> createState() => _FlashState();
}

class _FlashState extends ConsumerState<_Flashcards> {
  int _index = 0;
  bool _show = false;
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final v = vocabData[_index % vocabData.length];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Card ${_index + 1} / ${vocabData.length} · ${v.level}'),
        Card(
          child: InkWell(
            onTap: () => setState(() => _show = !_show),
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                children: [
                  Text(v.word, style: const TextStyle(fontSize: 44)),
                  if (_show) ...[
                    Text('${v.reading} · ${v.romaji}'),
                    Text(
                      '${v.si} · ${v.en}',
                      style: const TextStyle(fontSize: 18),
                    ),
                    Text(v.example),
                  ] else
                    const Text('Tap to reveal / පෙන්වීමට ඔබන්න'),
                ],
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            FilledButton.tonal(
              onPressed: () => _grade(app, v, 0),
              child: const Text('Again / නැවත'),
            ),
            FilledButton(
              onPressed: () => _grade(app, v, 1),
              child: const Text('Good / හොඳයි'),
            ),
            FilledButton.tonal(
              onPressed: () => _grade(app, v, 2),
              child: const Text('Easy / පහසුයි'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _grade(AppState app, Vocab v, int quality) async {
    await _recordReview(app, 'vocab:${v.word}', 'vocab', v.level, quality);
    setState(() {
      _index++;
      _show = false;
    });
  }
}

class _Quiz extends ConsumerStatefulWidget {
  const _Quiz();
  @override
  ConsumerState<_Quiz> createState() => _QuizState();
}

class _QuizState extends ConsumerState<_Quiz> {
  final _rng = Random();
  late Vocab _q;
  late List<Vocab> _options;
  String? _feedback;
  int _score = 0, _total = 0;

  @override
  void initState() {
    super.initState();
    _next();
  }

  void _next() {
    _q = vocabData[_rng.nextInt(vocabData.length)];
    final others = vocabData.where((v) => v.word != _q.word).toList()
      ..shuffle(_rng);
    _options = [_q, ...others.take(3)]..shuffle(_rng);
    _feedback = null;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Score / ලකුණු: $_score / $_total'),
        const SizedBox(height: 12),
        Text(
          '「${_q.word}」(${_q.reading}) — meaning? / අර්ථය කුමක්ද?',
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        for (final o in _options)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: OutlinedButton(
              onPressed: _feedback != null
                  ? null
                  : () async {
                      final correct = o.word == _q.word;
                      await _recordReview(
                        app,
                        'vocab:${_q.word}',
                        'quiz',
                        _q.level,
                        correct ? 1 : 0,
                      );
                      setState(() {
                        _total++;
                        if (correct) _score++;
                        _feedback = correct
                            ? 'Correct! / නිවැරදියි! ${_q.example}'
                            : 'Answer: ${_q.si} · ${_q.en}. ${_q.example}';
                      });
                    },
              child: Text('${o.si} · ${o.en}'),
            ),
          ),
        if (_feedback != null) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_feedback!),
            ),
          ),
          FilledButton(
            onPressed: () => setState(_next),
            child: const Text('Next / ඊළඟ'),
          ),
        ],
      ],
    );
  }
}

class _Progress extends ConsumerWidget {
  const _Progress();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    return FutureBuilder<List<Map<String, Object?>>>(
      key: ValueKey(app.revision),
      future: app.db!.list('study_progress', orderBy: 'next_review ASC'),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final rows = snap.data!;
        final now = DateTime.now();
        final due = rows.where((r) {
          final n = DateTime.tryParse('${r['next_review'] ?? ''}');
          return n == null || !n.isAfter(now);
        }).length;
        final correct = rows.fold<int>(
          0,
          (a, r) => a + ((r['correct'] as num?)?.toInt() ?? 0),
        );
        final wrong = rows.fold<int>(
          0,
          (a, r) => a + ((r['wrong'] as num?)?.toInt() ?? 0),
        );
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('Items studied / ඉගෙනගත් අයිතම: ${rows.length}'),
            Text('Reviews due / අද පුනරීක්ෂණ: $due'),
            Text('Correct: $correct · Wrong: $wrong'),
            const Divider(),
            for (final l in levels)
              Text(
                '$l: ${rows.where((r) => r['level'] == l).length} items (starter set)',
              ),
            const Divider(),
            for (final r in rows)
              ListTile(
                title: Text('${r['item_key']}'),
                subtitle: Text(
                  'Next review: ${r['next_review']} · interval ${r['interval_days']}d · reps ${r['repetitions']}',
                ),
              ),
          ],
        );
      },
    );
  }
}
