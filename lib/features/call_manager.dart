import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/app_state.dart';
import '../core/integrations.dart';
import 'generic_module.dart' show confirmDialog;

const _channel = MethodChannel('com.viduranga.mylifeos/calls');

String callTypeLabel(int type) => switch (type) {
  1 => 'ආ ඇමතුම Incoming',
  2 => 'ගත් ඇමතුම Outgoing',
  3 => 'මගහැරුණු Missed',
  5 => 'ප්‍රතික්ෂේප Rejected',
  6 => 'අවහිර Blocked',
  _ => 'ඇමතුම Call',
};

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
      setState(() {
        _calls = (raw ?? [])
            .map((e) => (e as Map).cast<String, Object?>())
            .toList();
        _error = null;
      });
    } on PlatformException catch (e) {
      setState(
        () => _error =
            'අවසරය ලැබුණේ නැත (${e.code}). අතින් වාර්තා භාවිතා කළ හැක. '
            'Permission denied — manual records still work.',
      );
    } catch (e) {
      setState(() => _error = 'Call log කියවිය නොහැක: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final spamList = (app.settings['spam_numbers'] ?? '').split(',').toSet();
    final allowList = (app.settings['allow_numbers'] ?? '').split(',').toSet();
    var calls = _calls ?? const <Map<String, Object?>>[];
    if (_filter == 'missed') {
      calls = calls.where((c) => (c['type'] as num?)?.toInt() == 3).toList();
    } else if (_filter == 'spam') {
      calls = calls
          .where(
            (c) =>
                spamList.contains('${c['number']}') ||
                spamSuspicion(c, _calls!) != null,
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
          label: const Text('ඇමතුම් වාර්තාව කියවන්න Read call log'),
          onPressed: _load,
        ),
        if (_error != null) Text(_error!),
        if (_calls != null) ...[
          Text('ඇමතුම් ${_calls!.length} · මගහැරුණු $missed'),
          TextField(
            decoration: const InputDecoration(
              hintText: 'නම/අංකය සොයන්න Search',
              prefixIcon: Icon(Icons.search),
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
                    : spamSuspicion(c, _calls!);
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
                    '$number · ${callTypeLabel((c['type'] as num?)?.toInt() ?? 0)}\n'
                    '$when · ${c['duration']}s'
                    '${c['location'] != null ? ' · ${c['location']}' : ''}'
                    '${suspicion != null ? '\n⚠️ $suspicion' : ''}',
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (action) async {
                      switch (action) {
                        case 'dial':
                          if (await confirmDialog(
                            context,
                            'අමතන්නද?',
                            number,
                          )) {
                            await _channel.invokeMethod('dial', {
                              'number': number,
                            });
                          }
                        case 'callback':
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
                        case 'spam':
                          await app.setSetting(
                            'spam_numbers',
                            {...spamList, number}.join(','),
                          );
                        case 'allow':
                          await app.setSetting(
                            'allow_numbers',
                            {...allowList, number}.join(','),
                          );
                        case 'note':
                          await app.db!.insert('call_records', {
                            'title': '${c['name'] ?? number}',
                            'category': callTypeLabel(
                              (c['type'] as num?)?.toInt() ?? 0,
                            ),
                            'status': suspicion != null ? 'suspected spam' : '',
                            'date': when.toIso8601String(),
                            'extra': '{"person":"$number"}',
                          });
                          app.bump();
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
  @override
  void dispose() {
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
    if (text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      final prompt =
          'Translate from $_from to $_to. Reply with only the translation:\n$text';
      String result;
      try {
        result = await FreeAiService.pollinations(prompt);
      } catch (_) {
        result = await FreeAiService.llm7(prompt);
      }
      setState(() => _result = result);
    } catch (e) {
      setState(() => _result = 'පරිවර්තනය අසාර්ථකයි: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _speak(String text, String lang) async {
    final tts = FlutterTts();
    await tts.setLanguage(lang);
    await tts.setSpeechRate(0.45);
    await tts.speak(text);
  }

  @override
  Widget build(BuildContext context) {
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
                decoration: const InputDecoration(labelText: 'සිට From'),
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
                decoration: const InputDecoration(labelText: 'වෙත To'),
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
          decoration: const InputDecoration(
            labelText: 'පෙළ Text (හෝ mic එකෙන් කතා කරන්න)',
            border: OutlineInputBorder(),
          ),
        ),
        Row(
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.translate),
              label: const Text('පරිවර්තනය කරන්න'),
              onPressed: _busy ? null : () => _translate(_input.text),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.mic),
              label: const Text('කතා කරන්න'),
              onPressed: () async {
                final speech = SpeechToText();
                if (!await speech.initialize()) return;
                await speech.listen(
                  listenOptions: SpeechListenOptions(
                    localeId: _from == 'Japanese'
                        ? 'ja_JP'
                        : _from == 'Sinhala'
                        ? 'si_LK'
                        : 'en_US',
                  ),
                  onResult: (r) {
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
