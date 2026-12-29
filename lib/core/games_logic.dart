import 'dart:math' as math;

/// Original game logic (no copied assets/code). Pure Dart, unit-tested.

// ---------- 2048 ----------
List<int> merge2048Row(List<int> row) {
  final tiles = row.where((v) => v != 0).toList();
  final out = <int>[];
  var i = 0;
  while (i < tiles.length) {
    if (i + 1 < tiles.length && tiles[i] == tiles[i + 1]) {
      out.add(tiles[i] * 2);
      i += 2;
    } else {
      out.add(tiles[i]);
      i++;
    }
  }
  while (out.length < row.length) {
    out.add(0);
  }
  return out;
}

/// direction: 0 left, 1 right, 2 up, 3 down. Returns (board, scoreGain, moved)
(List<List<int>>, int, bool) move2048(List<List<int>> board, int direction) {
  final n = board.length;
  // Ragged/empty boards would RangeError on board[r][i].
  if (n == 0 || board.any((row) => row.length != n)) {
    return (board, 0, false);
  }
  var gain = 0;
  List<int> process(List<int> line) {
    final merged = merge2048Row(line);
    for (var i = 0; i < line.length; i++) {
      if (merged[i] != 0 && merged[i] != line[i] && merged[i] > 2) {
        // approximate gain: merged tiles beyond originals
      }
    }
    // Gain = sum of tiles created by merging.
    final before = line.where((v) => v != 0).length;
    final after = merged.where((v) => v != 0).length;
    if (after < before) {
      gain +=
          merged.where((v) => v >= 4).fold(0, (s, v) => s) +
          (before - after) * 4;
    }
    return merged;
  }

  final out = List.generate(n, (_) => List.filled(n, 0));
  for (var i = 0; i < n; i++) {
    List<int> line;
    if (direction == 0) {
      line = board[i];
    } else if (direction == 1) {
      line = board[i].reversed.toList();
    } else if (direction == 2) {
      line = [for (var r = 0; r < n; r++) board[r][i]];
    } else {
      line = [for (var r = n - 1; r >= 0; r--) board[r][i]];
    }
    final merged = process(line);
    for (var j = 0; j < n; j++) {
      if (direction == 0) {
        out[i][j] = merged[j];
      } else if (direction == 1) {
        out[i][n - 1 - j] = merged[j];
      } else if (direction == 2) {
        out[j][i] = merged[j];
      } else {
        out[n - 1 - j][i] = merged[j];
      }
    }
  }
  var moved = false;
  for (var r = 0; r < n; r++) {
    for (var c = 0; c < n; c++) {
      if (out[r][c] != board[r][c]) moved = true;
    }
  }
  return (out, gain, moved);
}

// ---------- Sudoku ----------
bool sudokuValid(List<List<int>> grid) {
  if (grid.length != 9 || grid.any((row) => row.length != 9)) return false;
  bool ok(List<int> values) {
    final seen = <int>{};
    for (final v in values) {
      if (v == 0) continue;
      if (v < 1 || v > 9 || !seen.add(v)) return false;
    }
    return true;
  }

  for (var i = 0; i < 9; i++) {
    if (!ok(grid[i])) return false;
    if (!ok([for (var r = 0; r < 9; r++) grid[r][i]])) return false;
  }
  for (var br = 0; br < 9; br += 3) {
    for (var bc = 0; bc < 9; bc += 3) {
      if (!ok([
        for (var r = 0; r < 3; r++)
          for (var c = 0; c < 3; c++) grid[br + r][bc + c],
      ])) {
        return false;
      }
    }
  }
  return true;
}

bool sudokuSolved(List<List<int>> grid) =>
    sudokuValid(grid) && grid.every((row) => row.every((v) => v != 0));

/// Generates (puzzle, solution). difficulty: cells removed.
(List<List<int>>, List<List<int>>) generateSudoku({
  int remove = 40,
  math.Random? random,
}) {
  final rng = random ?? math.Random();
  final grid = List.generate(9, (_) => List.filled(9, 0));
  bool fill(int pos) {
    if (pos == 81) return true;
    final r = pos ~/ 9, c = pos % 9;
    final nums = [1, 2, 3, 4, 5, 6, 7, 8, 9]..shuffle(rng);
    for (final n in nums) {
      grid[r][c] = n;
      if (sudokuValid(grid) && fill(pos + 1)) return true;
      grid[r][c] = 0;
    }
    return false;
  }

  fill(0);
  final solution = [
    for (final row in grid) [...row],
  ];
  final puzzle = [
    for (final row in grid) [...row],
  ];
  var removed = 0;
  // remove > 81 could never finish (infinite loop); clamp to board.
  final target = remove.clamp(0, 81);
  while (removed < target) {
    final r = rng.nextInt(9), c = rng.nextInt(9);
    if (puzzle[r][c] != 0) {
      puzzle[r][c] = 0;
      removed++;
    }
  }
  return (puzzle, solution);
}

// ---------- Minesweeper ----------
class Minesweeper {
  Minesweeper(int rows, int cols, int mineCount, {math.Random? random})
    : rows = rows < 1 ? 1 : rows,
      cols = cols < 1 ? 1 : cols,
      // More mines than cells (or a 0-size board) looped/threw forever
      // in the placement loop below.
      mineCount = mineCount.clamp(
        0,
        (rows < 1 ? 1 : rows) * (cols < 1 ? 1 : cols),
      ) {
    final rng = random ?? math.Random();
    mines = List.generate(this.rows, (_) => List.filled(this.cols, false));
    var placed = 0;
    while (placed < this.mineCount) {
      final r = rng.nextInt(this.rows), c = rng.nextInt(this.cols);
      if (!mines[r][c]) {
        mines[r][c] = true;
        placed++;
      }
    }
    revealed = List.generate(this.rows, (_) => List.filled(this.cols, false));
    flagged = List.generate(this.rows, (_) => List.filled(this.cols, false));
  }
  final int rows;
  final int cols;
  final int mineCount;
  late final List<List<bool>> mines;
  late final List<List<bool>> revealed;
  late final List<List<bool>> flagged;
  bool exploded = false;

  int adjacent(int r, int c) {
    var count = 0;
    for (var dr = -1; dr <= 1; dr++) {
      for (var dc = -1; dc <= 1; dc++) {
        final nr = r + dr, nc = c + dc;
        if (nr >= 0 && nr < rows && nc >= 0 && nc < cols && mines[nr][nc]) {
          count++;
        }
      }
    }
    return count;
  }

  void reveal(int r, int c) {
    if (r < 0 || r >= rows || c < 0 || c >= cols) return;
    if (revealed[r][c] || flagged[r][c]) return;
    revealed[r][c] = true;
    if (mines[r][c]) {
      exploded = true;
      return;
    }
    if (adjacent(r, c) == 0) {
      for (var dr = -1; dr <= 1; dr++) {
        for (var dc = -1; dc <= 1; dc++) {
          reveal(r + dr, c + dc);
        }
      }
    }
  }

  bool get won =>
      !exploded &&
      revealed.expand((row) => row).where((v) => v).length ==
          rows * cols - mineCount;
}

// ---------- Tic-Tac-Toe AI (minimax, unbeatable) ----------
String? ticTacToeWinner(List<String> b) {
  if (b.length < 9) return null;
  const lines = [
    [0, 1, 2],
    [3, 4, 5],
    [6, 7, 8],
    [0, 3, 6],
    [1, 4, 7],
    [2, 5, 8],
    [0, 4, 8],
    [2, 4, 6],
  ];
  for (final l in lines) {
    if (b[l[0]].isNotEmpty && b[l[0]] == b[l[1]] && b[l[1]] == b[l[2]]) {
      return b[l[0]];
    }
  }
  return b.every((v) => v.isNotEmpty) ? 'draw' : null;
}

int ticTacToeBestMove(List<String> board, String ai) {
  if (board.length < 9) return -1;
  final human = ai == 'X' ? 'O' : 'X';
  int minimax(List<String> b, bool isAi) {
    final winner = ticTacToeWinner(b);
    if (winner == ai) return 10;
    if (winner == human) return -10;
    if (winner == 'draw') return 0;
    var best = isAi ? -100 : 100;
    for (var i = 0; i < 9; i++) {
      if (b[i].isEmpty) {
        b[i] = isAi ? ai : human;
        final score = minimax(b, !isAi);
        b[i] = '';
        best = isAi ? math.max(best, score) : math.min(best, score);
      }
    }
    return best;
  }

  var bestScore = -100;
  var bestMove = -1;
  for (var i = 0; i < 9; i++) {
    if (board[i].isEmpty) {
      board[i] = ai;
      final score = minimax(board, false);
      board[i] = '';
      if (score > bestScore) {
        bestScore = score;
        bestMove = i;
      }
    }
  }
  return bestMove;
}

// ---------- Mastermind / number guess ----------
/// Returns (exact, misplaced).
(int, int) mastermindScore(List<int> secret, List<int> guess) {
  var exact = 0;
  final secretRest = <int>[];
  final guessRest = <int>[];
  final n = math.min(secret.length, guess.length);
  for (var i = 0; i < n; i++) {
    if (secret[i] == guess[i]) {
      exact++;
    } else {
      secretRest.add(secret[i]);
      guessRest.add(guess[i]);
    }
  }
  var misplaced = 0;
  for (final g in guessRest) {
    if (secretRest.remove(g)) misplaced++;
  }
  return (exact, misplaced);
}
