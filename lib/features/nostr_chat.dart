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
import 'generic_module.dart' show confirmDialog, disposeControllersLater;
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
  static Future<bool>? _connecting;

  static String get npub => keyPair == null
      ? ''
      : _nostr.nips.nip19.encodePublicKeyToNpub(keyPair!.public);

  static Future<NostrKeyPairs?> loadIdentity() async {
    try {
      final priv = await SecureKeys.get('nostr_private_key');
      if (priv == null || priv.isEmpty) return null;
      keyPair = NostrKeyPairs(private: priv);
      return keyPair;
    } catch (_) {
      keyPair = null;
      return null;
    }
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

  static String exportNsec() => keyPair == null
      ? ''
      : _nostr.nips.nip19.encodePrivateKeyToNsec(keyPair!.private);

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

  static Future<bool> connect(AppState app) {
    // Concurrent callers (init + reconnect tap + send) used to open
    // parallel relay connections and duplicate subscriptions.
    return _connecting ??= _connect(app).whenComplete(() {
      _connecting = null;
    });
  }

  static Future<bool> _connect(AppState app) async {
    try {
      if (keyPair == null) await loadIdentity();
      if (keyPair == null) return false;
      final signer = NostrLocalKeySigner(keyPair!);
      final result = await _nostr
          .connect(relays(app), signer: signer)
          .timeout(const Duration(seconds: 15));
      connected = result.isSuccess;
      if (connected) _subscribe(app);
      return connected;
    } catch (_) {
      connected = false;
      return false;
    }
  }

  static void _subscribe(AppState app) {
    final kp = keyPair;
    if (kp == null) return;
    _sub?.cancel();
    final result = _nostr.subscribe(
      NostrFilter(kinds: const [1059], p: [kp.public], limit: 100),
    );
    result.fold((stream) {
      _sub = stream.stream.listen((event) => _onGiftWrap(app, event));
    }, (_) {});
  }

  static Future<void> _onGiftWrap(AppState app, NostrEvent event) async {
    try {
      final kp = keyPair;
      if (kp == null) return;
      final nip17 = NostrNip17(signer: NostrLocalKeySigner(kp));
      final rumor = await nip17.unwrapMessage(event);
      final sender = rumor.pubkey;
      final mine = sender == kp.public;
      final peer = mine
          ? ((rumor.tags ?? const <List<String>>[])
                    .where((t) => t.isNotEmpty && t[0] == 'p')
                    .map((t) => t.length > 1 ? t[1] : '')
                    .firstOrNull ??
                sender)
          : sender;
      if (app.db == null) return;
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
    if (app.db == null || text.trim().isEmpty) return false;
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
      try {
        final wrap = await nip17
            .wrapMessage(rumor, recipient)
            .timeout(const Duration(seconds: 10));
        final result = await _nostr
            .publish(wrap)
            .timeout(const Duration(seconds: 15));
        if (result.isSuccess && recipient == peerPubkey) ok = true;
      } catch (_) {
        // Recorded below as failed; user can retry.
      }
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
    if (keyPair == null || name.trim().isEmpty) return false;
    if (!connected) await connect(app);
    if (!connected) return false;
    try {
      final kp = keyPair;
      if (kp == null) return false;
      final signer = NostrLocalKeySigner(kp);
      final event = await signer.sign(
        NostrEvent(
          content: jsonEncode({'name': name, 'display_name': name}),
          createdAt: DateTime.now(),
          id: null,
          kind: 0,
          pubkey: kp.public,
          sig: null,
          tags: const [],
        ),
      );
      final result = await _nostr
          .publish(event)
          .timeout(const Duration(seconds: 15));
      return result.isSuccess;
    } catch (_) {
      return false;
    }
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
  Future<Map<String, List<Map<String, Object?>>>>? _future;
  int? _futureRevision;
  Map<String, List<Map<String, Object?>>>? _lastData;

  static String _short(String v, int n) =>
      v.length <= n ? v : v.substring(0, n);
  static String? _peerOf(Map<String, Object?> c) {
    try {
      final extra = jsonDecode('${c['extra'] ?? '{}'}');
      if (extra is Map) {
        final peer = '${extra['pubkey'] ?? ''}';
        if (peer.length >= 12) return peer;
      }
    } catch (_) {}
    return null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final app = ref.read(appStateProvider);
      try {
        await NostrChatService.loadIdentity().timeout(
          const Duration(seconds: 10),
        );
        if (NostrChatService.keyPair != null) {
          await NostrChatService.connect(app);
        }
      } catch (_) {
        // Fall through to identity/setup UI instead of spinning forever.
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
              try {
                await NostrChatService.generateIdentity();
                await NostrChatService.connect(app);
              } catch (_) {}
              if (mounted) setState(() {});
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
    if (app.db == null) return Center(child: Text(app.l.t('noData')));
    if (_future == null || _futureRevision != app.revision) {
      _futureRevision = app.revision;
      _future = () async {
        final lists = await Future.wait([
          app.db!.list('communication_items'),
          app.db!.list('chat_messages', orderBy: 'id ASC'),
        ]);
        return {'contacts': lists[0], 'messages': lists[1]};
      }();
    }
    return FutureBuilder<Map<String, List<Map<String, Object?>>>>(
      future: _future,
      initialData: _lastData,
      builder: (context, snap) {
        if (snap.hasData) _lastData = snap.data;
        if (!snap.hasData && !snap.hasError) {
          return const Center(child: CircularProgressIndicator());
        }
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
                            if (mounted) setState(() {});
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
                  title: Text(_short(peer, 16)),
                  subtitle: const Text('පිළිගැනීමට tap කරන්න'),
                  onTap: () => setState(() {
                    _openPeer = peer;
                    _openName = _short(peer, 12);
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
                  final peer = _peerOf(c);
                  if (peer == null) return const SizedBox.shrink();
                  final title = '${c['title'] ?? ''}'.trim();
                  final unread = messages
                      .where(
                        (m) => m['title'] == peer && m['status'] == 'unread',
                      )
                      .length;
                  return ListTile(
                    leading: CircleAvatar(
                      child: Text(title.isEmpty ? '?' : title.characters.first),
                    ),
                    title: Text(title.isEmpty ? _short(peer, 12) : title),
                    subtitle: Text(_short(peer, 16)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (unread > 0) Badge(label: Text('$unread')),
                        PopupMenuButton<String>(
                          onSelected: (action) async {
                            if (action == 'delete') {
                              await _deleteContact(app, c);
                            } else if (action == 'block') {
                              await _blockContact(app, peer, title);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'block',
                              child: Text(
                                app.l.tr('Block කරන්න', 'Block', 'ブロック'),
                              ),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(app.l.t('delete')),
                            ),
                          ],
                        ),
                      ],
                    ),
                    onTap: () => setState(() {
                      _openPeer = peer;
                      _openName = '${c['title']}';
                    }),
                    onLongPress: () => _blockContact(app, peer, title),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  Future<void> _blockContact(AppState app, String peer, String title) async {
    if (await confirmDialog(
      context,
      app.l.tr('Block කරන්නද?', 'Block?', 'ブロックしますか？'),
      title,
    )) {
      final blocked =
          (app.settings['nostr_blocked'] ?? '')
              .split(',')
              .where((e) => e.isNotEmpty)
              .toSet()
            ..add(peer);
      await app.setSetting('nostr_blocked', blocked.join(','));
    }
  }

  Future<void> _deleteContact(
    AppState app,
    Map<String, Object?> contact,
  ) async {
    if (app.db == null || contact['id'] is! num) return;
    final ok = await confirmDialog(
      context,
      app.l.t('delete'),
      app.l.tr(
        '"${contact['title'] ?? ''}" සම්බන්ධතාව මකන්නද? (පණිවිඩ ඉතිරි වේ)',
        'Delete contact "${contact['title'] ?? ''}"? (Messages are kept)',
        '連絡先を削除しますか？（メッセージは残ります）',
      ),
    );
    if (!ok) return;
    try {
      await app.db!.delete(
        'communication_items',
        (contact['id'] as num).toInt(),
      );
      app.bump();
    } catch (_) {}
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
            child: Text(ref.read(appStateProvider).l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    final input = ctrl.text.trim();
    disposeControllersLater([ctrl]);
    if (ok != true || input.isEmpty) return;
    try {
      await NostrChatService.importIdentity(input);
      await NostrChatService.connect(app);
      if (mounted) setState(() {});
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
            child: Text(ref.read(appStateProvider).l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(ref.read(appStateProvider).l.t('save')),
          ),
        ],
      ),
    );
    final name = ctrl.text.trim();
    disposeControllersLater([ctrl]);
    if (ok != true || name.isEmpty) return;
    await app.setSetting('nostr_name', name);
    final published = await NostrChatService.publishProfile(app, name);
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
            child: Text(ref.read(appStateProvider).l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('සුරකා reconnect'),
          ),
        ],
      ),
    );
    final rawRelays = ctrl.text;
    disposeControllersLater([ctrl]);
    if (ok != true) return;
    final relays = rawRelays
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.startsWith('wss://') && e.length > 6)
        .toSet()
        .join(',');
    if (relays.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              app.l.tr(
                'wss:// relay ලිපිනයක් දාන්න.',
                'Enter at least one wss:// relay.',
                'wss:// リレーを1つ以上入力してください。',
              ),
            ),
          ),
        );
      }
      return;
    }
    await app.setSetting('nostr_relays', relays);
    await NostrChatService.connect(app);
    if (mounted) setState(() {});
  }

  Future<void> _addContact(AppState app) async {
    final npubCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('සම්බන්ධතාව Add contact'),
        content: SingleChildScrollView(
          child: Column(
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
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ref.read(appStateProvider).l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('එකතු කරන්න'),
          ),
        ],
      ),
    );
    final npubInput = npubCtrl.text.trim();
    final nickname = nameCtrl.text.trim();
    disposeControllersLater([npubCtrl, nameCtrl]);
    if (ok != true || npubInput.isEmpty || app.db == null) return;
    try {
      final pubkey = NostrChatService.pubkeyFromNpub(npubInput).toLowerCase();
      final isHex64 = RegExp(r'^[0-9a-f]{64}$').hasMatch(pubkey);
      if (!isHex64) {
        throw const FormatException('invalid pubkey');
      }
      if (pubkey == NostrChatService.keyPair?.public) {
        throw const FormatException('own pubkey');
      }
      final existing = await app.db!.list('communication_items');
      final duplicate = existing.any(
        (c) => c['category'] == 'NostrContact' && _peerOf(c) == pubkey,
      );
      if (duplicate) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                app.l.tr(
                  'මෙම සම්බන්ධතාව දැනටමත් ඇත.',
                  'This contact already exists.',
                  'この連絡先は既に存在します。',
                ),
              ),
            ),
          );
        }
        return;
      }
      await app.db!.insert('communication_items', {
        'title': nickname.isEmpty ? _short(pubkey, 12) : nickname,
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
  Future<List<Map<String, Object?>>>? _future;
  int? _futureRevision;
  List<Map<String, Object?>>? _lastData;
  final Set<int> _markedRead = {};
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  bool _sending = false;

  Future<void> _sendText(AppState app, String text) async {
    if (_sending || text.trim().isEmpty) return;
    setState(() => _sending = true);
    try {
      await NostrChatService.send(app, widget.peer, text);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              app.l.tr(
                'යවන්න බැරි වුණා. නැවත උත්සාහ කරන්න.',
                'Could not send. Please try again.',
                '送信できませんでした。もう一度お試しください。',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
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
          subtitle: const Text('NIP-17 encrypted · relays කියවිය නොහැක'),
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
                      .where(
                        (m) =>
                            m['title'] == widget.peer &&
                            '${m['extra']}'.contains('nostr'),
                      )
                      .toList();
                  // Mark read once per message, after this frame — never
                  // write to the DB inside build on every rebuild.
                  final toMark = msgs
                      .where(
                        (m) =>
                            (m['status'] == 'unread' ||
                                m['status'] == 'request') &&
                            m['id'] is num &&
                            !_markedRead.contains((m['id'] as num).toInt()),
                      )
                      .toList();
                  if (toMark.isNotEmpty) {
                    for (final m in toMark) {
                      _markedRead.add((m['id'] as num).toInt());
                    }
                    WidgetsBinding.instance.addPostFrameCallback((_) async {
                      for (final m in toMark) {
                        try {
                          await app.db?.update(
                            'chat_messages',
                            (m['id'] as num).toInt(),
                            {'status': 'read'},
                          );
                        } catch (_) {}
                      }
                    });
                  }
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
                      onTap: () => _sendText(app, stickerMessage(sticker.id)),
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
                  (id) => _sendText(app, stickerMessage(id)),
                ),
              ),
              Expanded(
                child: TextField(
                  controller: _input,
                  decoration: InputDecoration(
                    hintText: app.l.tr('පණිවිඩය…', 'Message…', 'メッセージ…'),
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) async {
                    final text = _input.text.trim();
                    if (text.isEmpty || _sending) return;
                    _input.clear();
                    await _sendText(app, text);
                  },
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
                        _input.clear();
                        await _sendText(app, text);
                      },
              ),
            ],
          ),
        ),
      ],
    );
  }
}
