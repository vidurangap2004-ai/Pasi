import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_state.dart';

class Sticker {
  const Sticker(this.id, this.keywords);
  final String id;
  final List<String> keywords;
  String get asset => 'assets/stickers/mira_$id.webp';
}

const miraStickers = <Sticker>[
  Sticker('hello', ['hello', 'hi', 'ආයුබෝවන්', 'こんにちは', 'greeting']),
  Sticker('thumbsup', ['ok', 'good', 'හොඳයි', 'いいね', 'yes', '👍']),
  Sticker('thankyou', ['thank', 'ස්තූතියි', 'ありがとう', 'thanks']),
  Sticker('sleepy', ['sleepy', 'tired', 'නිදි', '眠い', 'මහන්සි', 'good night']),
  Sticker('surprised', ['wow', 'surprised', 'අනේ', 'びっくり', 'really']),
  Sticker('laughing', ['haha', 'laugh', 'හිනා', '笑', 'funny', 'lol']),
  Sticker('thinking', ['thinking', 'hmm', 'හිතනවා', '考え', 'question', '?']),
  Sticker('celebrating', [
    'celebrate',
    'party',
    'සතුටු',
    'おめでとう',
    'congrats',
    'win',
  ]),
  Sticker('money', ['money', 'සල්ලි', 'お金', 'salary', 'pay', 'වැටුප']),
  Sticker('studying', ['study', 'පාඩම්', '勉強', 'exam', 'learn', 'ජපන්']),
  Sticker('ramen', ['food', 'ramen', 'කෑම', 'ごはん', 'hungry', 'බඩගිනි']),
  Sticker('love', ['love', 'ආදරය', '大好き', 'heart', '❤']),
];

/// Smart sticker suggestions from typed text (keyword/context matching).
List<Sticker> suggestStickers(String text) {
  final lower = text.toLowerCase();
  if (lower.trim().isEmpty) return const [];
  return miraStickers
      .where((s) => s.keywords.any((k) => lower.contains(k.toLowerCase())))
      .toList();
}

List<Sticker> searchStickers(String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return miraStickers;
  return miraStickers
      .where(
        (s) =>
            s.id.contains(q) ||
            s.keywords.any((k) => k.toLowerCase().contains(q)),
      )
      .toList();
}

/// Message encoding: [sticker:hello] renders locally on both sides.
String stickerMessage(String id) => '[sticker:$id]';
String? parseStickerMessage(String text) {
  final match = RegExp(r'^\[sticker:(\w+)\]$').firstMatch(text.trim());
  return match?.group(1);
}

class StickerImage extends StatelessWidget {
  const StickerImage({super.key, required this.id, this.size = 120});
  final String id;
  final double size;
  @override
  Widget build(BuildContext context) {
    if (id.startsWith('custom:')) {
      return Image.file(
        File(id.substring(7)),
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Icon(Icons.image),
      );
    }
    return Image.asset(
      'assets/stickers/mira_$id.webp',
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (_, _, _) => const Icon(Icons.emoji_emotions),
    );
  }
}

/// Sticker picker with search, recent + favorites, custom photo stickers.
class StickerPicker extends ConsumerStatefulWidget {
  const StickerPicker({super.key, required this.onPick});
  final void Function(String stickerId) onPick;
  @override
  ConsumerState<StickerPicker> createState() => _StickerPickerState();
}

class _StickerPickerState extends ConsumerState<StickerPicker> {
  String _query = '';

  Future<void> _pick(AppState app, String id) async {
    final recent =
        (app.settings['sticker_recent'] ?? '')
            .split(',')
            .where((e) => e.isNotEmpty && e != id)
            .toList()
          ..insert(0, id);
    await app.setSetting('sticker_recent', recent.take(8).join(','));
    widget.onPick(id);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _customSticker(AppState app) async {
    final file = await FilePicker.pickFile(type: FileType.image);
    if (file?.path == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final dest =
        '${dir.path}/sticker_${DateTime.now().millisecondsSinceEpoch}.webp';
    await File(file!.path!).copy(dest);
    final customs =
        (app.settings['sticker_custom'] ?? '')
            .split(',')
            .where((e) => e.isNotEmpty)
            .toList()
          ..add(dest);
    await app.setSetting('sticker_custom', customs.join(','));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final recent = (app.settings['sticker_recent'] ?? '')
        .split(',')
        .where((e) => e.isNotEmpty)
        .toList();
    final favorites = (app.settings['sticker_favorites'] ?? '')
        .split(',')
        .where((e) => e.isNotEmpty)
        .toSet();
    final customs = (app.settings['sticker_custom'] ?? '')
        .split(',')
        .where((e) => e.isNotEmpty)
        .toList();
    final results = searchStickers(_query);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: const InputDecoration(
                hintText: 'ස්තූතියි / thank you / ありがとう…',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            if (recent.isNotEmpty && _query.isEmpty) ...[
              const Align(
                alignment: Alignment.centerLeft,
                child: Text('මෑත Recent'),
              ),
              SizedBox(
                height: 72,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final id in recent)
                      InkWell(
                        onTap: () => _pick(app, id),
                        child: StickerImage(id: id, size: 68),
                      ),
                  ],
                ),
              ),
            ],
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: results.length + customs.length,
                itemBuilder: (context, i) {
                  if (i >= results.length) {
                    final path = customs[i - results.length];
                    return InkWell(
                      onTap: () => _pick(app, 'custom:$path'),
                      child: StickerImage(id: 'custom:$path', size: 80),
                    );
                  }
                  final sticker = results[i];
                  return InkWell(
                    onTap: () => _pick(app, sticker.id),
                    onLongPress: () async {
                      final next = {...favorites};
                      next.contains(sticker.id)
                          ? next.remove(sticker.id)
                          : next.add(sticker.id);
                      await app.setSetting('sticker_favorites', next.join(','));
                      setState(() {});
                    },
                    child: Stack(
                      children: [
                        StickerImage(id: sticker.id, size: 90),
                        if (favorites.contains(sticker.id))
                          const Positioned(
                            right: 0,
                            child: Icon(Icons.star, size: 16),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.add_a_photo),
              label: const Text('මගේ photo එකෙන් sticker එකක්'),
              onPressed: () => _customSticker(app),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showStickerPicker(
  BuildContext context,
  void Function(String stickerId) onPick,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => StickerPicker(onPick: onPick),
  );
}
