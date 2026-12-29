import 'dart:async';
import 'dart:convert';

import 'package:dart_nostr/dart_nostr.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/app_state.dart';
import '../core/integrations.dart';
import '../core/notifications.dart';
import 'generic_module.dart' show confirmDialog;
import 'stickers.dart';

const defaultRelays = [
  'wss://relay.damus.io',
  'wss://nos.lol',
  'wss://relay.primal.net',
];

/// Real MyLife Chat on Nostr: no account, no server, no cost.
/// Identity = secp256k1 keypair; private key only in secure storage.
/// DMs are NIP-17 gift-wrapped (NIP-44/59); relays cannot read them.
class NostrChatService {
  static final _nostr = Nostr.instance;
  static NostrKeyPairs? keyPair;
  static StreamSubscription<NostrEvent>? _sub;
  static bool connected = false;

  static String get npub => keyPair == null
      ? ''
      : _nostr.nips.nip19.encodePublicKeyToNpub(keyPair!.public);

  static Future<NostrKeyPairs?> loadIdentity() async {
    final priv = await SecureKeys.get('nostr_private_key');
    if (priv == null || priv.isEmpty) return null;
    keyPair = NostrKeyPairs(private: priv);
    return keyPair;
  }

  static Future<NostrKeyPairs> generateIdentity() async {
    final kp = _nostr.keys.generateKeyPair();
    await SecureKeys.set('nostr_private_key', kp.private);
    keyPair = kp;
    return kp;
  }

  static Future<NostrKeyPairs> importIdentity(String nsecOrHex) async {
    final input = nsecOrHex.trim();
    final priv = input.startsWith('nsec1')
        ? _nostr.nips.nip19.decodeNsecKeyToPrivateKey(input)
        : input;
    final kp = NostrKeyPairs(private: priv);
    await SecureKeys.set('nostr_private_key', kp.private);
    keyPair = kp;
    return kp;
  }

  static String exportNsec() =>
      _nostr.nips.nip19.encodePrivateKeyToNsec(keyPair!.private);

  static String pubkeyFromNpub(String npubOrHex) {
    final input = npubOrHex.trim();
    return input.startsWith('npub1')
        ? _nostr.nips.nip19.decodeNpubKeyToPublicKey(input)
        : input;
  }

  static List<String> relays(AppState app) {
    final raw = app.settings['nostr_relays'];
    if (raw == null || raw.isEmpty) return defaultRelays;
    return raw.split(',').where((e) => e.isNotEmpty).toList();
  }

  static Future<bool> connect(AppState app) async {
    if (keyPair == null) await loadIdentity();
    if (keyPair == null) return false;
    final signer = NostrLocalKeySigner(keyPair!);
    final result = await _nostr.connect(relays(app), signer: signer);
    connected = result.isSuccess;
    if (connected) _subscribe(app);
    return connected;
  }

  static void _subscribe(AppState app) {
    _sub?.cancel();
    final result = _nostr.subscribe(
      NostrFilter(kinds: const [1059], p: [keyPair!.public], limit: 100),
    );
    result.fold((stream) {
      _sub = stream.stream.listen((event) => _onGiftWrap(app, event));
    }, (_) {});
  }

  static Future<void> _onGiftWrap(AppState app, NostrEvent event) async {
    try {
      final nip17 = NostrNip17(signer: NostrLocalKeySigner(keyPair!));
      final rumor = await nip17.unwrapMessage(event);
      final sender = rumor.pubkey;
      final mine = sender == keyPair!.public;
      final peer = mine
          ? ((rumor.tags ?? const <List<String>>[])
                    .where((t) => t.isNotEmpty && t[0] == 'p')
                    .map((t) => t.length > 1 ? t[1] : '')
                    .firstOrNull ??
                sender)
          : sender;
      // Dedupe by rumor id.
      final existing = await app.db!.list('chat_messages');
      if (existing.any((m) => '${m['extra']}'.contains('${rumor.id}'))) {
        return;
      }
      final contacts = await app.db!.list('communication_items');
      final isContact = contacts.any(
        (c) =>
            c['category'] == 'NostrContact' && '${c['extra']}'.contains(peer),
      );
      final blocked = (app.settings['nostr_blocked'] ?? '')
          .split(',')
          .contains(peer);
      if (blocked) return;
      await app.db!.insert('chat_messages', {
        'title': peer,
        'category': mine ? 'me' : 'them',
        'status': mine
            ? 'published'
            : isContact
            ? 'unread'
            : 'request',
        'date': (rumor.createdAt ?? DateTime.now()).toIso8601String(),
        'note': rumor.content,
        'extra': jsonEncode({'rumor_id': rumor.id, 'nostr': true}),
      });
      app.bump();
      if (!mine) {
        await NotificationService.showNow(
          id: 740000 + (peer.hashCode.abs() % 1000),
          title: 'MyLife Chat',
          body: isContact
              ? 'නව පණිවිඩයක් New message'
              : 'නව ඉල්ලීමක් Message request',
        );
      }
    } catch (_) {
      // Not for us / malformed: ignore.
    }
  }

  /// Sends a NIP-17 DM. Returns true when a relay accepted it.
  static Future<bool> send(AppState app, String peerPubkey, String text) async {
    if (keyPair == null) await loadIdentity();
    if (keyPair == null) return false;
    if (!connected) await connect(app);
    final nip17 = NostrNip17(signer: NostrLocalKeySigner(keyPair!));
    final rumor = nip17.createChatMessageRumor(
      content: text,
      recipientPubkeys: [peerPubkey],
    );
    var ok = false;
    for (final recipient in [peerPubkey, keyPair!.public]) {
      final wrap = await nip17.wrapMessage(rumor, recipient);
      final result = await _nostr.publish(wrap);
      if (result.isSuccess && recipient == peerPubkey) ok = true;
    }
    await app.db!.insert('chat_messages', {
      'title': peerPubkey,
      'category': 'me',
      'status': ok ? 'published' : 'failed',
      'date': DateTime.now().toIso8601String(),
      'note': text,
      'extra': jsonEncode({'rumor_id': rumor.id, 'nostr': true}),
    });
    app.bump();
    return ok;
  }

  static Future<bool> publishProfile(AppState app, String name) async {
    if (keyPair == null) return false;
    if (!connected) await connect(app);
    final signer = NostrLocalKeySigner(keyPair!);
    final event = await signer.sign(
      NostrEvent(
        content: jsonEncode({'name': name, 'display_name': name}),
        createdAt: DateTime.now(),
        id: null,
        kind: 0,
        pubkey: keyPair!.public,
        sig: null,
        tags: const [],
      ),
    );
    final result = await _nostr.publish(event);
    return result.isSuccess;
  }
}

class NostrChatScreen extends ConsumerStatefulWidget {
  const NostrChatScreen({super.key});
  @override
  ConsumerState<NostrChatScreen> createState() => _NostrChatState();
}

class _NostrChatState extends ConsumerState<NostrChatScreen> {
  bool _loading = true;
  String? _openPeer;
  String _openName = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final app = ref.read(appStateProvider);
      await NostrChatService.loadIdentity();
      if (NostrChatService.keyPair != null) {
        await NostrChatService.connect(app);
      }
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_openPeer != null) {
      return _NostrConversation(
        peer: _openPeer!,
        name: _openName,
        onBack: () => setState(() => _openPeer = null),
      );
    }
    if (NostrChatService.keyPair == null) {
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const _NostrExplainer(),
          FilledButton.icon(
            icon: const Icon(Icons.key),
            label: const Text('නව අනන්‍යතාවක් හදන්න Create identity'),
            onPressed: () async {
              await NostrChatService.generateIdentity();
              await NostrChatService.connect(app);
              setState(() {});
            },
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.upload),
            label: const Text('nsec එකක් import කරන්න'),
            onPressed: () => _importDialog(app),
          ),
        ],
      );
    }
    return FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      key: ValueKey(app.revision),
      future: () async {
        return <String, List<Map<String, Object?>>>{
          'contacts': await app.db!.list('communication_items'),
          'messages': await app.db!.list('chat_messages', orderBy: 'id ASC'),
        };
      }(),
      builder: (context, snap) {
        final contacts = (snap.data?['contacts'] ?? [])
            .where((c) => c['category'] == 'NostrContact')
            .toList();
        final messages = (snap.data?['messages'] ?? [])
            .where((m) => '${m['extra']}'.contains('nostr'))
            .toList();
        final requests = messages
            .where((m) => m['status'] == 'request')
            .map((m) => '${m['title']}')
            .toSet();
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            const _NostrExplainer(),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    QrImageView(data: NostrChatService.npub, size: 140),
                    SelectableText(
                      NostrChatService.npub,
                      style: const TextStyle(fontSize: 11),
                    ),
                    Text(
                      NostrChatService.connected
                          ? 'Relays: සම්බන්ධයි connected'
                          : 'Relays: සම්බන්ධ නැත not connected',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => Clipboard.setData(
                            ClipboardData(text: NostrChatService.npub),
                          ),
                          child: const Text('npub copy'),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            await NostrChatService.connect(app);
                            setState(() {});
                          },
                          child: const Text('Reconnect'),
                        ),
                        OutlinedButton(
                          onPressed: () => _backupDialog(),
                          child: const Text('nsec backup'),
                        ),
                        OutlinedButton(
                          onPressed: () => _profileDialog(app),
                          child: const Text('නම Profile'),
                        ),
                        OutlinedButton(
                          onPressed: () => _relaysDialog(app),
                          child: const Text('Relays'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.person_add),
              label: const Text('සම්බන්ධතාවක් එකතු කරන්න Add contact (npub)'),
              onPressed: () => _addContact(app),
            ),
            if (requests.isNotEmpty) ...[
              const Text(
                'ඉල්ලීම් Message requests (නොදන්නා අය)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final peer in requests)
                ListTile(
                  leading: const Icon(Icons.mark_email_unread),
                  title: Text(peer.substring(0, 16)),
                  subtitle: const Text('පිළිගැනීමට tap කරන්න'),
                  onTap: () => setState(() {
                    _openPeer = peer;
                    _openName = peer.substring(0, 12);
                  }),
                ),
            ],
            const Text(
              'සම්බන්ධතා Contacts',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            if (contacts.isEmpty)
              const Text('තවම නැත. යහළුවාගේ npub එක එකතු කරන්න.'),
            for (final c in contacts)
              Builder(
                builder: (context) {
                  final extra = jsonDecode('${c['extra']}') as Map;
                  final peer = '${extra['pubkey']}';
                  final unread = messages
                      .where(
                        (m) => m['title'] == peer && m['status'] == 'unread',
                      )
                      .length;
                  return ListTile(
                    leading: CircleAvatar(child: Text('${c['title']}'[0])),
                    title: Text('${c['title']}'),
                    subtitle: Text(peer.substring(0, 16)),
                    trailing: unread > 0
                        ? Badge(label: Text('$unread'))
                        : const Icon(Icons.chevron_right),
                    onTap: () => setState(() {
                      _openPeer = peer;
                      _openName = '${c['title']}';
                    }),
                    onLongPress: () async {
                      if (await confirmDialog(
                        context,
                        'Block කරන්නද?',
                        '${c['title']}',
                      )) {
                        final blocked =
                            (app.settings['nostr_blocked'] ?? '')
                                .split(',')
                                .where((e) => e.isNotEmpty)
                                .toSet()
                              ..add(peer);
                        await app.setSetting(
                          'nostr_blocked',
                          blocked.join(','),
                        );
                      }
                    },
                  );
                },
              ),
          ],
        );
      },
    );
  }

  Future<void> _importDialog(AppState app) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('nsec import'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'nsec1…'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('අවලංගු කරන්න'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await NostrChatService.importIdentity(ctrl.text);
      await NostrChatService.connect(app);
      setState(() {});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('අවලංගු nsec: $e')));
      }
    }
  }

  Future<void> _backupDialog() async {
    if (!await confirmDialog(
      context,
      '⚠️ nsec = ඔබේ ගිණුම',
      'මෙය ලැබෙන කෙනාට ඔබ ලෙස chat කළ හැක. කිසිවෙකුට එවන්න එපා. '
          'ආරක්ෂිත තැනක ලියා තබන්න. පෙන්වන්නද?',
    )) {
      return;
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ඔබේ nsec (රහසිගතයි)'),
        content: SelectableText(NostrChatService.exportNsec()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('වසන්න'),
          ),
        ],
      ),
    );
  }

  Future<void> _profileDialog(AppState app) async {
    final ctrl = TextEditingController(
      text: app.settings['nostr_name'] ?? app.profileName,
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('පෙන්වන නම Display name'),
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
    if (ok != true) return;
    await app.setSetting('nostr_name', ctrl.text.trim());
    final published = await NostrChatService.publishProfile(
      app,
      ctrl.text.trim(),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            published ? 'Profile ප්‍රකාශ කළා' : 'සුරකින ලදී (relay නැත)',
          ),
        ),
      );
    }
  }

  Future<void> _relaysDialog(AppState app) async {
    final ctrl = TextEditingController(
      text: NostrChatService.relays(app).join('\n'),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Relays (එකකට එක පේළියක්)'),
        content: TextField(controller: ctrl, maxLines: 5),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('අවලංගු කරන්න'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('සුරකා reconnect'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final relays = ctrl.text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.startsWith('wss://'))
        .join(',');
    await app.setSetting('nostr_relays', relays);
    await NostrChatService.connect(app);
    setState(() {});
  }

  Future<void> _addContact(AppState app) async {
    final npubCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('සම්බන්ධතාව Add contact'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(labelText: 'නම Nickname'),
            ),
            TextField(
              controller: npubCtrl,
              decoration: const InputDecoration(labelText: 'npub1…'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('අවලංගු කරන්න'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('එකතු කරන්න'),
          ),
        ],
      ),
    );
    if (ok != true || npubCtrl.text.trim().isEmpty) return;
    try {
      final pubkey = NostrChatService.pubkeyFromNpub(npubCtrl.text);
      await app.db!.insert('communication_items', {
        'title': nameCtrl.text.trim().isEmpty
            ? pubkey.substring(0, 12)
            : nameCtrl.text.trim(),
        'category': 'NostrContact',
        'status': 'contact',
        'extra': jsonEncode({'pubkey': pubkey}),
      });
      app.bump();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('අවලංගු npub: $e')));
      }
    }
  }
}

class _NostrExplainer extends StatelessWidget {
  const _NostrExplainer();
  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.all(12),
        child: Text(
          'MyLife Chat (Nostr): ගිණුමක් නැත, server එකක් නැත, '
          'ගාස්තුවක් නැත. ඔබේ යතුර (key) තමයි ඔබේ අනන්‍යතාව — '
          'යතුර නැති වුණොත් ගිණුම නැති වෙනවා, ඒ නිසා nsec එක '
          'ආරක්ෂිතව backup කරන්න. පණිවිඩ encrypted (NIP-17) නිසා '
          'relays වලට කියවිය නොහැක. ඇප් එක සම්පූර්ණයෙන් වැසුවොත් '
          'දැනුම්දීම් පමා විය හැක (push server එකක් නැත).',
        ),
      ),
    );
  }
}

class _NostrConversation extends ConsumerStatefulWidget {
  const _NostrConversation({
    required this.peer,
    required this.name,
    required this.onBack,
  });
  final String peer;
  final String name;
  final VoidCallback onBack;
  @override
  ConsumerState<_NostrConversation> createState() => _NostrConversationState();
}

class _NostrConversationState extends ConsumerState<_NostrConversation> {
  final _input = TextEditingController();
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  bool _sending = false;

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
          subtitle: const Text('NIP-17 encrypted · relays කියවිය නොහැක'),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, Object?>>>(
            key: ValueKey(app.revision),
            future: app.db!.list('chat_messages', orderBy: 'id ASC'),
            builder: (context, snap) {
              final msgs = (snap.data ?? [])
                  .where(
                    (m) =>
                        m['title'] == widget.peer &&
                        '${m['extra']}'.contains('nostr'),
                  )
                  .toList();
              // Mark read.
              for (final m in msgs.where(
                (m) => m['status'] == 'unread' || m['status'] == 'request',
              )) {
                app.db!.update('chat_messages', m['id'] as int, {
                  'status': 'read',
                });
              }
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
                  final tick = switch (m['status']) {
                    'published' => ' ✓✓',
                    'failed' => ' ⚠️ failed — නැවත උත්සාහ කරන්න',
                    _ => '',
                  };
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
                          if (parseStickerMessage('${m['note']}') != null)
                            StickerImage(
                              id: parseStickerMessage('${m['note']}')!,
                            )
                          else
                            Text('${m['note']}'),
                          Text(
                            '${when != null ? '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}' : ''}$tick',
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
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _input,
          builder: (context, value, _) {
            final suggestions = suggestStickers(value.text);
            if (suggestions.isEmpty) return const SizedBox.shrink();
            return SizedBox(
              height: 76,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final sticker in suggestions)
                    InkWell(
                      onTap: () => NostrChatService.send(
                        app,
                        widget.peer,
                        stickerMessage(sticker.id),
                      ),
                      child: StickerImage(id: sticker.id, size: 72),
                    ),
                ],
              ),
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.emoji_emotions),
                tooltip: 'Stickers',
                onPressed: () => showStickerPicker(
                  context,
                  (id) => NostrChatService.send(
                    app,
                    widget.peer,
                    stickerMessage(id),
                  ),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _input,
                  decoration: const InputDecoration(
                    hintText: 'පණිවිඩය Message…',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              IconButton(
                icon: _sending
                    ? const CircularProgressIndicator()
                    : const Icon(Icons.send),
                onPressed: _sending
                    ? null
                    : () async {
                        final text = _input.text.trim();
                        if (text.isEmpty) return;
                        setState(() => _sending = true);
                        _input.clear();
                        await NostrChatService.send(app, widget.peer, text);
                        if (mounted) setState(() => _sending = false);
                      },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
