import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/app_state.dart';
import '../core/integrations.dart';
import 'generic_module.dart' show confirmDialog;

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

  Future<void> _newConversation(AppState app) async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('නව සංවාදය New conversation'),
        content: TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'නම Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('අවලංගු කරන්න'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ආරම්භ කරන්න'),
          ),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await app.db!.insert('communication_items', {
      'title': name.text.trim(),
      'category': 'Chat',
      'status': 'local',
      'extra': '{}',
    });
    app.bump();
    setState(() => _openConversation = name.text.trim());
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
    return FutureBuilder<List<Map<String, Object?>>>(
      key: ValueKey(app.revision),
      future: app.db!.list('communication_items'),
      builder: (context, snap) {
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
              label: const Text('නව සංවාදය New chat'),
              onPressed: () => _newConversation(app),
            ),
            if (chats.isEmpty) const Text('සංවාද නැත. No conversations yet.'),
            for (final c in chats)
              ListTile(
                leading: CircleAvatar(child: Text('${c['title']}'[0])),
                title: Text('${c['title']}'),
                subtitle: const Text('Local · දුරකථනය තුළ'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () =>
                    setState(() => _openConversation = '${c['title']}'),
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
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _sendLocal(AppState app) async {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    await app.db!.insert('chat_messages', {
      'title': widget.name,
      'category': 'me',
      'status': 'saved-local', // ✓ saved on device; not delivered
      'date': DateTime.now().toIso8601String(),
      'note': text,
      'extra': '{}',
    });
    _input.clear();
    app.bump();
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
          child: FutureBuilder<List<Map<String, Object?>>>(
            key: ValueKey(app.revision),
            future: app.db!.list('chat_messages', orderBy: 'id ASC'),
            builder: (context, snap) {
              final msgs = (snap.data ?? [])
                  .where((m) => m['title'] == widget.name)
                  .toList();
              if (msgs.isEmpty) {
                return const Center(child: Text('පණිවිඩ නැත.'));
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
                      constraints: const BoxConstraints(maxWidth: 300),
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
                          Text('${m['note']}'),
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
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  decoration: const InputDecoration(
                    hintText: 'පණිවිඩය Message…',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _sendLocal(app),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.send),
                onPressed: () => _sendLocal(app),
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

  Future<void> _test(AppState app) async {
    final token = _token.text.trim().isNotEmpty
        ? _token.text.trim()
        : await SecureKeys.get('telegram_bot_token') ?? '';
    final chatId = _chatId.text.trim().isNotEmpty
        ? _chatId.text.trim()
        : app.settings['telegram_chat_id'] ?? '';
    if (token.isEmpty || chatId.isEmpty) {
      setState(() => _status = 'Token සහ chat ID අවශ්‍යයි.');
      return;
    }
    await SecureKeys.set('telegram_bot_token', token);
    await app.setSetting('telegram_chat_id', chatId);
    try {
      final resp = await http
          .post(
            Uri.parse('https://api.telegram.org/bot$token/sendMessage'),
            body: {
              'chat_id': chatId,
              'text': 'MyLife OS: Telegram සම්බන්ධතාවය වැඩ කරයි ✅',
            },
          )
          .timeout(const Duration(seconds: 15));
      final ok =
          resp.statusCode == 200 &&
          (jsonDecode(resp.body) as Map)['ok'] == true;
      setState(
        () => _status = ok
            ? 'සාර්ථකයි ✅ Telegram එකට පණිවිඩය ගියා.'
            : 'අසාර්ථකයි: ${resp.statusCode}',
      );
    } catch (e) {
      setState(() => _status = 'දෝෂය: $e');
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
              onPressed: () => _test(app),
              child: const Text('සුරකා පරීක්ෂා කරන්න Test'),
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
                content: TextField(controller: ctrl),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('අවලංගු කරන්න'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('සුරකින්න'),
                  ),
                ],
              ),
            );
            if (ok == true) {
              await app.setSetting('firebase_project_id', ctrl.text.trim());
            }
          },
        ),
      ),
    );
  }
}
