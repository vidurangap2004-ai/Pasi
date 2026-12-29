import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/games_logic.dart';

void main() {
  test('2048 merge row', () {
    expect(merge2048Row([2, 2, 4, 0]), [4, 4, 0, 0]);
    expect(merge2048Row([2, 2, 2, 2]), [4, 4, 0, 0]);
    expect(merge2048Row([4, 0, 4, 4]), [8, 4, 0, 0]);
    expect(merge2048Row([2, 4, 8, 16]), [2, 4, 8, 16]);
  });

  test('2048 move directions', () {
    final board = [
      [2, 2, 0, 0],
      [0, 0, 0, 0],
      [0, 0, 0, 0],
      [0, 0, 0, 0],
    ];
    final (left, _, moved) = move2048(board, 0);
    expect(left[0], [4, 0, 0, 0]);
    expect(moved, isTrue);
    final (right, _, _) = move2048(board, 1);
    expect(right[0], [0, 0, 0, 4]);
  });

  test('sudoku generation is valid and solvable', () {
    final (puzzle, solution) = generateSudoku(remove: 40, random: Random(7));
    expect(sudokuValid(puzzle), isTrue);
    expect(sudokuSolved(solution), isTrue);
    expect(puzzle.expand((r) => r).where((v) => v == 0).length, 40);
  });

  test('minesweeper reveal and win logic', () {
    final game = Minesweeper(3, 3, 1, random: Random(1));
    final mine = [
      for (var r = 0; r < 3; r++)
        for (var c = 0; c < 3; c++)
          if (game.mines[r][c]) (r, c),
    ].single;
    game.reveal(mine.$1, mine.$2);
    expect(game.exploded, isTrue);
    final game2 = Minesweeper(3, 3, 1, random: Random(1));
    for (var r = 0; r < 3; r++) {
      for (var c = 0; c < 3; c++) {
        if (!game2.mines[r][c]) game2.reveal(r, c);
      }
    }
    expect(game2.won, isTrue);
  });

  test('tic-tac-toe AI blocks and wins', () {
    // AI (O) must block X winning row.
    expect(ticTacToeBestMove(['X', 'X', '', '', 'O', '', '', '', ''], 'O'), 2);
    // AI takes winning move.
    expect(ticTacToeBestMove(['O', 'O', '', 'X', 'X', '', '', '', ''], 'O'), 2);
    expect(ticTacToeWinner(['X', 'X', 'X', '', '', '', '', '', '']), 'X');
  });

  test('mastermind scoring', () {
    expect(mastermindScore([1, 2, 3, 4], [1, 2, 3, 4]), (4, 0));
    expect(mastermindScore([1, 2, 3, 4], [4, 3, 2, 1]), (0, 4));
    expect(mastermindScore([1, 1, 2, 3], [1, 2, 1, 1]), (1, 2));
  });
}
