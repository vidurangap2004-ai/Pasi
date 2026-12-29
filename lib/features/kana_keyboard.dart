import 'package:material_ui/material_ui.dart';

/// In-app Hiragana/Katakana keyboard (pure Flutter, offline).
/// Tap a kana to insert it at the cursor of [controller]; switch
/// あ / ア / ABC, dakuten + small kana included, backspace + space.
const hiraganaRows = <List<String>>[
  ['あ', 'い', 'う', 'え', 'お'],
  ['か', 'き', 'く', 'け', 'こ'],
  ['さ', 'し', 'す', 'せ', 'そ'],
  ['た', 'ち', 'つ', 'て', 'と'],
  ['な', 'に', 'ぬ', 'ね', 'の'],
  ['は', 'ひ', 'ふ', 'へ', 'ほ'],
  ['ま', 'み', 'む', 'め', 'も'],
  ['や', 'ゆ', 'よ', 'わ', 'を'],
  ['ら', 'り', 'る', 'れ', 'ろ'],
  ['ん', 'ー', 'っ', 'ゃ', 'ゅ'],
  ['ょ', 'ぁ', 'ぃ', 'ぅ', 'ぇ'],
  ['ぉ', 'が', 'ぎ', 'ぐ', 'げ'],
  ['ご', 'ざ', 'じ', 'ず', 'ぜ'],
  ['ぞ', 'だ', 'ぢ', 'づ', 'で'],
  ['ど', 'ば', 'び', 'ぶ', 'べ'],
  ['ぼ', 'ぱ', 'ぴ', 'ぷ', 'ぺ'],
  ['ぽ', '゛', '゜', '、', '。'],
];

const katakanaRows = <List<String>>[
  ['ア', 'イ', 'ウ', 'エ', 'オ'],
  ['カ', 'キ', 'ク', 'ケ', 'コ'],
  ['サ', 'シ', 'ス', 'セ', 'ソ'],
  ['タ', 'チ', 'ツ', 'テ', 'ト'],
  ['ナ', 'ニ', 'ヌ', 'ネ', 'ノ'],
  ['ハ', 'ヒ', 'フ', 'ヘ', 'ホ'],
  ['マ', 'ミ', 'ム', 'メ', 'モ'],
  ['ヤ', 'ユ', 'ヨ', 'ワ', 'ヲ'],
  ['ラ', 'リ', 'ル', 'レ', 'ロ'],
  ['ン', 'ー', 'ッ', 'ャ', 'ュ'],
  ['ョ', 'ァ', 'ィ', 'ゥ', 'ェ'],
  ['ォ', 'ガ', 'ギ', 'グ', 'ゲ'],
  ['ゴ', 'ザ', 'ジ', 'ズ', 'ゼ'],
  ['ゾ', 'ダ', 'ヂ', 'ヅ', 'デ'],
  ['ド', 'バ', 'ビ', 'ブ', 'ベ'],
  ['ボ', 'パ', 'ピ', 'プ', 'ペ'],
  ['ポ', '゛', '゜', '、', '。'],
];

/// Insert [text] at the cursor (replacing any selection).
TextEditingValue insertKana(TextEditingValue value, String text) {
  final sel = value.selection;
  final start = sel.isValid ? sel.start : value.text.length;
  final end = sel.isValid ? sel.end : value.text.length;
  final newText = value.text.replaceRange(start, end, text);
  return TextEditingValue(
    text: newText,
    selection: TextSelection.collapsed(offset: start + text.length),
  );
}

/// Delete the selection, or the character before the cursor.
TextEditingValue backspaceKana(TextEditingValue value) {
  final sel = value.selection;
  if (!sel.isValid || value.text.isEmpty) return value;
  if (!sel.isCollapsed) {
    return TextEditingValue(
      text: value.text.replaceRange(sel.start, sel.end, ''),
      selection: TextSelection.collapsed(offset: sel.start),
    );
  }
  if (sel.start == 0) return value;
  // Delete one grapheme-ish unit (kana are single code units here).
  final newStart = sel.start - 1;
  return TextEditingValue(
    text: value.text.replaceRange(newStart, sel.start, ''),
    selection: TextSelection.collapsed(offset: newStart),
  );
}

class KanaKeyboard extends StatefulWidget {
  const KanaKeyboard({
    super.key,
    required this.controller,
    this.onChanged,
    this.onClose,
  });
  final TextEditingController controller;
  final ValueChanged<String>? onChanged;

  /// ABC button: close the kana panel, back to the system keyboard.
  final VoidCallback? onClose;

  @override
  State<KanaKeyboard> createState() => _KanaKeyboardState();
}

class _KanaKeyboardState extends State<KanaKeyboard> {
  bool _katakana = false;

  void _insert(String kana) {
    widget.controller.value = insertKana(widget.controller.value, kana);
    widget.onChanged?.call(widget.controller.text);
  }

  void _backspace() {
    widget.controller.value = backspaceKana(widget.controller.value);
    widget.onChanged?.call(widget.controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _katakana ? katakanaRows : hiraganaRows;
    final cs = Theme.of(context).colorScheme;
    Widget key(String label, VoidCallback onTap, {bool wide = false}) {
      return Expanded(
        flex: wide ? 2 : 1,
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: Material(
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap,
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Text(
                    label,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              key(_katakana ? 'あ Hiragana' : 'ア Katakana', () {
                setState(() => _katakana = !_katakana);
              }, wide: true),
              key('ABC', () => widget.onClose?.call(), wide: true),
              key('⌫', _backspace, wide: true),
            ],
          ),
          // Scrollable grid: whole gojuon + dakuten + small kana,
          // without covering the whole screen.
          SizedBox(
            height: 220,
            child: ListView(
              children: [
                for (final row in rows)
                  Row(children: [for (final k in row) key(k, () => _insert(k))]),
              ],
            ),
          ),
          Row(
            children: [
              key('Space', () => _insert(' '), wide: true),
              key('？', () => _insert('？')),
              key('！', () => _insert('！')),
            ],
          ),
        ],
      ),
    );
  }
}

/// Small "あ" toggle button + panel state helper for input rows.
/// Place the button beside a field and the panel under it.
class KanaToggleButton extends StatelessWidget {
  const KanaToggleButton({
    super.key,
    required this.open,
    required this.onPressed,
  });
  final bool open;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: open ? 'Hide kana keyboard' : 'Kana keyboard (あ/ア)',
      icon: Text(
        'あ',
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w800,
          color: open ? Theme.of(context).colorScheme.primary : null,
        ),
      ),
      onPressed: onPressed,
    );
  }
}
