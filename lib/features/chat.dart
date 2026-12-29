import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/app_state.dart';
import '../core/integrations.dart';
import 'generic_module.dart' show confirmDialog, disposeControllersLater;

const _channel = MethodChannel('com.viduranga.mylifeos/calls');

/// MyLife Chat (v0.1 local): conversation list + chat bubbles backed by
/// local DB for notes/drafts, clearly labelled local until a backend is
/// connected. Real multi-user chat needs Firebase/Supabase (see
/// docs/CHAT_ARCHITECTURE.md). Sending to real people goes through
/// WhatsApp/Telegram/SMS/email deep links with user confirmation.
class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key});
  @override
  ConsumerState<ChatScreen> createState() => _ChatState();
}

class _ChatState extends ConsumerState<ChatScreen> {
  String? _openConversation;
  Future<List<Map<String, Object?>>>? _future;
  int? _futureRevision;
  List<Map<String, Object?>>? _lastData;

  Future<void> _newConversation(AppState app) async {
    if (app.db == null) return;
    final name = TextEditingController();
    String? error;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setS) => AlertDialog(
            title: Text(app.l.tr('නව සංවාදය', 'New conversation', '新しい会話')),
            content: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: TextField(
                controller: name,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: app.l.tr('නම', 'Name', '名前'),
                  errorText: error,
                ),
                onSubmitted: (_) {
                  if (name.text.trim().isEmpty) {
                    setS(
                      () => error = app.l.tr(
                        'නමක් දාන්න.',
                        'Enter a name.',
                        '名前を入力してください。',
                      ),
                    );
                  } else {
                    Navigator.pop(ctx, true);
                  }
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(app.l.t('cancel')),
              ),
              FilledButton(
                onPressed: () {
                  if (name.text.trim().isEmpty) {
                    setS(
                      () => error = app.l.tr(
                        'නමක් දාන්න.',
                        'Enter a name.',
                        '名前を入力してください。',
                      ),
                    );
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: Text(app.l.tr('ආරම්භ කරන්න', 'Start', '開始')),
              ),
            ],
          ),
        ),
      );
      if (ok != true || name.text.trim().isEmpty) return;
      final title = name.text.trim();
      // Conversations are keyed by title: reuse an existing one instead
      // of creating a duplicate that silently merges message history.
      final existing = await app.db!.list('communication_items');
      final duplicate = existing.any(
        (r) => r['category'] == 'Chat' && '${r['title']}' == title,
      );
      if (!duplicate) {
        await app.db!.insert('communication_items', {
          'title': title,
          'category': 'Chat',
          'status': 'local',
          'extra': '{}',
        });
        app.bump();
      }
      if (mounted) setState(() => _openConversation = title);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              app.l.tr(
                'සංවාදය සාදන්න බැරි වුණා.',
                'Could not create conversation.',
                '会話を作成できませんでした。',
              ),
            ),
          ),
        );
      }
    } finally {
      disposeControllersLater([name]);
    }
  }

  Future<void> _deleteConversation(
    AppState app,
    Map<String, Object?> chat,
  ) async {
    if (app.db == null || chat['id'] is! num) return;
    final title = '${chat['title'] ?? ''}';
    final ok = await confirmDialog(
      context,
      app.l.t('delete'),
      app.l.tr(
        '"$title" සංවාදය සහ එහි පණිවිඩ මකන්නද?',
        'Delete conversation "$title" and its messages?',
        '会話「$title」とそのメッセージを削除しますか？',
      ),
    );
    if (!ok) return;
    try {
      final msgs = await app.db!.list('chat_messages');
      for (final m in msgs.where((m) => '${m['title']}' == title)) {
        if (m['id'] is num) {
          await app.db!.delete('chat_messages', (m['id'] as num).toInt());
        }
      }
      await app.db!.delete('communication_items', (chat['id'] as num).toInt());
      app.bump();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (_openConversation != null) {
      return _ConversationView(
        name: _openConversation!,
        onBack: () => setState(() => _openConversation = null),
      );
    }
    if (app.db == null) return Center(child: Text(app.l.t('noData')));
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = app.db!.list('communication_items');
    }
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData && !snap.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
        final chats = (snap.data ?? [])
            .where((r) => r['category'] == 'Chat')
            .toList();
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const Card(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'MyLife Chat (v0.1): සංවාද දැනට දුරකථනය තුළ පමණි '
                  '(සටහන්/drafts). සැබෑ chat එකට backend එකක් '
                  '(Firebase/Supabase නොමිලේ) සම්බන්ධ කළ යුතුයි — '
                  'Settings තුළ තත්ත්වය බලන්න. WhatsApp/Telegram '
                  'හරහා යැවීමට සංවාදය ඇර share කරන්න.',
                ),
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.chat),
              label: Text(app.l.tr('නව සංවාදය', 'New chat', '新しいチャット')),
              onPressed: () => _newConversation(app),
            ),
            if (chats.isEmpty)
              Text(
                app.l.tr('සංවාද නැත.', 'No conversations yet.', '会話がまだありません。'),
              ),
            for (final c in chats)
              ListTile(
                leading: CircleAvatar(
                  child: Text(
                    '${c['title'] ?? '?'}'.trim().isEmpty
                        ? '?'
                        : '${c['title']}'.trim().characters.first,
                  ),
                ),
                title: Text('${c['title'] ?? ''}'),
                subtitle: Text(
                  app.l.tr('දුරකථනය තුළ පමණි', 'Local only', '端末内のみ'),
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: app.l.t('delete'),
                  onPressed: () => _deleteConversation(app, c),
                ),
                onTap: () =>
                    setState(() => _openConversation = '${c['title']}'),
                onLongPress: () => _deleteConversation(app, c),
              ),
            const Divider(),
            const _TelegramBotCard(),
            const _BackendConfigCard(),
          ],
        );
      },
    );
  }
}

class _ConversationView extends ConsumerStatefulWidget {
  const _ConversationView({required this.name, required this.onBack});
  final String name;
  final VoidCallback onBack;
  @override
  ConsumerState<_ConversationView> createState() => _ConversationState();
}

class _ConversationState extends ConsumerState<_ConversationView> {
  final _input = TextEditingController();
  Future<List<Map<String, Object?>>>? _future;
  int? _futureRevision;
  List<Map<String, Object?>>? _lastData;
  bool _sending = false;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _sendLocal(AppState app) async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending || app.db == null) return;
    setState(() => _sending = true);
    _input.clear();
    try {
      await app.db!.insert('chat_messages', {
        'title': widget.name,
        'category': 'me',
        'status': 'saved-local', // ✓ saved on device; not delivered
        'date': DateTime.now().toIso8601String(),
        'note': text,
        'extra': '{}',
      });
      app.bump();
    } catch (_) {
      if (mounted && _input.text.isEmpty) _input.text = text;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              app.l.tr(
                'පණිවිඩය සුරකින්න බැරි වුණා. නැවත උත්සාහ කරන්න.',
                'Could not save the message. Please try again.',
                'メッセージを保存できませんでした。もう一度お試しください。',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _shareVia(String service, String text) async {
    final encoded = Uri.encodeComponent(text);
    final url = switch (service) {
      'whatsapp' => 'https://wa.me/?text=$encoded',
      'telegram' => 'https://t.me/share/url?url=&text=$encoded',
      'sms' => 'sms:?body=$encoded',
      'email' => 'mailto:?body=$encoded',
      _ => '',
    };
    if (url.isEmpty) return;
    try {
      await _channel.invokeMethod('openUrl', {'url': url});
    } catch (_) {
      await SharePlus.instance.share(ShareParams(text: text));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    return Column(
      children: [
        ListTile(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.onBack,
          ),
          title: Text(widget.name),
          subtitle: const Text('Local notes · ✓ = දුරකථනයේ සුරකින ලදී'),
          trailing: PopupMenuButton<String>(
            icon: const Icon(Icons.share),
            onSelected: (service) async {
              final text = _input.text.trim();
              if (text.isEmpty) return;
              if (await confirmDialog(context, '$service හරහා යවන්නද?', text)) {
                await _shareVia(service, text);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'whatsapp', child: Text('WhatsApp')),
              PopupMenuItem(value: 'telegram', child: Text('Telegram')),
              PopupMenuItem(value: 'sms', child: Text('SMS')),
              PopupMenuItem(value: 'email', child: Text('Email')),
            ],
          ),
        ),
        Expanded(
          child: Builder(
            builder: (context) {
              if (app.db == null) {
                return Center(child: Text(app.l.t('noData')));
              }
              if (_future == null || _futureRevision != app.revision) {
                _futureRevision = app.revision;
                _future = app.db!.list('chat_messages', orderBy: 'id ASC');
              }
              return FutureBuilder<List<Map<String, Object?>>>(
                future: _future,
                initialData: _lastData,
                builder: (context, snap) {
                  if (snap.hasData) _lastData = snap.data;
                  if (!snap.hasData && !snap.hasError) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final msgs = (snap.data ?? [])
                      .where((m) => m['title'] == widget.name)
                      .toList();
                  if (msgs.isEmpty) {
                    return Center(
                      child: Text(
                        app.l.tr(
                          'පණිවිඩ නැත.',
                          'No messages yet.',
                          'メッセージがまだありません。',
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: msgs.length,
                    itemBuilder: (context, i) {
                      final m = msgs[i];
                      final mine = m['category'] == 'me';
                      final when = DateTime.tryParse('${m['date']}');
                      return Align(
                        alignment: mine
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(10),
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                          ),
                          decoration: BoxDecoration(
                            color: mine
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${m['note'] ?? ''}'),
                              Text(
                                '${when != null ? '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}' : ''}'
                                '${mine ? ' ✓' : ''}',
                                style: const TextStyle(fontSize: 10),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  decoration: InputDecoration(
                    hintText: app.l.tr('පණිවිඩය…', 'Message…', 'メッセージ…'),
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _sendLocal(app),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.send),
                onPressed: _sending ? null : () => _sendLocal(app),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Telegram Bot (free): user creates own bot via BotFather, pastes token
/// (secure storage) + chat id; app can send reminders/alerts to themselves.
class _TelegramBotCard extends ConsumerStatefulWidget {
  const _TelegramBotCard();
  @override
  ConsumerState<_TelegramBotCard> createState() => _TelegramBotState();
}

class _TelegramBotState extends ConsumerState<_TelegramBotCard> {
  final _token = TextEditingController();
  final _chatId = TextEditingController();
  @override
  void dispose() {
    _token.dispose();
    _chatId.dispose();
    super.dispose();
  }

  String _status = '';
  bool _busy = false;

  Future<void> _test(AppState app) async {
    if (_busy) return;
    final token = _token.text.trim().isNotEmpty
        ? _token.text.trim()
        : await SecureKeys.get('telegram_bot_token') ?? '';
    final chatId = _chatId.text.trim().isNotEmpty
        ? _chatId.text.trim()
        : app.settings['telegram_chat_id'] ?? '';
    if (token.isEmpty || chatId.isEmpty) {
      if (mounted) setState(() => _status = 'Token සහ chat ID අවශ්‍යයි.');
      return;
    }
    setState(() => _busy = true);
    try {
      await SecureKeys.set('telegram_bot_token', token);
      await app.setSetting('telegram_chat_id', chatId);
      final resp = await http
          .post(
            Uri.parse('https://api.telegram.org/bot$token/sendMessage'),
            body: {
              'chat_id': chatId,
              'text': 'MyLife OS: Telegram සම්බන්ධතාවය වැඩ කරයි ✅',
            },
          )
          .timeout(const Duration(seconds: 15));
      var ok = false;
      if (resp.statusCode == 200) {
        try {
          final decoded = jsonDecode(resp.body);
          ok = decoded is Map && decoded['ok'] == true;
        } catch (_) {}
      }
      if (ok) _token.clear();
      if (mounted) {
        setState(
          () => _status = ok
              ? 'සාර්ථකයි ✅ Telegram එකට පණිවිඩය ගියා.'
              : 'අසාර්ථකයි (${resp.statusCode}). Token එකයි chat ID එකයි '
                    'හරිද බලන්න.',
        );
      }
    } catch (_) {
      // Never show the raw error: the request URL contains the bot
      // token, and exception text can include that URL.
      if (mounted) {
        setState(
          () => _status =
              'සම්බන්ධ වෙන්න බැරි වුණා. internet එක බලලා නැවත උත්සාහ කරන්න.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Telegram Bot (නොමිලේ) — මතක් කිරීම් Telegram එකට',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              '1) Telegram හි @BotFather ට /newbot යවන්න\n'
              '2) ලැබෙන token එක මෙහි අලවන්න\n'
              '3) ඔබේ bot එකට පණිවිඩයක් යවා, @userinfobot '
              'වලින් chat ID එක ගන්න\n'
              'Token එක secure storage හි පමණක් තැබේ.',
              style: TextStyle(fontSize: 12),
            ),
            TextField(
              controller: _token,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Bot token'),
            ),
            TextField(
              controller: _chatId,
              decoration: InputDecoration(
                labelText: 'Chat ID',
                hintText: app.settings['telegram_chat_id'] ?? '',
              ),
            ),
            FilledButton(
              onPressed: _busy ? null : () => _test(app),
              child: Text(
                app.l.tr('සුරකා පරීක්ෂා කරන්න', 'Save & test', '保存してテスト'),
              ),
            ),
            if (_status.isNotEmpty) Text(_status),
          ],
        ),
      ),
    );
  }
}

class _BackendConfigCard extends ConsumerWidget {
  const _BackendConfigCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final app = ref.watch(appStateProvider);
    final configured = (app.settings['firebase_project_id'] ?? '').isNotEmpty;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.cloud_off),
        title: const Text('MyLife Chat backend'),
        subtitle: Text(
          configured
              ? 'Project ID සුරකා ඇත — live chat තවම සක්‍රිය නැත.'
              : 'සම්බන්ධ නැත. Firebase/Supabase නොමිලේ backend එකක් '
                    'අවශ්‍යයි (docs/CHAT_ARCHITECTURE.md).',
        ),
        trailing: TextButton(
          child: const Text('සකසන්න'),
          onPressed: () async {
            final ctrl = TextEditingController(
              text: app.settings['firebase_project_id'] ?? '',
            );
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Firebase project ID'),
                content: Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(ctx).bottom,
                  ),
                  child: TextField(controller: ctrl),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(app.l.t('cancel')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(app.l.t('save')),
                  ),
                ],
              ),
            );
            if (ok == true) {
              await app.setSetting('firebase_project_id', ctrl.text.trim());
            }
            disposeControllersLater([ctrl]);
          },
        ),
      ),
    );
  }
}
