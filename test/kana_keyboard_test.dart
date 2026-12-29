import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mylife_os/features/kana_keyboard.dart';

void main() {
  test('insertKana inserts at cursor and replaces selection', () {
    var v = insertKana(
      const TextEditingValue(
        text: 'み',
        selection: TextSelection.collapsed(offset: 1),
      ),
      'ず',
    );
    expect(v.text, 'みず');
    expect(v.selection.start, 2);
    v = insertKana(
      const TextEditingValue(
        text: 'みず',
        selection: TextSelection(baseOffset: 0, extentOffset: 1),
      ),
      'か',
    );
    expect(v.text, 'かず');
  });

  test('backspaceKana deletes before cursor / selection', () {
    var v = backspaceKana(
      const TextEditingValue(
        text: 'みず',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    expect(v.text, 'み');
    v = backspaceKana(
      const TextEditingValue(
        text: 'みず',
        selection: TextSelection(baseOffset: 0, extentOffset: 2),
      ),
    );
    expect(v.text, '');
  });

  testWidgets('kana keyboard taps insert, switch katakana, backspace',
      (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              TextField(controller: controller),
              KanaKeyboard(controller: controller),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('あ'));
    await tester.pump();
    await tester.tap(find.text('い'));
    await tester.pump();
    expect(controller.text, 'あい');
    await tester.tap(find.text('⌫'));
    await tester.pump();
    expect(controller.text, 'あ');
    await tester.tap(find.text('ア Katakana'));
    await tester.pump();
    await tester.tap(find.text('ア'));
    await tester.pump();
    expect(controller.text, 'あア');
    expect(tester.takeException(), isNull);
  });
}
