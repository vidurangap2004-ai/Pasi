import 'dart:convert';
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
  bool matches(String keyword) {
    final k = keyword.toLowerCase();
    // Short ASCII keywords ('ok', 'hi') must match whole words, otherwise
    // they fire inside unrelated words like "book" or "this".
    if (RegExp(r'^[a-z]+$').hasMatch(k)) {
      return RegExp('\\b${RegExp.escape(k)}\\b').hasMatch(lower);
    }
    return lower.contains(k);
  }

  return miraStickers.where((s) => s.keywords.any(matches)).toList();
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
  // Also accepts custom stickers: [sticker:custom:/path/to/file.webp]
  final match = RegExp(r'^\[sticker:(.+)\]$').firstMatch(text.trim());
  final id = match?.group(1)?.trim();
  return (id == null || id.isEmpty) ? null : id;
}

/// Settings lists are stored as JSON so paths containing commas survive;
/// the old comma-joined format is still read for backward compatibility.
List<String> _parseStoredList(String? raw) {
  if (raw == null || raw.isEmpty) return [];
  if (raw.startsWith('[')) {
    try {
      return (jsonDecode(raw) as List).map((e) => '$e').toList();
    } catch (_) {
      return [];
    }
  }
  return raw.split(',').where((e) => e.isNotEmpty).toList();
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
        cacheWidth: (size * 2).round(),
        cacheHeight: (size * 2).round(),
        errorBuilder: (_, _, _) => const Icon(Icons.image),
      );
    }
    return Image.asset(
      'assets/stickers/mira_$id.webp',
      width: size,
      height: size,
      fit: BoxFit.contain,
      cacheWidth: (size * 2).round(),
      cacheHeight: (size * 2).round(),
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
    final recent = _parseStoredList(app.settings['sticker_recent'])
      ..removeWhere((e) => e == id)
      ..insert(0, id);
    try {
      await app.setSetting(
        'sticker_recent',
        jsonEncode(recent.take(8).toList()),
      );
    } catch (_) {
      // Recent-list persistence must never block sending the sticker.
    }
    widget.onPick(id);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _customSticker(AppState app) async {
    try {
      final file = await FilePicker.pickFile(type: FileType.image);
      final path = file?.path;
      if (path == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final ext = path.contains('.')
          ? path.split('.').last.toLowerCase()
          : 'img';
      final safeExt = RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext) ? ext : 'img';
      final dest =
          '${dir.path}/sticker_${DateTime.now().millisecondsSinceEpoch}.$safeExt';
      await File(path).copy(dest);
      final customs = _parseStoredList(app.settings['sticker_custom'])
        ..add(dest);
      await app.setSetting('sticker_custom', jsonEncode(customs));
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${app.l.t('error')}: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final l = app.l;
    final recent = _parseStoredList(app.settings['sticker_recent']);
    final favorites = _parseStoredList(app.settings['sticker_favorites'])
        .toSet();
    // Custom stickers only show unfiltered (they have no keywords).
    final customs = _query.trim().isEmpty
        ? _parseStoredList(app.settings['sticker_custom'])
        : const <String>[];
    final results = searchStickers(_query);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: Padding(
          // Keep the search field above the keyboard.
          padding: EdgeInsets.fromLTRB(
            12,
            12,
            12,
            12 + MediaQuery.viewInsetsOf(context).bottom,
          ),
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
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(l.tr('මෑත', 'Recent', '最近')),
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
                        await app.setSetting(
                          'sticker_favorites',
                          jsonEncode(next.toList()),
                        );
                        if (mounted) setState(() {});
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
              if (results.isEmpty && customs.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    l.tr('ස්ටිකර් නැත.', 'No stickers found.', 'ステッカーがありません。'),
                  ),
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.add_a_photo),
                label: Text(
                  l.tr(
                    'මගේ photo එකෙන් sticker එකක්',
                    'Sticker from my photo',
                    '写真からステッカー',
                  ),
                ),
                onPressed: () => _customSticker(app),
              ),
            ],
          ),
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
