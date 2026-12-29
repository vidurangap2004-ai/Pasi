import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/games_logic.dart';
import 'study_data.dart' show kanjiData, kanaChart;

/// Original offline games (no third-party assets). Scores/streaks saved
/// in settings; learning games feed study_progress.
class GamesScreen extends ConsumerWidget {
  const GamesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final today = DateTime.now();
    final dailySeed = today.year * 10000 + today.month * 100 + today.day;
    final games = <(String, String, Widget)>[
      ('🔢', '2048', const Game2048()),
      ('🐍', 'Snake සර්පයා', const SnakeGame()),
      ('🃏', 'Memory Match (kana)', const MemoryGame()),
      ('🧩', 'Sudoku', const SudokuGame()),
      ('💣', 'Minesweeper', const MinesweeperGame()),
      ('❌', 'Tic-Tac-Toe vs AI', const TicTacToeGame()),
      ('漢', 'Kanji Quiz', const KanjiQuizGame()),
      ('⌨️', 'Kana Typing Race', const KanaTypingGame()),
      ('🎯', 'Number Mastermind', const MastermindGame()),
    ];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.emoji_events),
            title: Text('දෛනික අභියෝගය Daily challenge #$dailySeed'),
            subtitle: Text(
              'අද ක්‍රීඩා කළ: ${app.settings['games_played_today'] ?? 0} · '
              'Streak: ${app.settings['games_streak'] ?? 0} දින',
            ),
          ),
        ),
        SwitchListTile(
          title: Text(app.l.tr('කම්පනය', 'Vibration', 'バイブレーション')),
          value: app.settings['games_vibration'] != 'false',
          onChanged: (v) => app.setSetting('games_vibration', '$v'),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
          ),
          itemCount: games.length,
          itemBuilder: (context, i) {
            final g = games[i];
            final best = app.settings['game_best_${g.$2}'];
            return Card(
              child: InkWell(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => g.$3),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(g.$1, style: const TextStyle(fontSize: 28)),
                      Flexible(
                        child: Text(
                          g.$2,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      if (best != null)
                        Text(
                          'Best: $best',
                          style: const TextStyle(fontSize: 11),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        const Text(
          'සියලු ක්‍රීඩා මුල් නිර්මාණ (original code, no third-party assets), '
          'offline වැඩ කරයි.',
          style: TextStyle(fontSize: 11),
        ),
      ],
    );
  }
}

/// Last time each game counted as "played" in this session. Games that
/// report a score on every move/answer (2048, quizzes) must not inflate
/// the played counter, streak or study_progress with every tap.
final _lastCountedPlay = <String, DateTime>{};

Future<void> recordScore(
  AppState app,
  String game,
  int score, {
  bool study = false,
}) async {
  final best = int.tryParse(app.settings['game_best_$game'] ?? '') ?? 0;
  if (score > best) await app.setSetting('game_best_$game', '$score');
  final now = DateTime.now();
  final last = _lastCountedPlay[game];
  if (last != null && now.difference(last) < const Duration(minutes: 2)) {
    return; // best already saved; do not count this as another play
  }
  _lastCountedPlay[game] = now;
  final today = DateTime.now();
  final todayKey = '${today.year}-${today.month}-${today.day}';
  if (app.settings['games_last_day'] != todayKey) {
    final yesterday = today.subtract(const Duration(days: 1));
    final streak =
        app.settings['games_last_day'] ==
            '${yesterday.year}-${yesterday.month}-${yesterday.day}'
        ? (int.tryParse(app.settings['games_streak'] ?? '') ?? 0) + 1
        : 1;
    await app.setSetting('games_streak', '$streak');
    await app.setSetting('games_last_day', todayKey);
    await app.setSetting('games_played_today', '1');
  } else {
    final played =
        (int.tryParse(app.settings['games_played_today'] ?? '') ?? 0) + 1;
    await app.setSetting('games_played_today', '$played');
  }
  if (app.settings['games_vibration'] != 'false') {
    HapticFeedback.lightImpact();
  }
  if (study) {
    try {
      await app.db?.insert('study_progress', {
        'item_key': 'game:$game:${today.millisecondsSinceEpoch}',
        'item_type': 'game',
        'level': game,
        'interval_days': 0,
        'ease': 2.5,
        'repetitions': 1,
        'correct': score,
        'wrong': 0,
        'next_review':
            '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}',
      });
    } catch (_) {
      // recordScore is called unawaited from game taps; a DB failure
      // must not become an uncaught async error.
    }
  }
  app.bump();
}

class _GameScaffold extends StatelessWidget {
  const _GameScaffold({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      // Scrollable so board + controls never overflow on small screens.
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: child,
      ),
    );
  }
}

// ---------- 2048 ----------
class Game2048 extends ConsumerStatefulWidget {
  const Game2048({super.key});
  @override
  ConsumerState<Game2048> createState() => _Game2048State();
}

class _Game2048State extends ConsumerState<Game2048> {
  List<List<int>> _board = List.generate(4, (_) => List.filled(4, 0));
  int _score = 0;
  bool _recorded = false;

  bool get _gameOver {
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        if (_board[r][c] == 0) return false;
        if (c < 3 && _board[r][c] == _board[r][c + 1]) return false;
        if (r < 3 && _board[r][c] == _board[r + 1][c]) return false;
      }
    }
    return true;
  }

  final _rng = math.Random();

  @override
  void initState() {
    super.initState();
    _spawn();
    _spawn();
  }

  void _spawn() {
    final empty = <(int, int)>[];
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        if (_board[r][c] == 0) empty.add((r, c));
      }
    }
    if (empty.isEmpty) return;
    final (r, c) = empty[_rng.nextInt(empty.length)];
    _board[r][c] = _rng.nextDouble() < 0.9 ? 2 : 4;
  }

  void _move(int direction) {
    final (next, gain, moved) = move2048(_board, direction);
    if (!moved) return;
    setState(() {
      _board = next;
      _score += gain;
      _spawn();
    });
    if (_gameOver && !_recorded) {
      _recorded = true;
      recordScore(ref.read(appStateProvider), '2048', _score);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _GameScaffold(
      title: '2048 · ලකුණු $_score',
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
              ),
              itemCount: 16,
              itemBuilder: (context, i) {
                final v = _board[i ~/ 4][i % 4];
                return Container(
                  decoration: BoxDecoration(
                    color: v == 0
                        ? Theme.of(context).colorScheme.surfaceContainerHighest
                        : Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Center(
                    child: Text(
                      v == 0 ? '' : '$v',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => _move(0),
              ),
              Column(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: () => _move(2),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_downward),
                    onPressed: () => _move(3),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.arrow_forward),
                onPressed: () => _move(1),
              ),
            ],
          ),
          TextButton(
            onPressed: () => setState(() {
              _board = List.generate(4, (_) => List.filled(4, 0));
              _score = 0;
              _recorded = false;
              _spawn();
              _spawn();
            }),
            child: const Text('නැවත ආරම්භ කරන්න Restart'),
          ),
        ],
      ),
    );
  }
}

// ---------- Snake ----------
class SnakeGame extends ConsumerStatefulWidget {
  const SnakeGame({super.key});
  @override
  ConsumerState<SnakeGame> createState() => _SnakeState();
}

class _SnakeState extends ConsumerState<SnakeGame> {
  static const _n = 16;
  List<(int, int)> _snake = [(8, 8), (8, 7), (8, 6)];
  (int, int) _food = (4, 4);
  (int, int) _dir = (0, 1);
  Timer? _timer;
  bool _paused = false;
  bool _over = false;
  final _rng = math.Random();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 220), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    if (_paused || _over || !mounted) return;
    final head = (_snake.first.$1 + _dir.$1, _snake.first.$2 + _dir.$2);
    // The tail cell vacates this tick (unless eating), so moving into
    // it is not a collision.
    final body = head == _food ? _snake : _snake.sublist(0, _snake.length - 1);
    if (head.$1 < 0 ||
        head.$1 >= _n ||
        head.$2 < 0 ||
        head.$2 >= _n ||
        body.contains(head)) {
      setState(() => _over = true);
      recordScore(ref.read(appStateProvider), 'Snake සර්පයා', _snake.length);
      return;
    }
    setState(() {
      _snake = [head, ..._snake];
      if (head == _food) {
        // Pick from free cells: rejection sampling loops forever once
        // the snake fills the board (a perfect game froze the app).
        final free = [
          for (var r = 0; r < _n; r++)
            for (var c = 0; c < _n; c++)
              if (!_snake.contains((r, c))) (r, c),
        ];
        if (free.isEmpty) {
          _over = true;
        } else {
          _food = free[_rng.nextInt(free.length)];
        }
      } else {
        _snake.removeLast();
      }
    });
  }

  void _setDir((int, int) dir) {
    // Reversing straight into the neck is an instant unfair death.
    if (_snake.length > 1 && dir == (-_dir.$1, -_dir.$2)) return;
    _dir = dir;
  }

  void _restart() {
    setState(() {
      _snake = [(8, 8), (8, 7), (8, 6)];
      _food = (4, 4);
      _dir = (0, 1);
      _paused = false;
      _over = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _GameScaffold(
      title: 'Snake · දිග ${_snake.length}${_over ? ' · ඉවරයි!' : ''}',
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: _n,
              ),
              itemCount: _n * _n,
              itemBuilder: (context, i) {
                final cell = (i ~/ _n, i % _n);
                final color = _snake.contains(cell)
                    ? Colors.green
                    : cell == _food
                    ? Colors.red
                    : Theme.of(context).colorScheme.surfaceContainerHighest;
                return Container(
                  margin: const EdgeInsets.all(0.5),
                  color: color,
                );
              },
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => _setDir((0, -1)),
              ),
              Column(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_upward),
                    onPressed: () => _setDir((-1, 0)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_downward),
                    onPressed: () => _setDir((1, 0)),
                  ),
                ],
              ),
              IconButton(
                icon: const Icon(Icons.arrow_forward),
                onPressed: () => _setDir((0, 1)),
              ),
              IconButton(
                icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
                onPressed: () => setState(() => _paused = !_paused),
              ),
            ],
          ),
          if (_over)
            FilledButton.icon(
              icon: const Icon(Icons.restart_alt),
              label: Text(
                L10n(ref.read(appStateProvider).language).t('restart'),
              ),
              onPressed: _restart,
            ),
        ],
      ),
    );
  }
}

// ---------- Memory Match (kana) ----------
class MemoryGame extends ConsumerStatefulWidget {
  const MemoryGame({super.key});
  @override
  ConsumerState<MemoryGame> createState() => _MemoryState();
}

class _MemoryState extends ConsumerState<MemoryGame> {
  late final List<String> _cards;
  final _open = <int>{};
  final _matched = <int>{};
  int _moves = 0;

  @override
  void initState() {
    super.initState();
    final kana = kanaChart.take(8).map((k) => k.hiragana).toList();
    _cards = [...kana, ...kana]..shuffle(math.Random());
  }

  void _tap(int i) {
    if (_open.contains(i) || _matched.contains(i) || _open.length >= 2) {
      return;
    }
    setState(() => _open.add(i));
    if (_open.length == 2) {
      _moves++;
      final pair = _open.toList();
      if (_cards[pair[0]] == _cards[pair[1]]) {
        setState(() {
          _matched.addAll(pair);
          _open.clear();
        });
        if (_matched.length == _cards.length) {
          recordScore(
            ref.read(appStateProvider),
            'Memory Match (kana)',
            math.max(10, 100 - _moves),
            study: true,
          );
        }
      } else {
        Future<void>.delayed(const Duration(milliseconds: 700), () {
          if (mounted) setState(() => _open.clear());
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _GameScaffold(
      title: 'Memory Match · moves $_moves',
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 4,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
        ),
        itemCount: _cards.length,
        itemBuilder: (context, i) {
          final shown = _open.contains(i) || _matched.contains(i);
          return Card(
            color: _matched.contains(i)
                ? Theme.of(context).colorScheme.primaryContainer
                : null,
            child: InkWell(
              onTap: () => _tap(i),
              child: Center(
                child: Text(
                  shown ? _cards[i] : '?',
                  style: const TextStyle(fontSize: 28),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------- Sudoku ----------
class SudokuGame extends ConsumerStatefulWidget {
  const SudokuGame({super.key});
  @override
  ConsumerState<SudokuGame> createState() => _SudokuState();
}

class _SudokuState extends ConsumerState<SudokuGame> {
  late List<List<int>> _puzzle;
  late List<List<int>> _solution;
  late List<List<int>> _grid;
  (int, int)? _selected;
  bool _recorded = false;

  @override
  void initState() {
    super.initState();
    _newGame(40);
  }

  void _newGame(int remove) {
    final (puzzle, solution) = generateSudoku(remove: remove);
    _puzzle = puzzle;
    _solution = solution;
    _grid = [
      for (final row in puzzle) [...row],
    ];
    _selected = null;
    _recorded = false;
  }

  @override
  Widget build(BuildContext context) {
    final solved = sudokuSolved(_grid);
    return _GameScaffold(
      title: solved ? 'Sudoku · සම්පූර්ණයි! 🎉' : 'Sudoku',
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              for (final (label, remove) in [
                ('Easy', 30),
                ('Medium', 45),
                ('Hard', 55),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: OutlinedButton(
                    onPressed: () => setState(() => _newGame(remove)),
                    child: Text(label),
                  ),
                ),
            ],
          ),
          AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 9,
              ),
              itemCount: 81,
              itemBuilder: (context, i) {
                final r = i ~/ 9, c = i % 9;
                final given = _puzzle[r][c] != 0;
                final wrong =
                    _grid[r][c] != 0 && _grid[r][c] != _solution[r][c];
                return InkWell(
                  onTap: given
                      ? null
                      : () => setState(() => _selected = (r, c)),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.grey.shade400,
                        width: 0.5,
                      ),
                      color: _selected == (r, c)
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                    ),
                    child: Center(
                      child: Text(
                        _grid[r][c] == 0 ? '' : '${_grid[r][c]}',
                        style: TextStyle(
                          fontWeight: given
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: wrong ? Colors.red : null,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Wrap(
            spacing: 6,
            children: [
              for (var n = 1; n <= 9; n++)
                ActionChip(
                  label: Text('$n'),
                  onPressed: () {
                    if (_selected == null) return;
                    setState(() => _grid[_selected!.$1][_selected!.$2] = n);
                    if (sudokuSolved(_grid) && !_recorded) {
                      _recorded = true;
                      recordScore(ref.read(appStateProvider), 'Sudoku', 100);
                    }
                  },
                ),
              ActionChip(
                label: const Text('⌫'),
                onPressed: () {
                  if (_selected == null) return;
                  setState(() => _grid[_selected!.$1][_selected!.$2] = 0);
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------- Minesweeper ----------
class MinesweeperGame extends ConsumerStatefulWidget {
  const MinesweeperGame({super.key});
  @override
  ConsumerState<MinesweeperGame> createState() => _MinesweeperState();
}

class _MinesweeperState extends ConsumerState<MinesweeperGame> {
  Minesweeper _game = Minesweeper(9, 9, 10);
  bool _flagMode = false;

  @override
  Widget build(BuildContext context) {
    return _GameScaffold(
      title: _game.exploded
          ? 'Minesweeper · 💥'
          : _game.won
          ? 'Minesweeper · දිනුවා! 🎉'
          : 'Minesweeper',
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilterChip(
                label: const Text('🚩 Flag mode'),
                selected: _flagMode,
                onSelected: (v) => setState(() => _flagMode = v),
              ),
              TextButton(
                onPressed: () => setState(() => _game = Minesweeper(9, 9, 10)),
                child: const Text('නැවත Restart'),
              ),
            ],
          ),
          AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 9,
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
              ),
              itemCount: 81,
              itemBuilder: (context, i) {
                final r = i ~/ 9, c = i % 9;
                final revealed = _game.revealed[r][c];
                final label = _game.flagged[r][c]
                    ? '🚩'
                    : !revealed
                    ? ''
                    : _game.mines[r][c]
                    ? '💣'
                    : _game.adjacent(r, c) == 0
                    ? ''
                    : '${_game.adjacent(r, c)}';
                return InkWell(
                  onTap: () {
                    if (_game.exploded || _game.won) return;
                    setState(() {
                      if (_flagMode) {
                        if (!_game.revealed[r][c]) {
                          _game.flagged[r][c] = !_game.flagged[r][c];
                        }
                      } else {
                        _game.reveal(r, c);
                        if (_game.won) {
                          recordScore(
                            ref.read(appStateProvider),
                            'Minesweeper',
                            100,
                          );
                        }
                      }
                    });
                  },
                  child: Container(
                    color: revealed
                        ? Theme.of(context).colorScheme.surfaceContainerHighest
                        : Theme.of(context).colorScheme.primaryContainer,
                    child: Center(child: Text(label)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ---------- Tic-Tac-Toe ----------
class TicTacToeGame extends ConsumerStatefulWidget {
  const TicTacToeGame({super.key});
  @override
  ConsumerState<TicTacToeGame> createState() => _TicTacToeState();
}

class _TicTacToeState extends ConsumerState<TicTacToeGame> {
  List<String> _board = List.filled(9, '');

  void _tap(int i) {
    if (_board[i].isNotEmpty || ticTacToeWinner(_board) != null) return;
    setState(() => _board[i] = 'X');
    if (ticTacToeWinner(_board) == null) {
      final move = ticTacToeBestMove([..._board], 'O');
      if (move >= 0) setState(() => _board[move] = 'O');
    }
    final winner = ticTacToeWinner(_board);
    if (winner != null) {
      recordScore(
        ref.read(appStateProvider),
        'Tic-Tac-Toe vs AI',
        winner == 'draw'
            ? 50
            : winner == 'X'
            ? 100
            : 10,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final winner = ticTacToeWinner(_board);
    return _GameScaffold(
      title: winner == null
          ? 'Tic-Tac-Toe · ඔබ X'
          : winner == 'draw'
          ? 'සමයි Draw'
          : winner == 'X'
          ? 'ඔබ දිනුවා! 🎉'
          : 'AI දිනුවා',
      child: Column(
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: GridView.builder(
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: 9,
              itemBuilder: (context, i) => Card(
                child: InkWell(
                  onTap: () => _tap(i),
                  child: Center(
                    child: Text(
                      _board[i],
                      style: const TextStyle(fontSize: 44),
                    ),
                  ),
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _board = List.filled(9, '')),
            child: const Text('නැවත Restart'),
          ),
        ],
      ),
    );
  }
}

// ---------- Kanji Quiz ----------
class KanjiQuizGame extends ConsumerStatefulWidget {
  const KanjiQuizGame({super.key});
  @override
  ConsumerState<KanjiQuizGame> createState() => _KanjiQuizState();
}

class _KanjiQuizState extends ConsumerState<KanjiQuizGame> {
  final _rng = math.Random();
  int _score = 0;
  int _round = 0;
  late int _answer;
  late List<int> _options;

  @override
  void initState() {
    super.initState();
    _next();
  }

  void _next() {
    _answer = _rng.nextInt(kanjiData.length);
    final options = {_answer};
    while (options.length < 4) {
      options.add(_rng.nextInt(kanjiData.length));
    }
    _options = options.toList()..shuffle(_rng);
  }

  @override
  Widget build(BuildContext context) {
    final kanji = kanjiData[_answer];
    return _GameScaffold(
      title: 'Kanji Quiz · ලකුණු $_score/$_round',
      child: Column(
        children: [
          Text(kanji.char, style: const TextStyle(fontSize: 90)),
          const Text('අර්ථය කුමක්ද? What does it mean?'),
          const SizedBox(height: 16),
          for (final option in _options)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    setState(() {
                      _round++;
                      if (option == _answer) _score++;
                      _next();
                    });
                    recordScore(
                      ref.read(appStateProvider),
                      'Kanji Quiz',
                      _score * 10,
                      study: true,
                    );
                  },
                  child: Text(
                    '${kanjiData[option].si} · ${kanjiData[option].en}',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------- Kana Typing ----------
class KanaTypingGame extends ConsumerStatefulWidget {
  const KanaTypingGame({super.key});
  @override
  ConsumerState<KanaTypingGame> createState() => _KanaTypingState();
}

class _KanaTypingState extends ConsumerState<KanaTypingGame> {
  final _rng = math.Random();
  final _input = TextEditingController();
  int _score = 0;
  late int _index;
  DateTime _started = DateTime.now();
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _index = _rng.nextInt(kanaChart.length);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kana = kanaChart[_index];
    return _GameScaffold(
      title: 'Kana Typing · ලකුණු $_score',
      child: Column(
        children: [
          Text(kana.hiragana, style: const TextStyle(fontSize: 80)),
          const Text('Romaji එක type කරන්න'),
          TextField(
            controller: _input,
            autofocus: true,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onSubmitted: (value) {
              final l = L10n(ref.read(appStateProvider).language);
              if (value.trim().toLowerCase() == kana.romaji.toLowerCase()) {
                setState(() {
                  _score++;
                  _feedback = '✅ ${kana.hiragana} = ${kana.romaji}';
                  _index = _rng.nextInt(kanaChart.length);
                });
                recordScore(
                  ref.read(appStateProvider),
                  'Kana Typing Race',
                  _score * 10,
                  study: true,
                );
              } else {
                setState(
                  () => _feedback =
                      '❌ ${l.tr('හරි පිළිතුර', 'Correct answer', '正解')}: '
                      '${kana.romaji}',
                );
              }
              _input.clear();
            },
          ),
          if (_feedback != null) Text(_feedback!),
          Text('වේලාව: ${DateTime.now().difference(_started).inSeconds}s'),
          TextButton(
            onPressed: () => setState(() {
              _score = 0;
              _feedback = null;
              _started = DateTime.now();
            }),
            child: const Text('නැවත Restart'),
          ),
        ],
      ),
    );
  }
}

// ---------- Mastermind ----------
class MastermindGame extends ConsumerStatefulWidget {
  const MastermindGame({super.key});
  @override
  ConsumerState<MastermindGame> createState() => _MastermindState();
}

class _MastermindState extends ConsumerState<MastermindGame> {
  final _rng = math.Random();
  late List<int> _secret;
  final _input = TextEditingController();
  final _history = <String>[];
  String? _error;
  bool _won = false;

  @override
  void initState() {
    super.initState();
    _secret = List.generate(4, (_) => _rng.nextInt(10));
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _GameScaffold(
      title: 'Number Mastermind · ඉලක්කම් 4',
      child: Column(
        children: [
          const Text('රහස් ඉලක්කම් 4 අනුමාන කරන්න. ● = හරි තැන, ○ = වැරදි තැන'),
          TextField(
            controller: _input,
            keyboardType: TextInputType.number,
            maxLength: 4,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onSubmitted: (value) {
              if (_won) return;
              final guess = value
                  .trim()
                  .split('')
                  .map(int.tryParse)
                  .whereType<int>()
                  .toList();
              if (guess.length != 4 || value.trim().length != 4) {
                setState(
                  () => _error = L10n(ref.read(appStateProvider).language).tr(
                    'ඉලක්කම් 4ක් ඇතුළත් කරන්න.',
                    'Enter exactly 4 digits.',
                    '数字を4つ入力してください。',
                  ),
                );
                return;
              }
              _error = null;
              final (exact, misplaced) = mastermindScore(_secret, guess);
              setState(() {
                _history.insert(0, '$value → ${'●' * exact}${'○' * misplaced}');
              });
              _input.clear();
              if (exact == 4) {
                setState(() => _won = true);
                recordScore(
                  ref.read(appStateProvider),
                  'Number Mastermind',
                  math.max(10, 100 - _history.length * 10),
                );
              }
            },
          ),
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          for (final h in _history) ListTile(title: Text(h)),
          TextButton(
            onPressed: () => setState(() {
              _secret = List.generate(4, (_) => _rng.nextInt(10));
              _history.clear();
              _error = null;
              _won = false;
            }),
            child: const Text('නව ක්‍රීඩාව New game'),
          ),
        ],
      ),
    );
  }
}
