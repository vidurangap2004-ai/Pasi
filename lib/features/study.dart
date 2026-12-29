import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'kana_keyboard.dart';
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

class StudyScreen extends ConsumerWidget {
  const StudyScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    String tr(String si, String en, String ja) => app.l.tr(si, en, ja);
    return TabbedModule(
      tabs: [
        (tr('ශබ්දකෝෂය', 'Dictionary', '辞書'), const DictionaryScreen()),
        (tr('කනා', 'Kana', 'かな'), const _Kana()),
        (tr('වචන', 'Vocab', '単語'), const _VocabList()),
        (tr('ව්‍යාකරණ', 'Grammar', '文法'), const _GrammarList()),
        (tr('කන්ජි', 'Kanji', '漢字'), const _KanjiList()),
        ('Flashcards', const _Flashcards()),
        (tr('ප්‍රශ්න', 'Quiz', 'クイズ'), const _Quiz()),
        (tr('ප්‍රගතිය', 'Progress', '進捗'), const _Progress()),
        (tr('Online සෙවීම', 'Online lookup', 'オンライン検索'), const OnlineLookup()),
        (tr('ලිවීම', 'Writing', '書く練習'), const StrokePractice()),
        (tr('අවධානය', 'Focus', '集中'), const PomodoroScreen()),
      ],
    );
  }
}

Widget _empty(BuildContext context, String text) => Center(
  child: Padding(
    padding: const EdgeInsets.all(24),
    child: Text(text, textAlign: TextAlign.center),
  ),
);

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
          showSelectedIcon: false,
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
                      Text(
                        k.romaji,
                        style: const TextStyle(fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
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
  final _searchCtrl = TextEditingController();
  bool _kanaOpen = false;
  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }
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
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  scrollPadding: const EdgeInsets.only(bottom: 160),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'Search / සොයන්න',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) => setState(() => _q = v.toLowerCase()),
                ),
              ),
              KanaToggleButton(
                open: _kanaOpen,
                onPressed: () => setState(() => _kanaOpen = !_kanaOpen),
              ),
            ],
          ),
        ),
        if (_kanaOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: KanaKeyboard(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _q = v.toLowerCase()),
              onClose: () => setState(() => _kanaOpen = false),
            ),
          ),
        Expanded(
          child: items.isEmpty
              ? _empty(
                  context,
                  'මෙම මට්ටමේ/සෙවුමට අයිතම නැත. No starter items match.',
                )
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
          child: items.isEmpty
              ? _empty(
                  context,
                  'මෙම මට්ටමේ ව්‍යාකරණ නැත. No grammar at this level yet.',
                )
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final g = items[i];
                    return Card(
                      margin: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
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
          child: items.isEmpty
              ? _empty(
                  context,
                  'මෙම මට්ටමේ කන්ජි නැත. No kanji at this level yet.',
                )
              : GridView.builder(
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
                            title: Text(
                              k.char,
                              style: const TextStyle(fontSize: 48),
                            ),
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
                            Text(
                              k.si,
                              style: const TextStyle(fontSize: 11),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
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
  if (app.db == null) return;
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
    if (r['id'] is! num) return;
    await app.db!.update('study_progress', (r['id'] as num).toInt(), {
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
  bool _grading = false;
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (vocabData.isEmpty) {
      return _empty(context, app.l.t('noData'));
    }
    final v = vocabData[_index % vocabData.length];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '${app.l.tr('කාඩ්පත', 'Card', 'カード')} ${(_index % vocabData.length) + 1} / ${vocabData.length} · ${v.level}',
        ),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(28),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF16301A), Color(0xFF2F6B26), Color(0xFF7FB069)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2F6B26).withValues(alpha: 0.35),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(28),
              onTap: () => setState(() => _show = !_show),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  children: [
                    Text(
                      v.word,
                      style: const TextStyle(
                        fontSize: 44,
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (_show) ...[
                      Text(
                        '${v.reading} · ${v.romaji}',
                        style: const TextStyle(color: Color(0xFFD9F7C6)),
                      ),
                      Text(
                        '${v.si} · ${v.en}',
                        style: const TextStyle(
                          fontSize: 18,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        v.example,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ] else
                      Text(
                        app.l.tr('පෙන්වීමට ඔබන්න', 'Tap to reveal', 'タップして表示'),
                        style: const TextStyle(color: Colors.white70),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _grading || !_show ? null : () => _grade(app, v, 0),
              child: Text(app.l.tr('නැවත', 'Again', 'もう一度')),
            ),
            FilledButton(
              onPressed: _grading || !_show ? null : () => _grade(app, v, 1),
              child: Text(app.l.tr('හොඳයි', 'Good', '良い')),
            ),
            FilledButton.tonal(
              onPressed: _grading || !_show ? null : () => _grade(app, v, 2),
              child: Text(app.l.tr('පහසුයි', 'Easy', '簡単')),
            ),
          ],
        ),
        if (!_show)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              app.l.tr(
                'මුලින් කාඩ්පත ඔබා පිළිතුර බලන්න.',
                'Tap the card to reveal the answer first.',
                'まずカードをタップして答えを見てください。',
              ),
              textAlign: TextAlign.center,
            ),
          ),
      ],
    );
  }

  Future<void> _grade(AppState app, Vocab v, int quality) async {
    if (_grading) return;
    setState(() => _grading = true);
    try {
      await _recordReview(app, 'vocab:${v.word}', 'vocab', v.level, quality);
    } catch (_) {
      // Still advance; progress recording is best-effort offline.
    }
    if (!mounted) return;
    setState(() {
      _index = (_index + 1) % vocabData.length;
      _show = false;
      _grading = false;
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
  bool _answering = false;
  int _score = 0, _total = 0;

  @override
  void initState() {
    super.initState();
    _next();
  }

  void _next() {
    if (vocabData.isEmpty) return;
    _q = vocabData[_rng.nextInt(vocabData.length)];
    final others = vocabData.where((v) => v.word != _q.word).toList()
      ..shuffle(_rng);
    _options = [_q, ...others.take(3)]..shuffle(_rng);
    _feedback = null;
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (vocabData.isEmpty) return _empty(context, app.l.t('noData'));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('${app.l.tr('ලකුණු', 'Score', 'スコア')}: $_score / $_total'),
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
              onPressed: _feedback != null || _answering
                  ? null
                  : () async {
                      final correct = o.word == _q.word;
                      setState(() => _answering = true);
                      try {
                        await _recordReview(
                          app,
                          'vocab:${_q.word}',
                          'quiz',
                          _q.level,
                          correct ? 1 : 0,
                        );
                      } catch (_) {}
                      if (!mounted) return;
                      setState(() {
                        _answering = false;
                        _total++;
                        if (correct) _score++;
                        _feedback = correct
                            ? '${app.l.tr('නිවැරදියි!', 'Correct!', '正解！')} ${_q.example}'
                            : '${app.l.tr('පිළිතුර', 'Answer', '答え')}: ${_q.si} · ${_q.en}. ${_q.example}';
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
            child: Text(app.l.tr('ඊළඟ', 'Next', '次へ')),
          ),
        ],
      ],
    );
  }
}

class _Progress extends ConsumerStatefulWidget {
  const _Progress();
  @override
  ConsumerState<_Progress> createState() => _ProgressState();
}

class _ProgressState extends ConsumerState<_Progress> {
  Future<List<Map<String, Object?>>>? _future;
  int? _futureRevision;
  List<Map<String, Object?>>? _lastData;
  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (app.db == null) return _empty(context, app.l.t('noData'));
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = app.db!.list('study_progress', orderBy: 'next_review ASC');
    }
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData) {
          if (snap.hasError) return _empty(context, app.l.t('noData'));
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
            if (rows.isEmpty) Text(app.l.t('noData')),
            Text(
              '${app.l.tr('ඉගෙනගත් අයිතම', 'Items studied', '学習項目')}: ${rows.length}',
            ),
            Text('${app.l.tr('අද පුනරීක්ෂණ', 'Reviews due', '今日の復習')}: $due'),
            Text(
              '${app.l.tr('නිවැරදි', 'Correct', '正解')}: $correct · ${app.l.tr('වැරදි', 'Wrong', '不正解')}: $wrong',
            ),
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
