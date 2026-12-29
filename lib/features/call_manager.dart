import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/integrations.dart';
import 'generic_module.dart' show confirmDialog;
import 'report_problem.dart' show controlCenterFor;

const _channel = MethodChannel('com.viduranga.mylifeos/calls');

String callTypeLabel(int type, [String lang = 'si']) {
  final l = L10n(lang);
  return switch (type) {
    1 => l.tr('ආ ඇමතුම', 'Incoming', '着信'),
    2 => l.tr('ගත් ඇමතුම', 'Outgoing', '発信'),
    3 => l.tr('මගහැරුණු', 'Missed', '不在着信'),
    5 => l.tr('ප්‍රතික්ෂේප', 'Rejected', '拒否'),
    6 => l.tr('අවහිර', 'Blocked', 'ブロック'),
    _ => l.tr('ඇමතුම', 'Call', '通話'),
  };
}

/// Spam heuristics — clearly labelled "suspected", never certain.
String? spamSuspicion(
  Map<String, Object?> call,
  List<Map<String, Object?>> all,
) {
  final name = '${call['name'] ?? ''}'.trim();
  final number = '${call['number'] ?? ''}'.trim();
  final type = (call['type'] as num?)?.toInt() ?? 0;
  final duration = (call['duration'] as num?)?.toInt() ?? 0;
  final reasons = <String>[];
  if (name.isEmpty || name == 'null') reasons.add('නොදන්නා අංකය unknown');
  if (number.startsWith('+') &&
      !number.startsWith('+81') &&
      !number.startsWith('+94')) {
    reasons.add('විදේශ අංකය international');
  }
  if (type == 3 && duration == 0) {
    final repeats = all
        .where(
          (c) =>
              '${c['number']}' == number && (c['type'] as num?)?.toInt() == 3,
        )
        .length;
    if (repeats >= 3) reasons.add('කෙටි missed ඇමතුම් $repeats ක්');
  }
  if (reasons.length >= 2) {
    return 'සැක සහිතයි Suspected: ${reasons.join(', ')}';
  }
  return null;
}

class CallManagerScreen extends ConsumerStatefulWidget {
  const CallManagerScreen({super.key});
  @override
  ConsumerState<CallManagerScreen> createState() => _CallManagerState();
}

class _CallManagerState extends ConsumerState<CallManagerScreen> {
  List<Map<String, Object?>>? _calls;
  String? _error;
  String _filter = 'all';
  String _query = '';

  Future<void> _load() async {
    try {
      final raw = await _channel.invokeListMethod<Object?>('getCallLog');
      if (!mounted) return;
      setState(() {
        _calls = (raw ?? [])
            .whereType<Map>()
            .map((e) => e.cast<String, Object?>())
            .toList();
        _error = null;
      });
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            'අවසරය ලැබුණේ නැත (${e.code}). අතින් වාර්තා භාවිතා කළ හැක. '
            'Permission denied — manual records still work.',
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Call log කියවිය නොහැක: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final l = app.l;
    final spamList = (app.settings['spam_numbers'] ?? '')
        .split(',')
        .where((e) => e.isNotEmpty)
        .toSet();
    final allowList = (app.settings['allow_numbers'] ?? '')
        .split(',')
        .where((e) => e.isNotEmpty)
        .toSet();
    var calls = _calls ?? const <Map<String, Object?>>[];
    if (_filter == 'missed') {
      calls = calls.where((c) => (c['type'] as num?)?.toInt() == 3).toList();
    } else if (_filter == 'spam') {
      calls = calls
          .where(
            (c) =>
                spamList.contains('${c['number']}') ||
                spamSuspicion(c, _calls ?? const []) != null,
          )
          .toList();
    }
    if (_query.isNotEmpty) {
      calls = calls
          .where(
            (c) => '${c['name']} ${c['number']}'.toLowerCase().contains(_query),
          )
          .toList();
    }
    final missed = (_calls ?? [])
        .where((c) => (c['type'] as num?)?.toInt() == 3)
        .length;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Card(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'ඇමතුම් කළමනාකරණය: ඔබ අවසර දුන්නොත් පමණක් ඇමතුම් '
              'වාර්තාව (නම, අංකය, වේලාව, කාලය) කියවයි. කිසිවක් '
              'උඩුගත නොකරයි. Play Store හි මෙයට විශේෂ අවසර/ප්‍රකාශ '
              'අවශ්‍යයි; පුද්ගලික භාවිතයට sideload කළ හැක.',
            ),
          ),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.call),
          label: Text(
            l.tr('ඇමතුම් වාර්තාව කියවන්න', 'Read call log', '通話履歴を読む'),
          ),
          onPressed: _load,
        ),
        if (_error != null) Text(_error!),
        if (_calls != null) ...[
          Text('ඇමතුම් ${_calls!.length} · මගහැරුණු $missed'),
          TextField(
            decoration: InputDecoration(
              hintText: l.tr(
                'නම/අංකය සොයන්න',
                'Search name/number',
                '名前・番号を検索',
              ),
              prefixIcon: const Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _query = v.toLowerCase()),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final (key, label) in [
                ('all', 'සියල්ල All'),
                ('missed', 'මගහැරුණු Missed'),
                ('spam', 'Spam සැක'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _filter == key,
                  onSelected: (_) => setState(() => _filter = key),
                ),
            ],
          ),
          for (final c in calls.take(100))
            Builder(
              builder: (context) {
                final number = '${c['number'] ?? ''}';
                final when = DateTime.fromMillisecondsSinceEpoch(
                  (c['date'] as num?)?.toInt() ?? 0,
                );
                final suspicion = spamList.contains(number)
                    ? 'ඔබ spam ලෙස සලකුණු කළා'
                    : allowList.contains(number)
                    ? null
                    : spamSuspicion(c, _calls ?? const []);
                return ListTile(
                  leading: Icon(
                    (c['type'] as num?)?.toInt() == 3
                        ? Icons.call_missed
                        : Icons.call,
                    color: suspicion != null ? Colors.red : null,
                  ),
                  title: Text(
                    '${(c['name'] == null || '${c['name']}' == 'null') ? number : c['name']}',
                  ),
                  subtitle: Text(
                    '$number · ${callTypeLabel((c['type'] as num?)?.toInt() ?? 0, app.language)}\n'
                    '$when · ${c['duration']}s'
                    '${c['location'] != null ? ' · ${c['location']}' : ''}'
                    '${suspicion != null ? '\n⚠️ $suspicion' : ''}',
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      void snack(String message) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text(message)));
                        }
                      }

                      try {
                        switch (action) {
                          case 'dial':
                            if (await confirmDialog(
                              context,
                              l.tr('අමතන්නද?', 'Call this number?', '電話しますか？'),
                              number,
                            )) {
                              await _channel.invokeMethod('dial', {
                                'number': number,
                              });
                            }
                          case 'callback':
                            if (app.db == null) {
                              snack(l.t('error'));
                              return;
                            }
                            await app.db!.insert('tasks', {
                              'kind': 'task',
                              'title': 'නැවත අමතන්න: ${c['name'] ?? number}',
                              'category': 'Communication',
                              'priority': 'high',
                              'status': 'pending',
                              'due_at': DateTime.now()
                                  .add(const Duration(hours: 2))
                                  .toIso8601String(),
                              'recurrence': 'none',
                              'reminder_offsets': '[0]',
                            });
                            app.bump();
                            snack(l.t('saved'));
                          case 'spam':
                            await app.setSetting(
                              'spam_numbers',
                              {...spamList, number}.join(','),
                            );
                            // A number cannot be both spam and allowlisted.
                            await app.setSetting(
                              'allow_numbers',
                              (allowList.toSet()..remove(number)).join(','),
                            );
                            snack(l.t('saved'));
                          case 'allow':
                            await app.setSetting(
                              'allow_numbers',
                              {...allowList, number}.join(','),
                            );
                            await app.setSetting(
                              'spam_numbers',
                              (spamList.toSet()..remove(number)).join(','),
                            );
                            snack(l.t('saved'));
                          case 'note':
                            if (app.db == null) {
                              snack(l.t('error'));
                              return;
                            }
                            await app.db!.insert('call_records', {
                              'title': '${c['name'] ?? number}',
                              'category': callTypeLabel(
                                (c['type'] as num?)?.toInt() ?? 0,
                                app.language,
                              ),
                              'status': suspicion != null
                                  ? 'suspected spam'
                                  : '',
                              'date': when.toIso8601String(),
                              'extra': jsonEncode({'person': number}),
                            });
                            app.bump();
                            snack(l.t('saved'));
                        }
                      } catch (e) {
                        snack('${l.t('error')}: $e');
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'dial', child: Text('අමතන්න Call')),
                      PopupMenuItem(
                        value: 'callback',
                        child: Text('Callback මතක් කිරීම'),
                      ),
                      PopupMenuItem(value: 'note', child: Text('සටහනක් තබන්න')),
                      PopupMenuItem(
                        value: 'spam',
                        child: Text('Spam ලෙස සලකුණු'),
                      ),
                      PopupMenuItem(value: 'allow', child: Text('Allowlist')),
                    ],
                  ),
                );
              },
            ),
        ],
        const Text(
          'අවහිර කිරීම: පද්ධති dialer එකෙන් අංකය block කරන්න '
          '(MyLife OS default dialer නොවේ).',
          style: TextStyle(fontSize: 12),
        ),
      ],
    );
  }
}

/// Conversation translator + call phrase helper. Honest limit: Android
/// does not let third-party apps capture cellular call audio.
class TranslatorScreen extends ConsumerStatefulWidget {
  const TranslatorScreen({super.key});
  @override
  ConsumerState<TranslatorScreen> createState() => _TranslatorState();
}

class _TranslatorState extends ConsumerState<TranslatorScreen> {
  final _input = TextEditingController();
  final _speech = SpeechToText();
  final _tts = FlutterTts();
  @override
  void dispose() {
    _speech.stop();
    _tts.stop();
    _input.dispose();
    super.dispose();
  }

  String _from = 'Japanese';
  String _to = 'Sinhala';
  String _result = '';
  bool _busy = false;

  static const _phrases = <(String, String)>[
    ('すみません、もう一度言ってください。', 'කණගාටුයි, නැවත කියන්න.'),
    ('ゆっくり話してください。', 'හෙමින් කතා කරන්න.'),
    ('日本語が少ししか分かりません。', 'මට ජපන් ටිකක් විතරයි තේරෙන්නේ.'),
    ('後でかけ直します。', 'පස්සේ නැවත අමතන්නම්.'),
    ('メールで送ってください。', 'ඊමේල් එකෙන් එවන්න.'),
    ('ありがとうございます。', 'බොහොම ස්තුතියි.'),
  ];

  Future<void> _translate(String text) async {
    if (!mounted) return;
    final l = L10n(ref.read(appStateProvider).language);
    if (text.trim().isEmpty) {
      setState(
        () => _result = l.tr(
          'මුලින් පෙළක් ඇතුළත් කරන්න.',
          'Enter some text first.',
          'まずテキストを入力してください。',
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final prompt =
          'Translate from $_from to $_to. Reply with only the translation:\n$text';
      // Translation goes through the Control Center (timeout/retry/log).
      final cc = controlCenterFor(ref.read(appStateProvider));
      String result;
      try {
        result = await cc.runNetwork(
          'translation',
          () => FreeAiService.pollinations(prompt),
          retries: 0,
        );
      } catch (_) {
        result = await cc.runNetwork(
          'translation',
          () => FreeAiService.llm7(prompt),
          retries: 0,
        );
      }
      if (mounted) setState(() => _result = result);
    } catch (e) {
      if (mounted) {
        setState(
          () => _result =
              '${l.tr('පරිවර්තනය අසාර්ථකයි', 'Translation failed', '翻訳に失敗しました')}: $e',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _speak(String text, String lang) async {
    try {
      await _tts.setLanguage(lang);
      await _tts.setSpeechRate(0.45);
      await _tts.speak(text);
    } catch (_) {
      // TTS unavailable on this device; nothing else to do.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(ref.watch(appStateProvider.select((a) => a.language)));
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Card(
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'සටහන: දුරකථන ඇමතුමක ශබ්දය වෙනත් ඇප් එකකට ගන්න '
              'Android ඉඩ දෙන්නේ නැත — ඒ නිසා ඇමතුම තුළ live '
              'පරිවර්තනය කළ නොහැක. මුහුණට මුහුණ කතාබහට සහ '
              'speakerphone එකේදී mic එකෙන් අහන දේට මෙය භාවිතා '
              'කරන්න (අනෙක් කෙනාගේ අවසරය ඇතිව).',
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _from,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l.tr('සිට', 'From', 'から'),
                ),
                items: [
                  for (final l in ['Japanese', 'English', 'Sinhala'])
                    DropdownMenuItem(value: l, child: Text(l)),
                ],
                onChanged: (v) => setState(() => _from = v ?? _from),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.swap_horiz),
              onPressed: () => setState(() {
                final t = _from;
                _from = _to;
                _to = t;
              }),
            ),
            Expanded(
              child: DropdownButtonFormField<String>(
                initialValue: _to,
                isExpanded: true,
                decoration: InputDecoration(labelText: l.tr('වෙත', 'To', 'へ')),
                items: [
                  for (final l in ['Japanese', 'English', 'Sinhala'])
                    DropdownMenuItem(value: l, child: Text(l)),
                ],
                onChanged: (v) => setState(() => _to = v ?? _to),
              ),
            ),
          ],
        ),
        TextField(
          controller: _input,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: l.tr(
              'පෙළ (හෝ mic එකෙන් කතා කරන්න)',
              'Text (or speak into the mic)',
              'テキスト（またはマイクで話す）',
            ),
            border: const OutlineInputBorder(),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.translate),
              label: Text(l.tr('පරිවර්තනය කරන්න', 'Translate', '翻訳')),
              onPressed: _busy ? null : () => _translate(_input.text),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.mic),
              label: Text(l.tr('කතා කරන්න', 'Speak', '話す')),
              onPressed: () async {
                final available = await _speech.initialize(
                  onError: (e) {
                    if (mounted) {
                      setState(
                        () => _result =
                            '${l.tr('කථන හඳුනාගැනීම අසාර්ථකයි', 'Speech recognition failed', '音声認識に失敗しました')}: ${e.errorMsg}',
                      );
                    }
                  },
                );
                if (!available) {
                  if (mounted) {
                    setState(
                      () => _result = l.tr(
                        'මෙම උපාංගයේ කථන හඳුනාගැනීම නැත / අවසරය නැත.',
                        'Speech recognition is unavailable or not permitted.',
                        '音声認識が利用できないか、許可されていません。',
                      ),
                    );
                  }
                  return;
                }
                if (!mounted) return;
                await _speech.listen(
                  listenOptions: SpeechListenOptions(
                    localeId: _from == 'Japanese'
                        ? 'ja_JP'
                        : _from == 'Sinhala'
                        ? 'si_LK'
                        : 'en_US',
                  ),
                  onResult: (r) {
                    if (!mounted) return;
                    _input.text = r.recognizedWords;
                    if (r.finalResult) _translate(r.recognizedWords);
                  },
                );
              },
            ),
          ],
        ),
        if (_busy) const LinearProgressIndicator(),
        if (_result.isNotEmpty)
          Card(
            child: ListTile(
              title: Text(_result),
              trailing: IconButton(
                icon: const Icon(Icons.volume_up),
                onPressed: () => _speak(
                  _result,
                  _to == 'Japanese'
                      ? 'ja-JP'
                      : _to == 'Sinhala'
                      ? 'si-LK'
                      : 'en-US',
                ),
              ),
            ),
          ),
        const Divider(),
        const Text(
          'දුරකථන වාක්‍ය Phone phrases (අමතන කෙනාට අහන්න play කරන්න)',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        for (final p in _phrases)
          ListTile(
            title: Text(p.$1),
            subtitle: Text(p.$2),
            trailing: IconButton(
              icon: const Icon(Icons.volume_up),
              onPressed: () => _speak(p.$1, 'ja-JP'),
            ),
          ),
      ],
    );
  }
}
