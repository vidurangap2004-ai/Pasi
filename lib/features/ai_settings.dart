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
import '../core/chat_actions.dart';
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

/// Assistant (v0.6, chat-first): Sinhala-first AI chat with provider
/// fallback chain (Gemini free key -> Groq/OpenRouter free ->
/// Pollinations -> LLM7 -> on-device), conversation memory, and
/// on-device chat actions: "වියදම 500 කෑම දාන්න" shows a confirmation
/// card in chat; nothing saves until the user confirms. Personal-data
/// questions are answered on-device only.
class AiScreen extends ConsumerStatefulWidget {
  const AiScreen({super.key});
  @override
  ConsumerState<AiScreen> createState() => _AiState();
}

class _Msg {
  _Msg(this.role, this.text, {this.provider, this.action});
  final String role; // user | assistant
  String text;
  final String? provider;
  final ChatAction? action;
  String actionState = 'pending'; // pending | done | cancelled
}

class _AiState extends ConsumerState<AiScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _typing = false;
  String _lastProvider = 'දුරකථනය තුළ On-device';
  final List<_Msg> _chat = [];

  static const _greeting =
      'ආයුබෝවන්! මම Mira 🌸 සිංහලෙන්ම අසන්න පුළුවන්.\n'
      '• "මේ මාසේ වියදම කීයද?"  • "අද tasks මොනවද?"\n'
      '• "වියදම 500 කෑම දාන්න"  • "හෙට 9ට plan එකක් දාන්න"\n'
      '• "shift එක දාන්න හෙට 9-5"  • "ජපන් වචනයක් කියන්න"';

  @override
  void initState() {
    super.initState();
    _chat.add(_Msg('assistant', _greeting));
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    try {
      final app = ref.read(appStateProvider);
      final rows = await app.db?.list(
        'ai_conversations',
        orderBy: 'id DESC',
        limit: 30,
      );
      if (rows == null || rows.isEmpty || !mounted) return;
      final msgs = rows.reversed
          .map((r) => _Msg('${r['role'] ?? 'assistant'}', '${r['message'] ?? ''}'))
          .where((m) => m.text.trim().isNotEmpty)
          .toList();
      if (msgs.isEmpty) return;
      setState(() {
        _chat
          ..clear()
          ..addAll(msgs);
      });
      _scrollToBottom();
    } catch (_) {
      // History is a nicety; never break chat for it.
    }
  }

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

  /// Last turns sent as context to providers (general chat only;
  /// personal-data answers never enter the provider chain).
  List<(String, String)> _history() {
    final turns = _chat
        .where((m) => m.action == null && m.text != _greeting)
        .map(
          (m) => (
            m.role == 'user' ? 'user' : 'assistant',
            m.text.length > 600 ? m.text.substring(0, 600) : m.text,
          ),
        )
        .toList();
    return turns.length <= 10 ? turns : turns.sublist(turns.length - 10);
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Column(
        children: [
          ListTile(
            leading: const MiraMascot(size: 44),
            title: Text('Mira — ${app.l.t('ai')}'),
            subtitle: Text(
              'AI: $_lastProvider',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.psychology_outlined),
                  tooltip: app.l.tr('Chat මතකය', 'Chat memory', 'チャットの記憶'),
                  onPressed: () => _showMemory(app),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_sweep_outlined),
              tooltip: app.l.tr('Chat එක මකන්න', 'Clear chat', 'チャットを消去'),
                  onPressed: _typing ? null : () => _clearChat(app),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              itemCount: _chat.length + (_typing ? 1 : 0),
              itemBuilder: (context, i) {
                if (_typing && i == _chat.length) {
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              app.l.tr(
                                'Mira හිතනවා…',
                                'Mira is typing…',
                                'ミラが考えています…',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }
                final m = _chat[i];
                final user = m.role == 'user';
                return Align(
                  alignment: user
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.85,
                    ),
                    child: Card(
                      color: user ? cs.primaryContainer : null,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.only(
                          topLeft: const Radius.circular(18),
                          topRight: const Radius.circular(18),
                          bottomLeft: Radius.circular(user ? 18 : 4),
                          bottomRight: Radius.circular(user ? 4 : 18),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SelectableText(m.text),
                            if (m.action != null) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: cs.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  m.action!.summarySi(app.currency),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              if (m.actionState == 'pending')
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    FilledButton.icon(
                                      icon: const Icon(Icons.check, size: 18),
                                      label: Text(
                                        app.l.tr('හරි, දාන්න', 'Save', '保存'),
                                      ),
                                      onPressed: () => _confirmAction(app, m),
                                    ),
                                    OutlinedButton(
                                      onPressed: () {
                                        setState(
                                          () => m.actionState = 'cancelled',
                                        );
                                        _append(
                                          app,
                                          _Msg(
                                            'assistant',
                                            'හරි, දැම්මේ නැහැ. (Cancelled.)',
                                          ),
                                        );
                                      },
                                      child: Text(app.l.t('cancel')),
                                    ),
                                  ],
                                )
                              else
                                Text(
                                  m.actionState == 'done'
                                      ? 'Saved ✓'
                                      : app.l.tr(
                                          'අවලංගු කළා',
                                          'Cancelled',
                                          'キャンセル済み',
                                        ),
                                  style: TextStyle(color: cs.primary),
                                ),
                            ],
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (m.provider != null && !user)
                                  Flexible(
                                    child: Text(
                                      m.provider!,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: cs.onSurfaceVariant,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.copy, size: 16),
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Copy',
                                  onPressed: () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: m.text),
                                    );
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text('Copied ✓'),
                                          duration: Duration(seconds: 1),
                                        ),
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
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
              child: OutlinedButton.icon(
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Muse ගෙන් අහන්න'),
                onPressed: () => _askMuse(app),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                for (final s
                    in app.l.lang == 'ja'
                        ? ['今月の支出は？', '今日のタスクは？', '日本語の単語を教えて']
                        : app.l.lang == 'en'
                        ? [
                            'How much did I spend this month?',
                            'What are my tasks today?',
                            'Add expense 500 food',
                            'Next shift?',
                          ]
                        : [
                            'මේ මාසේ වියදම කීයද?',
                            'අද tasks මොනවද?',
                            'වියදම 500 කෑම දාන්න',
                            'හෙට 9ට plan එකක් දාන්න',
                            'ඊළඟ shift එක කවදාද?',
                            'ජපන් වචනයක් කියන්න',
                          ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      label: Text(s),
                      onPressed: _typing ? null : () => _send(app, s),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    decoration: InputDecoration(
                      hintText: app.l.tr(
                        'සිංහලෙන් අසන්න… උදා: වියදම 500 කෑම දාන්න',
                        'Ask anything…',
                        '質問してください…',
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                    onSubmitted: (v) => _send(app, v),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.mic),
                  tooltip: 'කතා කරන්න Speak',
                  onPressed: () => _voice(app),
                ),
                IconButton.filled(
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

  /// Copies the question and opens the share sheet so the user can
  /// paste it into the Muse app. No unofficial Muse routing.
  Future<void> _askMuse(AppState app) async {
    var q = _input.text.trim();
    if (q.isEmpty) {
      final lastUser = _chat.where((m) => m.role == 'user').toList();
      q = lastUser.isEmpty ? '' : lastUser.last.text;
    }
    if (q.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('මුලින් ප්‍රශ්නය ලියන්න, ඊට පස්සේ Muse ගෙන් අහන්න ඔබන්න.'),
          ),
        );
      }
      return;
    }
    await Clipboard.setData(ClipboardData(text: q));
    await SharePlus.instance.share(ShareParams(text: q));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ප්‍රශ්නය copy කළා ✓ Muse app එකේ paste කරලා අහන්න.'),
        ),
      );
    }
  }

  /// In-app chat memory: user can view and clear what Mira remembers
  /// (stored only on this phone, in ai_conversations).
  Future<void> _showMemory(AppState app) async {
    final recent = _chat
        .where((m) => m.text != _greeting)
        .toList()
        .reversed
        .take(10)
        .toList()
        .reversed;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Chat මතකය / Chat memory'),
        content: SizedBox(
          width: double.maxFinite,
          child: recent.isEmpty
              ? const Text('තවම මතකයක් නැහැ. Chat කළාම මෙතන පෙන්නනවා.')
              : ListView(
                  shrinkWrap: true,
                  children: [
                    const Text(
                      'මේවා තියෙන්නේ ඔබේ phone එක ඇතුළේ විතරයි.',
                      style: TextStyle(fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                    for (final m in recent)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '${m.role == 'user' ? 'ඔබ' : 'Mira'}: ${m.text}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _clearChat(app);
            },
            child: const Text('මතකය මකන්න'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('හරි'),
          ),
        ],
      ),
    );
  }

  Future<void> _voice(AppState app) async {
    final speech = SpeechToText();
    final available = await speech.initialize();
    if (!available) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Speech recognition නැත/අවසර නැත.')),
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
  }

  Future<void> _clearChat(AppState app) async {
    final ok = await confirmDialog(
      context,
      app.l.tr('Chat එක මකන්නද?', 'Clear chat?', 'チャットを消去しますか？'),
      app.l.tr(
        'සියලුම chat පණිවිඩ මැකේ.',
        'All chat messages will be deleted.',
        'すべてのメッセージが削除されます。',
      ),
    );
    if (!ok) return;
    try {
      await app.db?.clearTable('ai_conversations');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('මකන්න බැරි වුණා: $e')));
      }
      return;
    }
    if (mounted) {
      setState(() {
        _chat
          ..clear()
          ..add(_Msg('assistant', _greeting));
      });
    }
  }

  void _append(AppState app, _Msg m) {
    if (!mounted) return;
    setState(() => _chat.add(m));
    _scrollToBottom();
    app.db
        ?.insert('ai_conversations', {'role': m.role, 'message': m.text})
        .catchError((_) => 0);
  }

  Future<void> _confirmAction(AppState app, _Msg m) async {
    final action = m.action!;
    try {
      final db = app.db;
      if (db == null) throw StateError('Database is not open');
      final text = await saveChatAction(
        action,
        insert: db.insert,
        currency: app.currency,
      );
      await db.audit('ai_chat_action', action.summarySi(app.currency));
      app.bump(); // lists refresh immediately (Data Engine)
      if (mounted) setState(() => m.actionState = 'done');
      _append(app, _Msg('assistant', '$text\nතව මොනවා හරි දාන්නද? 🌸'));
    } catch (e) {
      // Visible error, never silent (MyLife Core).
      _append(
        app,
        _Msg('assistant', 'සමාවෙන්න, save කරන්න බැරි වුණා: $e\nනැවත උත්සාහ කරන්න.'),
      );
    }
  }

  Future<void> _send(AppState app, String text) async {
    final q = text.trim();
    if (q.isEmpty || _typing || !mounted) return;
    _input.clear();
    _append(app, _Msg('user', q));

    // 1) Chat action command -> confirmation card (on-device parsing).
    final action = parseChatCommand(q, DateTime.now());
    if (action != null) {
      _append(
        app,
        _Msg(
          'assistant',
          'මේක දාන්නද? බලලා තහවුරු කරන්න 👇',
          provider: 'දුරකථනය තුළ On-device',
          action: action,
        ),
      );
      return;
    }

    final clarify = chatClarification(q);
    if (clarify != null) {
      _append(
        app,
        _Msg('assistant', clarify, provider: 'දුරකථනය තුළ On-device'),
      );
      return;
    }
    setState(() => _typing = true);
    _scrollToBottom();
    (String, String) result;
    try {
      result = await _answer(app, q).timeout(const Duration(seconds: 29));
    } catch (_) {
      result = (await _onDeviceFallback(app, q), 'දුරකථනය තුළ On-device');
    }
    if (!mounted) return;
    setState(() {
      _typing = false;
      _lastProvider = result.$2;
    });
    _append(app, _Msg('assistant', result.$1, provider: result.$2));
  }

  /// Returns (answer, providerLabel).
  Future<(String, String)> _answer(AppState app, String q) async {
    final db = app.db;
    if (db == null) {
      return (await _onDeviceFallback(app, q), 'දුරකථනය තුළ On-device');
    }
    final lower = q.toLowerCase();
    final now = DateTime.now();
    bool has(List<String> ws) =>
        ws.any((w) => q.contains(w) || lower.contains(w));

    // Personal-data questions: on-device only, never sent out.
    if (has(['shift', 'ෂිෆ්ට්', 'වැඩ මුරය']) &&
        has(['ඊළඟ', 'next', 'කවදාද', 'කීයටද', 'when'])) {
      final shifts = await db.list('work_shifts', orderBy: 'start_at ASC');
      final upcoming = shifts.where((s) {
        final st = DateTime.tryParse('${s['start_at'] ?? ''}');
        return st != null && st.isAfter(now);
      }).toList();
      if (upcoming.isEmpty) {
        return (
          'ඊළඟ වැඩ මුරයක් දාලා නැහැ. "shift එක දාන්න හෙට 9-5" කියලා '
              'මටම කියන්න, මම දාන්නම්. 🌸',
          'දුරකථනය තුළ On-device',
        );
      }
      final s = upcoming.first;
      final st = DateTime.parse('${s['start_at']}');
      final en = DateTime.tryParse('${s['end_at'] ?? ''}');
      return (
        'ඊළඟ වැඩ මුරය: ${s['employer']} — ${fmtDate(st)} '
            '${st.hour.toString().padLeft(2, '0')}:${st.minute.toString().padLeft(2, '0')}'
            '${en == null ? '' : ' සිට ${en.hour.toString().padLeft(2, '0')}:${en.minute.toString().padLeft(2, '0')} දක්වා'}.',
        'දුරකථනය තුළ On-device',
      );
    }
    if (has(['ශේෂය', 'balance', 'ඉතිරි කීයද'])) {
      final tx = await db.list('transactions');
      final m = summarizeFinance(tx, from: monthStart(now), to: monthEnd(now));
      final all = summarizeFinance(tx);
      return (
        'මේ මාසේ ශේෂය: ${formatMoney(m.balance, app.currency)} '
            '(ආදායම ${formatMoney(m.income, app.currency)}, '
            'වියදම ${formatMoney(m.expense, app.currency)}).\n'
            'ඔක්කොම කාලයේ ශේෂය: ${formatMoney(all.balance, app.currency)}.',
        'දුරකථනය තුළ On-device',
      );
    }
    if (detectSiIntent(q) != SiIntent.unknown ||
        has(['මුදල්', 'finance', 'money', 'වියදම්', 'කාර්ය', 'task'])) {
      return (await _onDeviceFallback(app, q), 'දුරකථනය තුළ On-device');
    }
    for (final v in vocabData) {
      if (q.contains(v.word) || lower.contains(v.romaji)) {
        return (
          '${v.word} (${v.reading}, ${v.romaji}) = ${v.si} / ${v.en}. '
              'උදාහරණය: ${v.example}',
          'දුරකථනය තුළ On-device',
        );
      }
    }

    // General question: provider chain with conversation memory.
    final wantSi = wantsSinhalaReply(q, app.language);
    final replyLang = wantSi ? 'si' : app.language;
    final history = _history();
    // Drop the just-added user turn; providers get it as the question.
    if (history.isNotEmpty && history.last.$1 == 'user') history.removeLast();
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
      final key = await SecureKeys.get(provider.keyStorageKey);
      if (key == null || key.isEmpty) continue;
      var model =
          app.settings['ai_model_${provider.id}'] ??
          (provider.id == app.settings['ai_provider']
              ? app.settings['ai_model']
              : null) ??
          provider.defaultModel;
      // Retired free models auto-upgrade (gemini-2.0-flash retired 2026).
      if (model == 'gemini-2.0-flash') model = provider.defaultModel;
      if (model == 'meta-llama/llama-3.3-70b-instruct:free') {
        model = provider.defaultModel;
      }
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
              history: history,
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
            (msg) => FreeAiService.pollinations(
              msg,
              replyLanguage: replyLang,
              history: history,
            ),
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
            (msg) => FreeAiService.llm7(
              msg,
              replyLanguage: replyLang,
              history: history,
            ),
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
        saveCooldown: (id, until) => app.setSetting('ai_cooldown_$id', '$until'),
      );
      final result = await askWithFallback(
        chain,
        attempts,
        onDevice: () => _onDeviceFallback(app, q),
        requireSinhala: wantSi,
      );
      return (result.text, result.providerLabel);
    }
    return (await _onDeviceFallback(app, q), 'දුරකථනය තුළ On-device');
  }

  /// Always-visible on-device answer in natural Sinhala: greeting,
  /// thanks, date/time, Japanese phrases, how-to help, dictionary,
  /// money/tasks/documents/study/summary from real local data.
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
            '"අද tasks මොනවද?", "වියදම 500 කෑම දාන්න", '
            '"හෙට 9ට plan එකක් දාන්න", "ජපන් වචනයක් කියන්න".';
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
              'සිංහල තේරුම: ${v.si}\nඋදාහරණය: ${v.example}';
        }
      default:
        break;
    }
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
        final m = summarizeFinance(tx, from: monthStart(now), to: monthEnd(now));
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
      if (intent == SiIntent.tasks || intent == SiIntent.summary) {
        final tasks = await db.list('tasks');
        final pending = tasks.where((t) => t['status'] != 'done').toList();
        final today = pending.where((t) {
          final d = DateTime.tryParse('${t['due_at'] ?? ''}');
          return d != null && isSameDay(d, now);
        }).toList();
        final tx = await db.list('transactions');
        final m = summarizeFinance(tx, from: monthStart(now), to: monthEnd(now));
        if (pending.isEmpty) {
          return 'අද කරන්න ඉතිරි වැඩ නැහැ, ඔක්කොම ඉවරයි! 🎉\n'
              'මේ මාසේ ශේෂය ${formatMoney(m.balance, app.currency)}.';
        }
        final lines = (today.isEmpty ? pending.take(5) : today)
            .map((t) => '• ${t['title']}')
            .join('\n');
        return 'අද ඔබේ වැඩ ${today.length} ක් තියෙනවා, '
            'ඔක්කොම ඉතිරි වැඩ ${pending.length} ක්.\n$lines\n'
            'මේ මාසේ ශේෂය ${formatMoney(m.balance, app.currency)}.';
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
        return 'කල් ඉකුත් වෙන්න ළං ලේඛන ටික:\n$lines';
      }
      if (intent == SiIntent.studyProgress) {
        final progress = await db.list('study_progress');
        final due = progress.where((p) {
          final n = DateTime.tryParse('${p['next_review'] ?? ''}');
          return n == null || !n.isAfter(now);
        }).length;
        final correct = progress.fold<int>(
          0,
          (s, p) => s + ((p['correct'] as num?)?.toInt() ?? 0),
        );
        final wrong = progress.fold<int>(
          0,
          (s, p) => s + ((p['wrong'] as num?)?.toInt() ?? 0),
        );
        final v = vocabData.isEmpty
            ? null
            : vocabData[now.day % vocabData.length];
        return 'ඔබේ ජපන් පාඩම් 📚\n'
            'ඉගෙනගත් අයිතම ${progress.length} ක්, අද ආයෙ බලන්න $due ක්.\n'
            'නිවැරදි පිළිතුරු $correct ක්, වැරදි $wrong ක්.'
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
          '"වියදම 500 කෑම දාන්න", "ජපන් වචනයක් කියන්න".\n'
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
              ..writeln('MyLife OS v0.6.0 feedback')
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
          'MyLife OS v0.6.0 — One App. One Life. Complete Control.\n'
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
