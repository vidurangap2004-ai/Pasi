import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/logic.dart' show fmtDate;
import '../core/notifications.dart';

/// Pomodoro / focus timer linked to Japanese study and tasks (pure Dart).
class PomodoroScreen extends ConsumerStatefulWidget {
  const PomodoroScreen({super.key});
  @override
  ConsumerState<PomodoroScreen> createState() => _PomodoroState();
}

class _PomodoroState extends ConsumerState<PomodoroScreen> {
  int _minutes = 25;
  int _secondsLeft = 25 * 60;
  bool _running = false;
  bool _break = false;
  int _sessions = 0;
  Timer? _timer;
  String _focus = 'Japanese study / ජපන් අධ්‍යාපනය';

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _toggle() {
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
      return;
    }
    setState(() => _running = true);
    _timer?.cancel(); // never two periodic timers
    _timer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        t.cancel();
        final wasBreak = _break;
        setState(() {
          _running = false;
          _break = !wasBreak;
          if (!wasBreak) _sessions++;
          _secondsLeft = (_break ? 5 : _minutes) * 60;
        });
        try {
          await NotificationService.showNow(
            id: 730001,
            title: wasBreak
                ? 'විවේකය ඉවරයි Break over'
                : 'සැසිය සම්පූර්ණයි Session complete',
            body: wasBreak
                ? 'නැවත අවධානය යොමු කරන්න.'
                : 'විනාඩි 5ක විවේකයක් ගන්න.',
          );
        } catch (_) {
          // Notification failure must not break the timer.
        }
        // Log study session progress (skipped silently if the DB failed).
        // ref.read after dispose throws, so re-check mounted after the
        // notification await above.
        if (!wasBreak && mounted) {
          final app = ref.read(appStateProvider);
          try {
            await app.db?.insert('study_progress', {
              'item_key': 'pomodoro:${DateTime.now().millisecondsSinceEpoch}',
              'item_type': 'pomodoro',
              'level': _focus,
              'interval_days': 0,
              'ease': 2.5,
              'repetitions': 1,
              'correct': 1,
              'wrong': 0,
              'next_review': fmtDate(DateTime.now()),
            });
            app.bump();
          } catch (_) {
            // Logging a session must not surface as an uncaught error
            // from a timer callback.
          }
        }
        return;
      }
      setState(() => _secondsLeft--);
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(ref.watch(appStateProvider.select((a) => a.language)));
    final mm = (_secondsLeft ~/ 60).toString().padLeft(2, '0');
    final ss = (_secondsLeft % 60).toString().padLeft(2, '0');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          l.tr('අවධානය (Pomodoro)', 'Focus timer (Pomodoro)', '集中タイマー（ポモドーロ）'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        Center(
          child: Text(
            '$mm:$ss',
            style: Theme.of(context).textTheme.displayLarge,
          ),
        ),
        Center(
          child: Text(
            _break
                ? l.tr('විවේකය (විනාඩි 5)', 'Break (5 min)', '休憩（5分）')
                : '${l.tr('අවධානය', 'Focus', '集中')} · '
                      '${l.tr('සැසි', 'Sessions', 'セッション')} $_sessions',
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (final m in [15, 25, 45, 60])
              ChoiceChip(
                label: Text(l.tr('විනාඩි $m', '$m min', '$m分')),
                selected: _minutes == m,
                onSelected: (_) => setState(() {
                  _minutes = m;
                  if (!_running && !_break) _secondsLeft = m * 60;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _focus,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: l.tr('අවධානය', 'Focus on', '集中するもの'),
            border: const OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(
              value: 'Japanese study / ජපන් අධ්‍යාපනය',
              child: Text('Japanese study / ජපන් අධ්‍යාපනය'),
            ),
            DropdownMenuItem(
              value: 'Task / කාර්යය',
              child: Text('Task / කාර්යය'),
            ),
            DropdownMenuItem(value: 'Work / වැඩ', child: Text('Work / වැඩ')),
            DropdownMenuItem(
              value: 'Reading / කියවීම',
              child: Text('Reading / කියවීම'),
            ),
          ],
          onChanged: (v) => setState(() => _focus = v ?? _focus),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              icon: Icon(_running ? Icons.pause : Icons.play_arrow),
              label: Text(_running ? l.t('pause') : l.t('start')),
              onPressed: _toggle,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.restart_alt),
              label: Text(l.t('restart')),
              onPressed: () => setState(() {
                _timer?.cancel();
                _running = false;
                _break = false;
                _secondsLeft = _minutes * 60;
              }),
            ),
          ],
        ),
      ],
    );
  }
}

/// Global search across modules (tasks, finance, documents, generic
/// records, study progress).
class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key, required this.goTo});
  final void Function(int moduleIndex) goTo;
  @override
  ConsumerState<GlobalSearchScreen> createState() => _SearchState();
}

class _SearchState extends ConsumerState<GlobalSearchScreen> {
  final _query = TextEditingController();
  List<(String, String, int)> _results = const [];
  Timer? _debounce;
  bool _busy = false;
  int _generation = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  // (table, l10n key for the module label, module index)
  static const _sources = <(String, String, int)>[
    ('tasks', 'planner', 1),
    ('transactions', 'finance', 2),
    ('documents', 'documents', 4),
    ('work_shifts', 'work', 5),
    ('transport_routes', 'transport', 6),
    ('shopping_items', 'food', 7),
    ('recipes', 'food', 7),
    ('habits', 'wellness', 8),
    ('library_items', 'library', 11),
    ('travel_plans', 'travel', 12),
    ('accounts', 'finance', 2),
    ('debts', 'finance', 2),
  ];

  Future<void> _search() async {
    if (!mounted) return;
    final generation = ++_generation;
    final q = _query.text.trim().toLowerCase();
    if (q.isEmpty) {
      setState(() {
        _results = const [];
        _busy = false;
      });
      return;
    }
    setState(() => _busy = true);
    final app = ref.read(appStateProvider);
    final out = <(String, String, int)>[];
    for (final (table, label, index) in _sources) {
      try {
        final rows = await app.db?.list(table) ?? const [];
        for (final r in rows) {
          final haystack =
              '${r['title'] ?? ''} ${r['category'] ?? ''} ${r['note'] ?? ''} ${r['employer'] ?? ''}'
                  .toLowerCase();
          if (haystack.contains(q)) {
            out.add(('${r['title'] ?? r['employer'] ?? table}', label, index));
          }
        }
      } catch (_) {
        // Table may not exist in older DBs; skip.
      }
    }
    // Ignore stale results if a newer search started meanwhile.
    if (mounted && generation == _generation) {
      setState(() {
        _results = out.take(60).toList();
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(ref.watch(appStateProvider.select((a) => a.language)));
    return Scaffold(
      appBar: AppBar(
        title: Text(l.tr('සියල්ල සොයන්න', 'Global search', '全体検索')),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              controller: _query,
              autofocus: true,
              decoration: InputDecoration(
                hintText: l.tr(
                  'කාර්ය, වියදම්, ලේඛන…',
                  'Tasks, expenses, documents…',
                  'タスク・支出・書類…',
                ),
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.search),
              ),
              onSubmitted: (_) => _search(),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 300), _search);
              },
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: _results.isEmpty
                ? Center(
                    child: Text(
                      _query.text.trim().isEmpty
                          ? l.tr(
                              'ප්‍රතිඵල මෙහි පෙන්වයි.',
                              'Results will appear here.',
                              '結果がここに表示されます。',
                            )
                          : l.tr('ප්‍රතිඵල නැත.', 'No results.', '結果がありません。'),
                    ),
                  )
                : ListView.builder(
                    itemCount: _results.length,
                    itemBuilder: (context, i) {
                      final r = _results[i];
                      return ListTile(
                        leading: const Icon(Icons.search),
                        title: Text(r.$1),
                        subtitle: Text(l.t(r.$2)),
                        onTap: () {
                          Navigator.pop(context);
                          widget.goTo(r.$3);
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
