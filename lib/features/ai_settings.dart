import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/ai_chain.dart';
import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/integrations.dart';
import '../core/notifications.dart';
import '../core/logic.dart';
import '../core/sinhala_ai.dart';
import '../core/reminders.dart';
import 'free_services.dart' show FreeServicesScreen;
import 'essentials.dart' show ReliabilityWizard, TrashScreen;
import 'tour.dart' show GuidedTour, LanguageSwitcher, MiraMascot;
import 'integrations_screen.dart' show IntegrationsScreen;
import 'generic_module.dart' show confirmDialog;
import 'study_data.dart';

/// Assistant: personal-data questions are answered on-device only.
/// General questions use the AI fallback chain (user's Gemini/Groq/
/// OpenRouter key -> Pollinations keyless -> LLM7 keyless -> on-device),
/// auto-switching when a provider's free limit ends. Proposed actions go
/// through a confirmation gate (tool-gateway pattern).
class AiScreen extends ConsumerStatefulWidget {
  const AiScreen({super.key});
  @override
  ConsumerState<AiScreen> createState() => _AiState();
}

class _AiState extends ConsumerState<AiScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _lastProvider = 'දුරකථනය තුළ On-device';
  bool _typing = false;
  final List<(String, String)> _chat = [
    (
      'assistant',
      'ආයුබෝවන්! මම ඔබේ උපාංගයේම ක්‍රියාත්මක වන සහායකයා. '
          'අසන්න: "මුදල්", "කාර්යයන්", "ලේඛන", "ජපන් වචනයක්", හෝ "කාර්යයක් එකතු කරන්න: ..." '
          '(Ask about finance, tasks, documents, Japanese words, or propose a task.)',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    return Scaffold(
      body: Column(
        children: [
          ListTile(
            leading: const MiraMascot(size: 48),
            title: Text('Mira — ${app.l.t('ai')}'),
            subtitle: Text(
              app.l.tr(
                'එක AI එකක් නැවතුණොත් ඊළඟ එක වැඩ කරයි',
                'If one AI stops, the next takes over',
                '1つのAIが止まれば次が引き継ぎます',
              ),
            ),
          ),
          if (_typing)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      app.l.tr('Mira හිතනවා…', 'Mira is typing…', 'ミラが考えています…'),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _chat.length,
              itemBuilder: (context, i) {
                final m = _chat[i];
                final user = m.$1 == 'user';
                return Align(
                  alignment: user
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.82,
                    ),
                    child: Card(
                      color: user
                          ? Theme.of(context).colorScheme.primaryContainer
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(m.$2),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Chip(
                avatar: const Icon(Icons.smart_toy, size: 16),
                label: Text(
                  'AI: $_lastProvider',
                  style: const TextStyle(fontSize: 12),
                ),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final s
                  in app.l.lang == 'si'
                      ? [
                          'මේ මාසේ වියදම කීයද?',
                          'අද tasks මොනවද?',
                          'ජපන් වචනයක් කියන්න',
                          'ලේඛන කල් ඉකුත් වෙන්නේ කවදාද?',
                          'අද දවස කොහොමද?',
                        ]
                      : app.l.lang == 'ja'
                      ? ['今月の支出は？', '今日のタスクは？', '日本語の単語を教えて', '書類の期限は？']
                      : [
                          'How much did I spend this month?',
                          'What are my tasks today?',
                          'Teach me a Japanese word',
                          'When do my documents expire?',
                        ])
                ActionChip(
                  label: Text(s),
                  onPressed: _typing ? null : () => _send(app, s),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    decoration: InputDecoration(
                      hintText: app.l.tr(
                        'සිංහලෙන් අසන්න… උදා: මේ මාසේ වියදම කීයද?',
                        'Ask anything…',
                        '質問してください…',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    onSubmitted: (v) => _send(app, v),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.mic),
                  tooltip: 'කතා කරන්න Speak',
                  onPressed: () async {
                    final speech = SpeechToText();
                    final available = await speech.initialize();
                    if (!available) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Speech recognition නැත/අවසර නැත.'),
                          ),
                        );
                      }
                      return;
                    }
                    await speech.listen(
                      listenOptions: SpeechListenOptions(
                        localeId: app.l.lang == 'si'
                            ? 'si_LK'
                            : app.l.lang == 'ja'
                            ? 'ja_JP'
                            : 'en_US',
                      ),
                      onResult: (r) {
                        if (!mounted) return;
                        _input.text = r.recognizedWords;
                        if (r.finalResult) _send(app, r.recognizedWords);
                      },
                    );
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.send),
                  onPressed: _typing ? null : () => _send(app, _input.text),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _send(AppState app, String text) async {
    final q = text.trim();
    if (q.isEmpty || _typing || !mounted) return;
    _input.clear();
    setState(() {
      _chat.add(('user', q));
      _typing = true;
    });
    _scrollToBottom();
    String answer;
    try {
      // Overall cap: typing indicator can never hang beyond ~30s.
      answer = await () async {
        try {
          await app.db?.insert('ai_conversations', {
            'role': 'user',
            'message': q,
          });
        } catch (_) {}
        return _answer(app, q);
      }().timeout(const Duration(seconds: 29));
    } catch (_) {
      answer = await _onDeviceFallback(app, q);
    }
    try {
      await app.db?.insert('ai_conversations', {
        'role': 'assistant',
        'message': answer,
      });
    } catch (_) {}
    if (mounted) {
      setState(() {
        _typing = false;
        _chat.add(('assistant', answer));
      });
      _scrollToBottom();
    }
  }

  Future<String> _answer(AppState app, String q) async {
    final db = app.db;
    if (db == null) return _onDeviceFallback(app, q);
    final lower = q.toLowerCase();
    final now = DateTime.now();

    // Proposed action via tool gateway: explicit confirmation required.
    final taskMatch = RegExp(
      r'(?:add task|කාර්යයක් එකතු කරන්න)[:：]?\s*(.+)',
      caseSensitive: false,
    ).firstMatch(q);
    if (taskMatch != null) {
      final title = taskMatch.group(1)!.trim();
      if (!mounted) return 'Cancelled.';
      final ok = await confirmDialog(
        context,
        'Create task? / කාර්යය සාදන්නද?',
        '"$title" — due tomorrow. Confirm to save.',
      );
      if (!ok) return 'හරි, කාර්යය සාදන ලද්දේ නැත. (Not created.)';
      await db.insert('tasks', {
        'kind': 'task',
        'title': title,
        'category': 'AI',
        'priority': 'medium',
        'status': 'pending',
        'due_at': fmtDate(now.add(const Duration(days: 1))),
        'recurrence': 'none',
        'reminder_offsets': '[]',
      });
      await db.audit('ai_create_task', title);
      app.bump();
      return 'කාර්යය සාදන ලදී: "$title" (හෙට). Task created.';
    }

    if (lower.contains('මුදල්') ||
        lower.contains('finance') ||
        lower.contains('money') ||
        lower.contains('වියදම්')) {
      final tx = await db.list('transactions');
      final m = summarizeFinance(tx, from: monthStart(now), to: monthEnd(now));
      final cats = expenseByCategory(tx);
      final top = cats.entries.isEmpty
          ? '—'
          : (cats.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
                .first;
      return 'මෙම මාසය (${fmtDate(monthStart(now))} සිට): ආදායම ${formatMoney(m.income, app.currency)}, '
          'වියදම ${formatMoney(m.expense, app.currency)}, ශේෂය ${formatMoney(m.balance, app.currency)}. '
          'වැඩිම වියදම් වර්ගය: ${top is MapEntry ? '${top.key} (${formatMoney(top.value, app.currency)})' : top}';
    }
    if (lower.contains('කාර්ය') || lower.contains('task')) {
      final tasks = await db.list('tasks');
      final pending = tasks.where((t) => t['status'] != 'done').toList();
      final today = pending.where((t) {
        final d = DateTime.tryParse('${t['due_at'] ?? ''}');
        return d != null && isSameDay(d, now);
      }).toList();
      return 'ඉතිරි කාර්යයන් ${pending.length} ක්, අද ${today.length} ක්: '
          '${today.map((t) => t['title']).join(', ')}';
    }
    if (lower.contains('ලේඛන') ||
        lower.contains('document') ||
        lower.contains('expir')) {
      final docs = await db.list('documents', orderBy: 'expiry_date ASC');
      final soon = docs.where((d) {
        final e = DateTime.tryParse('${d['expiry_date'] ?? ''}');
        return e != null && daysUntil(e, now) <= 90;
      }).toList();
      if (soon.isEmpty) return 'දින 90ක් ඇතුළත කල් ඉකුත්වන ලේඛන නැත.';
      final lines = soon
          .map((d) => '• ${d['title']}: ${d['expiry_date']}')
          .join('\n');
      return 'කල් ඉකුත්වීමට ආසන්න ලේඛන:\n$lines';
    }
    if (lower.contains('ජපන්') ||
        lower.contains('japanese') ||
        lower.contains('අධ්‍යාපන')) {
      final progress = await db.list('study_progress');
      final due = progress.where((p) {
        final n = DateTime.tryParse('${p['next_review'] ?? ''}');
        return n == null || !n.isAfter(now);
      }).length;
      final word = vocabData.isEmpty
          ? null
          : vocabData[now.day % vocabData.length];
      return 'ඉගෙනගත් අයිතම ${progress.length} ක්, අද පුනරීක්ෂණ $due ක්.'
          '${word == null ? '' : ' අද වචනය: ${word.word} (${word.reading}) = ${word.si}. උදා: ${word.example}'}';
    }
    // Japanese tutor lookup from bundled dataset.
    for (final v in vocabData) {
      if (q.contains(v.word) || lower.contains(v.romaji)) {
        return '${v.word} (${v.reading}, ${v.romaji}) = ${v.si} / ${v.en}. '
            'උදාහරණය: ${v.example}';
      }
    }
    if (lower.contains('සාරාංශ') || lower.contains('summary')) {
      final tasks = await db.list('tasks');
      final pending = tasks.where((t) => t['status'] != 'done').length;
      final tx = await db.list('transactions');
      final m = summarizeFinance(tx, from: monthStart(now), to: monthEnd(now));
      return 'දෛනික සාරාංශය: ඉතිරි කාර්යයන් $pending ක්. මෙම මාසයේ ශේෂය '
          '${formatMoney(m.balance, app.currency)}.';
    }
    // General question: AI provider hub with auto-fallback.
    // Personal-data questions were already answered above, on-device only,
    // unless the user explicitly enabled sending a summary context to
    // their own key provider (default off; never to keyless services).
    final wantSi = wantsSinhalaReply(q, app.language);
    final replyLang = wantSi ? 'si' : app.language;
    final attempts = <AiAttempt>[];
    final manual = app.settings['ai_mode'] == 'manual';
    final manualId = app.settings['ai_manual_provider'] ?? 'gemini';
    String? contextSummary;
    if (app.settings['ai_send_context'] == 'true') {
      final tasks = await db.list('tasks');
      final pending = tasks.where((t) => t['status'] != 'done').length;
      final tx = await db.list('transactions');
      final m = summarizeFinance(tx, from: monthStart(now), to: monthEnd(now));
      contextSummary =
          'Pending tasks: $pending. This month income '
          '${formatMoney(m.income, app.currency)}, expenses '
          '${formatMoney(m.expense, app.currency)}.';
    }
    final orderedIds = orderByPriority(
      AiProvider.values.map((p) => p.id).toList(),
      app.settings['ai_priority'],
    );
    for (final id in orderedIds) {
      final provider = AiProvider.fromId(id);
      if (manual && manualId != provider.id) continue;
      if (app.settings['ai_enabled_${provider.id}'] == 'false') continue;
      // Legacy master toggle: own-key providers need cloud enabled OR a
      // per-provider enable; default enabled when a key exists.
      final key = await SecureKeys.get(provider.keyStorageKey);
      if (key == null || key.isEmpty) continue;
      final model =
          app.settings['ai_model_${provider.id}'] ??
          (provider.id == app.settings['ai_provider']
              ? app.settings['ai_model']
              : null) ??
          provider.defaultModel;
      attempts.add(
        AiAttempt(
          'own_${provider.id}',
          provider.label,
          () => ensureSinhalaReply(
            (msg) => AiService.chat(
              provider,
              key,
              model,
              msg,
              customBase: app.settings['ai_base_url'],
              localContext: contextSummary,
              replyLanguage: replyLang,
            ),
            q,
            requireSinhala: wantSi,
          ),
        ),
      );
    }
    if ((!manual || manualId == 'pollinations') &&
        app.settings['ai_pollinations_enabled'] != 'false') {
      attempts.add(
        AiAttempt(
          'pollinations',
          'Pollinations (නොමිලේ)',
          () => ensureSinhalaReply(
            (msg) => FreeAiService.pollinations(msg, replyLanguage: replyLang),
            q,
            requireSinhala: wantSi,
          ),
        ),
      );
    }
    if ((!manual || manualId == 'llm7') &&
        app.settings['ai_llm7_enabled'] != 'false') {
      attempts.add(
        AiAttempt(
          'llm7',
          'LLM7 (නොමිලේ)',
          () => ensureSinhalaReply(
            (msg) => FreeAiService.llm7(msg, replyLanguage: replyLang),
            q,
            requireSinhala: wantSi,
          ),
        ),
      );
    }
    if (attempts.isNotEmpty) {
      final cooldowns = <String, int>{
        for (final e in app.settings.entries)
          if (e.key.startsWith('ai_cooldown_'))
            e.key.substring('ai_cooldown_'.length): int.tryParse(e.value) ?? 0,
      };
      final chain = AiChain(
        cooldowns: cooldowns,
        saveCooldown: (id, until) =>
            app.setSetting('ai_cooldown_$id', '$until'),
      );
      final result = await askWithFallback(
        chain,
        attempts,
        onDevice: () => _onDeviceFallback(app, q),
        requireSinhala: wantSi,
      );
      if (mounted) setState(() => _lastProvider = result.providerLabel);
      return result.text;
    }
    return _onDeviceFallback(app, q);
  }

  /// Always-visible on-device answer in natural Sinhala: greeting,
  /// thanks, date/time, Japanese phrases, how-to help, dictionary,
  /// money/tasks/documents/summary from real local data. Never silence.
  Future<String> _onDeviceFallback(AppState app, String q) async {
    final now = DateTime.now();
    final intent = detectSiIntent(q);
    switch (intent) {
      case SiIntent.phrase:
        return japanesePhraseAnswerSi(q)!;
      case SiIntent.thanks:
        return 'ඔබටත් ස්තූතියි ${app.profileName}! 🌸 තව මොනවා හරි ඕනේ නම් අසන්න.';
      case SiIntent.greeting:
        return 'ආයුබෝවන් ${app.profileName}! 🌸 මම Mira. '
            'මගෙන් සිංහලෙන්ම අසන්න පුළුවන්: "මේ මාසේ වියදම කීයද?", '
            '"අද tasks මොනවද?", "ජපන් වචනයක් කියන්න", '
            'නැත්නම් ජපන් වාක්‍යයක තේරුම (උදා: ありがとう).';
      case SiIntent.dateTime:
        return sinhalaDateTimeAnswer(now);
      case SiIntent.howTo:
        final h = howToAnswerSi(q);
        if (h != null) return h;
      case SiIntent.studyWord:
        final words = searchStarterVocab(q);
        if (words.isNotEmpty) {
          final v = words.first;
          return '🇯🇵 ${v.word} (${v.reading}, ${v.romaji})\n'
              'සිංහල තේරුම: ${v.si}\nඋදාහරණය: ${v.example}';
        }
        if (vocabData.isNotEmpty) {
          final v = vocabData[now.day % vocabData.length];
          return 'අද ජපන් වචනය 🌸\n🇯🇵 ${v.word} (${v.reading}, ${v.romaji})\n'
              'සිංහල තේරුම: ${v.si}\nඋදාහරණය: ${v.example}\n'
              'තව වචනයක් ඕනේ නම් Study → Dictionary එකේ සිංහලෙන්ම හොයන්න පුළුවන්.';
        }
      default:
        break;
    }
    // Dictionary lookup by Sinhala/English/Japanese/romaji.
    final words = searchStarterVocab(q);
    if (words.isNotEmpty && q.trim().length <= 30) {
      final v = words.first;
      return '🇯🇵 ${v.word} (${v.reading}, ${v.romaji})\n'
          'සිංහල තේරුම: ${v.si} (${v.en})\nඋදාහරණය: ${v.example}';
    }
    try {
      final db = app.db!;
      if (intent == SiIntent.money) {
        final tx = await db.list('transactions');
        final m = summarizeFinance(
          tx,
          from: monthStart(now),
          to: monthEnd(now),
        );
        final cats = expenseByCategory(tx);
        final top = cats.entries.isEmpty
            ? null
            : (cats.entries.toList()
                    ..sort((a, b) => b.value.compareTo(a.value)))
                  .first;
        return 'මේ මාසේ ඔබේ මුදල් තත්ත්වය 💰\n'
            'ආදායම: ${formatMoney(m.income, app.currency)}\n'
            'වියදම: ${formatMoney(m.expense, app.currency)}\n'
            'ඉතිරි ශේෂය: ${formatMoney(m.balance, app.currency)}'
            '${top == null ? '' : '\nවැඩිපුරම වියදම් වුණේ ${top.key} වලට (${formatMoney(top.value, app.currency)}).'}';
      }
      if (intent == SiIntent.tasks) {
        final tasks = await db.list('tasks');
        final pending = tasks.where((t) => t['status'] != 'done').toList();
        final today = pending.where((t) {
          final d = DateTime.tryParse('${t['due_at'] ?? ''}');
          return d != null && isSameDay(d, now);
        }).toList();
        if (pending.isEmpty) {
          return 'අද කරන්න ඉතිරි වැඩ නැහැ, ඔක්කොම ඉවරයි! 🎉';
        }
        final lines = (today.isEmpty ? pending.take(5) : today)
            .map((t) => '• ${t['title']}')
            .join('\n');
        return 'අද ඔබේ වැඩ ${today.length} ක් තියෙනවා, '
            'ඔක්කොම ඉතිරි වැඩ ${pending.length} ක්.\n$lines';
      }
      if (intent == SiIntent.documents) {
        final docs = await db.list('documents', orderBy: 'expiry_date ASC');
        final soon = docs.where((d) {
          final e = DateTime.tryParse('${d['expiry_date'] ?? ''}');
          return e != null && daysUntil(e, now) <= 90;
        }).toList();
        if (soon.isEmpty) {
          return 'දින 90ක් ඇතුළත කල් ඉකුත් වෙන ලේඛන නැහැ. හොඳයි! ✅';
        }
        final lines = soon
            .map((d) => '• ${d['title']}: ${d['expiry_date']}')
            .join('\n');
        return 'කල් ඉකුත් වෙන්න ළං ලේඛන ටික:\n$lines\n'
            'අලුත් කරන්න දිනයක් දාගන්න එක හොඳයි.';
      }
      if (intent == SiIntent.studyProgress) {
        final progress = await db.list('study_progress');
        final due = progress.where((p) {
          final n = DateTime.tryParse('${p['next_review'] ?? ''}');
          return n == null || !n.isAfter(now);
        }).length;
        final v = vocabData.isEmpty
            ? null
            : vocabData[now.day % vocabData.length];
        return 'ඔබේ ජපන් පාඩම් 📚 ඉගෙනගත් අයිතම ${progress.length} ක්, '
            'අද ආයෙ බලන්න තියෙන ඒවා $due ක්.'
            '${v == null ? '' : '\nඅද වචනය: ${v.word} (${v.reading}) = ${v.si}'}';
      }
      final tasks = await db.list('tasks');
      final pending = tasks.where((t) => t['status'] != 'done').length;
      final tx = await db.list('transactions');
      final m = summarizeFinance(tx, from: monthStart(now), to: monthEnd(now));
      return 'දැනට online AI එකට සම්බන්ධ වෙන්න බැරි වුණා, ඒත් මම මෙතන ඉන්නවා 🌸\n'
          'අද දවස: ඉතිරි වැඩ $pending ක්, මේ මාසේ ශේෂය '
          '${formatMoney(m.balance, app.currency)}.\n'
          'මගෙන් සිංහලෙන් අසන්න: "මේ මාසේ වියදම කීයද?", "අද tasks මොනවද?", '
          '"ජපන් වචනයක් කියන්න", "අලාම් එකක් දාන්නේ කොහොමද?"\n'
          'සාමාන්‍ය ප්‍රශ්න වලට හොඳම සිංහල උත්තර සඳහා Settings → AI තුළ '
          'ඔබේම නොමිලේ Gemini යතුරක් දාන්න.';
    } catch (_) {
      return 'ආයුබෝවන්! මම Mira 🌸 සිංහලෙන් අසන්න: වියදම, අද වැඩ, '
          'ජපන් වචනයක්, නැත්නම් වෙලාව.';
    }
  }
}

// ---------- Settings ----------
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    String valid(String? v, List<String> allowed, String fallback) =>
        allowed.contains(v) ? v! : fallback;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      children: [
        Text(
          app.l.t('settings'),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        TextFormField(
          // initialValue (not a controller created in build) so rebuilds
          // do not reset the text/cursor while typing.
          initialValue: app.profileName,
          decoration: InputDecoration(
            labelText: app.l.t('profileName'),
            border: const OutlineInputBorder(),
          ),
          onFieldSubmitted: (v) {
            final name = v.trim();
            if (name.isNotEmpty) app.setSetting('profile_name', name);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: valid(app.language, const ['si', 'en', 'ja'], 'si'),
          decoration: InputDecoration(
            labelText: app.l.t('language'),
            border: const OutlineInputBorder(),
          ),
          items: L10n.languages.entries
              .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
              .toList(),
          onChanged: (v) {
            if (v != null) app.setSetting('language', v);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: valid(app.settings['theme'], const [
            'system',
            'light',
            'dark',
          ], 'system'),
          decoration: InputDecoration(
            labelText: app.l.t('theme'),
            border: const OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'system', child: Text('System / පද්ධතිය')),
            DropdownMenuItem(value: 'light', child: Text('Light / ආලෝකය')),
            DropdownMenuItem(value: 'dark', child: Text('Dark / අඳුරු')),
          ],
          onChanged: (v) {
            if (v != null) app.setSetting('theme', v);
          },
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: valid(app.currency, const ['JPY', 'LKR', 'USD'], 'JPY'),
          decoration: InputDecoration(
            labelText: app.l.t('currency'),
            border: const OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'JPY', child: Text('JPY ¥ (default)')),
            DropdownMenuItem(value: 'LKR', child: Text('LKR Rs')),
            DropdownMenuItem(value: 'USD', child: Text('USD \$')),
          ],
          onChanged: (v) {
            if (v != null) app.setSetting('currency', v);
          },
        ),
        const Divider(height: 32),
        Text(app.l.t('backup'), style: Theme.of(context).textTheme.titleMedium),
        const Text(
          'JSON backup of all local data. Keep it private — it contains your records. / උපස්ථය රහසිගතව තබන්න.',
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.icon(
              icon: const Icon(Icons.backup),
              label: Text(app.l.t('exportData')),
              onPressed: () => _exportBackup(context, app),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.restore),
              label: Text(app.l.t('restore')),
              onPressed: () => _restoreBackup(context, app),
            ),
          ],
        ),
        const Divider(height: 32),
        Text(
          'ඒකාබද්ධතා Integrations (API keys)',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'කාලගුණය, kanji/වචන සෙවීම සහ මුදල් පරිවර්තනය යතුරක් නැතිව වැඩ කරයි. '
          'නොමිලේ Cloud AI (Gemini/Groq/OpenRouter) සහ ODPT ප්‍රවාහනය සඳහා '
          'ඔබේම නොමිලේ යතුර ආරක්ෂිතව එක් කරන්න.',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.hub),
          label: const Text('ඒකාබද්ධතා විවෘත කරන්න Open integrations'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const IntegrationsScreen()),
          ),
        ),
        const SizedBox(height: 8),
        const LanguageSwitcher(),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: valid(app.settings['mascot_style'], const [
            'realistic',
            'cute',
            'off',
          ], 'realistic'),
          decoration: const InputDecoration(
            labelText: 'Mira විලාසය Mascot style',
          ),
          items: const [
            DropdownMenuItem(
              value: 'realistic',
              child: Text('Realistic / සැබෑ පෙනුම'),
            ),
            DropdownMenuItem(value: 'cute', child: Text('Cute / හුරුබුහුටි')),
            DropdownMenuItem(value: 'off', child: Text('Off / නැත')),
          ],
          onChanged: (v) => app.setSetting('mascot_style', v ?? 'realistic'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('විශාල අකුරු Large font'),
          value: app.settings['large_font'] == 'true',
          onChanged: (v) => app.setSetting('large_font', '$v'),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Data saver (අඩු දත්ත)'),
          subtitle: const Text('සිතියම්/පින්තූර ස්වයංක්‍රීයව නොපටවයි'),
          value: app.settings['data_saver'] == 'true',
          onChanged: (v) => app.setSetting('data_saver', '$v'),
        ),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: valid(app.settings['lock_timeout_min'], const [
            '0',
            '1',
            '5',
            '15',
            'never',
          ], '5'),
          decoration: const InputDecoration(
            labelText: 'පසුබිමේ අගුළු දමන වේලාව Lock after (min)',
          ),
          items: const [
            DropdownMenuItem(value: '0', child: Text('වහාම Immediately')),
            DropdownMenuItem(value: '1', child: Text('1')),
            DropdownMenuItem(value: '5', child: Text('5')),
            DropdownMenuItem(value: '15', child: Text('15')),
            DropdownMenuItem(value: 'never', child: Text('කවදාවත් නැත Never')),
          ],
          onChanged: (v) => app.setSetting('lock_timeout_min', v ?? '5'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.delete_outline),
          label: Text('කුණු බඳුන Trash (${app.trashItems.length})'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const TrashScreen()),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.alarm_on),
          label: const Text('එලාම් විශ්වාසනීයත්වය Reliability wizard'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ReliabilityWizard()),
          ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('චලනය අඩු කරන්න Reduce motion'),
          value: app.settings['reduce_motion'] == 'true',
          onChanged: (v) => app.setSetting('reduce_motion', '$v'),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.tour),
          label: const Text('Mira tour එක නැවත බලන්න Replay tour'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const GuidedTour()),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          icon: const Icon(Icons.free_breakfast),
          label: const Text('නොමිලේ සේවා Free Services'),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const FreeServicesScreen()),
          ),
        ),
        const Divider(height: 32),
        OutlinedButton.icon(
          icon: const Icon(Icons.bug_report),
          label: const Text('අදහස්/දෝෂ වාර්තාව Feedback export'),
          onPressed: () async {
            // No secrets: only version, settings keys (not values of
            // keys/tokens), and module counts.
            final report = StringBuffer()
              ..writeln('MyLife OS v0.1.0 feedback')
              ..writeln('language=${app.settings['language']}')
              ..writeln('currency=${app.currency}')
              ..writeln(
                'settings_keys=${app.settings.keys.where((k) => !k.contains('key') && !k.contains('token')).join(',')}',
              );
            await SharePlus.instance.share(
              ShareParams(text: report.toString()),
            );
          },
        ),
        const Divider(height: 32),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.delete_forever),
          label: Text(app.l.t('deleteData')),
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              app.l.t('deleteData'),
              'This permanently deletes ALL local MyLife OS data. '
              'Export a backup first. / සියලු දත්ත මැකේ.',
            );
            if (!ok || app.db == null) return;
            await app.db!.deleteAllData();
            app.settings = {};
            await app.setSetting('language', 'si');
            await app.setSetting('currency', 'JPY');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('All data deleted / මකන ලදී')),
              );
            }
          },
        ),
        const Divider(height: 32),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('මතක් කිරීම් ශබ්දය Reminder sound'),
          value: app.settings['reminder_sound'] != 'false',
          onChanged: (v) async {
            await app.setSetting('reminder_sound', '$v');
            NotificationService.reminderSound = v;
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('මතක් කිරීම් කම්පනය Reminder vibration'),
          value: app.settings['reminder_vibration'] != 'false',
          onChanged: (v) async {
            await app.setSetting('reminder_vibration', '$v');
            NotificationService.reminderVibration = v;
          },
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.notifications_active),
          label: const Text('ශබ්දය/කම්පනය අහන්න Preview'),
          onPressed: () async {
            await NotificationService.requestPermission();
            await NotificationService.showNow(
              id: 730002,
              title: 'MyLife OS මතක් කිරීම',
              body: 'ශබ්දය සහ කම්පනය පරීක්ෂාව Preview',
            );
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('ඇප් අගුළ App lock (biometric/PIN)'),
          subtitle: const Text('ඇප් එක අරින විට ඇඟිලි සලකුණ/මුහුණ/PIN ඉල්ලයි.'),
          value: app.settings['app_lock'] == 'true',
          onChanged: (v) => app.setSetting('app_lock', '$v'),
        ),
        Text(
          'මතක් කිරීම් Reminders',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'බිල්පත් දිනට දින 2කට පෙර සහ එදින, අයවැය 80%/100% සීමාවලදී, '
          'මාසික වාර්තා දිනයේ සහ වැටුප් දිනයේ මතක් කරයි. '
          'Notification අවසරය අවශ්‍ය විට පමණක් ඉල්ලයි.',
        ),
        for (final r in const [
          ('remind_bills', 'බිල්පත් මතක් කිරීම් Bill reminders'),
          ('remind_budget', 'අයවැය සීමා ඇඟවීම් Budget alerts (80%/100%)'),
          ('remind_monthly_report', 'මාසික වාර්තා මතක් කිරීම'),
          ('remind_salary', 'වැටුප් දින මතක් කිරීම'),
        ])
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(r.$2),
            value: app.settings[r.$1] != 'false',
            onChanged: (v) => app.setSetting(r.$1, '$v'),
          ),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: app.settings['report_day'] ?? '1',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'වාර්තා දිනය (1-28)',
                  border: OutlineInputBorder(),
                ),
                onFieldSubmitted: (v) {
                  final day = int.tryParse(v.trim());
                  if (day != null && day >= 1 && day <= 28) {
                    app.setSetting('report_day', '$day');
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                initialValue: app.settings['salary_day'] ?? '25',
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'වැටුප් දිනය (1-28)',
                  border: OutlineInputBorder(),
                ),
                onFieldSubmitted: (v) {
                  final day = int.tryParse(v.trim());
                  if (day != null && day >= 1 && day <= 28) {
                    app.setSetting('salary_day', '$day');
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          icon: const Icon(Icons.notifications_active),
          label: const Text('මතක් කිරීම් සකසන්න Schedule reminders'),
          onPressed: () async {
            final (scheduled, attempted) = await FinanceReminders.scheduleAll(
              app,
            );
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    attempted == 0
                        ? 'Notification අවසරය නැත හෝ සකසන්න දෙයක් නැත.'
                        : 'මතක් කිරීම් $scheduled/$attempted ක් සකසන ලදී (තහවුරු කළ ඒවා පමණි).',
                  ),
                ),
              );
            }
          },
        ),
        const Divider(height: 32),
        Text(app.l.t('about'), style: Theme.of(context).textTheme.titleMedium),
        const Text(
          'MyLife OS v0.1.0 — One App. One Life. Complete Control.\n'
          'එකම ඇප් එකක්. එකම ජීවිතයක්. සම්පූර්ණ පාලනය.\n'
          'Offline-first. Data stays on this device unless you export it.',
        ),
      ],
    );
  }

  Future<void> _exportBackup(BuildContext context, AppState app) async {
    if (app.db == null) return;
    final backup = await app.db!.exportAll();
    final json = const JsonEncoder.withIndent('  ').convert(backup);
    String msg;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File(
        '${dir.path}/mylife_backup_${fmtDate(DateTime.now())}.json',
      );
      await f.writeAsString(json);
      msg = 'Backup saved: ${f.path}';
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: json));
      msg = 'Backup copied to clipboard (file save failed: $e)';
    }
    await app.setSetting('last_backup', DateTime.now().toIso8601String());
    await app.db!.audit('backup_export', msg);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _restoreBackup(BuildContext context, AppState app) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(app.l.t('restore')),
        content: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: TextField(
            controller: ctrl,
            maxLines: 8,
            decoration: InputDecoration(
              hintText: app.l.tr(
                'උපස්ථ JSON අලවන්න',
                'Paste backup JSON',
                'バックアップJSONを貼り付け',
              ),
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(app.l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(app.l.t('restore')),
          ),
        ],
      ),
    );
    final raw = ctrl.text;
    ctrl.dispose();
    if (ok != true || !context.mounted || app.db == null) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (e) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Invalid JSON: $e')));
      return;
    }
    final error = validateBackup(decoded);
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Invalid backup: $error')));
      return;
    }
    final confirm = await confirmDialog(
      context,
      'Overwrite all data?',
      'Restore replaces ALL current data with this backup. '
          'This cannot be undone. / වත්මන් දත්ත සියල්ල ප්‍රතිස්ථාපනය වේ.',
    );
    if (!confirm || decoded is! Map) return;
    await app.db!.importAll(decoded.cast<String, Object?>());
    app.settings = await app.db!.allSettings();
    app.bump();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Restore complete / ප්‍රතිෂ්ඨාපනය සම්පූර්ණයි'),
        ),
      );
    }
  }
}
