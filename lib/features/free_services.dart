import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/l10n.dart';

class FreeService {
  const FreeService(
    this.name,
    this.what,
    this.key,
    this.limits,
    this.attribution,
    this.privacy,
    this.testUrl,
  );
  final String name;
  final String what;
  final String key;
  final String limits;
  final String attribution;
  final String privacy;
  final String? testUrl;
}

const freeServices = <FreeService>[
  FreeService(
    'Open-Meteo',
    'කාලගුණය Weather + geocoding',
    'යතුරක් නැත No key',
    'Non-commercial free; ~10k calls/day',
    'Data: Open-Meteo (CC BY 4.0)',
    'City name/coordinates only when you refresh weather',
    'https://api.open-meteo.com/v1/forecast?latitude=35.68&longitude=139.69&current=temperature_2m',
  ),
  FreeService(
    'OpenStreetMap / Overpass / Nominatim',
    'සිතියම Map, nearby stations, place search',
    'යතුරක් නැත No key',
    'Tile policy: no bulk download; Nominatim ≤1 req/s',
    '© OpenStreetMap contributors (ODbL)',
    'Location sent only for nearby/search you trigger',
    'https://nominatim.openstreetmap.org/status.php',
  ),
  FreeService(
    'ODPT public (Japan transport)',
    'සජීවී දුම්රිය Live trains (Toei keyless)',
    'Toei: no key; more operators: free key/token',
    'Free registration; approval ~2 business days',
    'Data: ODPT / operators',
    'No personal data sent',
    'https://api-public.odpt.org/api/v4/odpt:TrainInformation',
  ),
  FreeService(
    'KanjiAPI.dev',
    'Kanji විස්තර Kanji detail',
    'යතුරක් නැත No key',
    'Free public API',
    'KANJIDIC2 / EDRDG (CC BY-SA)',
    'Kanji character only',
    'https://kanjiapi.dev/v1/kanji/%E6%97%A5',
  ),
  FreeService(
    'Jisho',
    'වචන සෙවීම Word search (undocumented endpoint)',
    'යතුරක් නැත No key',
    'Best-effort; user-initiated only',
    'Jisho.org / JMdict (CC BY-SA)',
    'Search word only',
    'https://jisho.org/api/v1/search/words?keyword=%E6%B0%B4',
  ),
  FreeService(
    'JMdict (jmdict-simplified)',
    'Offline ශබ්දකෝෂය Dictionary pack ~22k/~219k',
    'යතුරක් නැත No key',
    'Download once; stored on device',
    'JMdict / EDRDG (CC BY-SA 4.0)',
    'Download only; searches stay on device',
    'https://api.github.com/repos/scriptin/jmdict-simplified/releases/latest',
  ),
  FreeService(
    'KanjiVG',
    'අකුරු ලිවීම Stroke order',
    'යතුරක් නැත No key',
    'Free; cached on device',
    'KanjiVG (CC BY-SA 3.0)',
    'Character only when fetching online',
    'https://raw.githubusercontent.com/KanjiVG/kanjivg/master/kanji/065e5.svg',
  ),
  FreeService(
    'Tatoeba',
    'උදාහරණ වාක්‍ය Example sentences',
    'යතුරක් නැත No key',
    'Free API',
    'Tatoeba contributors (CC BY 2.0 FR)',
    'Search word only',
    'https://api.tatoeba.org/v1/sentences?lang=jpn&q=%E6%B0%B4&sort=relevance&limit=1',
  ),
  FreeService(
    'ExchangeRate-API / Frankfurter',
    'මුදල් පරිවර්තනය JPY↔LKR/USD',
    'යතුරක් නැත No key',
    'Free keyless endpoints',
    'ExchangeRate-API; Frankfurter/ECB',
    'No personal data',
    'https://open.er-api.com/v6/latest/JPY',
  ),
  FreeService(
    'Pollinations (AI)',
    'නොමිලේ AI chat (keyless)',
    'යතුරක් නැත No key',
    '~1 req/45s, 100/day/IP, best-effort',
    'Pollinations.ai',
    'Only your typed question; never personal DB data',
    null,
  ),
  FreeService(
    'LLM7 (AI)',
    'නොමිලේ AI chat (keyless)',
    'යතුරක් නැත No key',
    'Unpublished limits; may 429',
    'LLM7.io',
    'Only your typed question; never personal DB data',
    null,
  ),
  FreeService(
    'Gemini / Groq / OpenRouter :free (AI)',
    'ඔබේම නොමිලේ යතුරෙන් AI',
    'ඔබේ නොමිලේ යතුර Your free key',
    'Free-tier quotas; Gemini free content may improve Google products',
    'Google / Groq / OpenRouter',
    'Question (+ optional context only if you enable it)',
    null,
  ),
  FreeService(
    'Nostr relays',
    'MyLife Chat (encrypted DMs, no account)',
    'යතුරක් නැත No key/account',
    'Public relays; best-effort delivery',
    'Nostr protocol (NIP-17/44/59)',
    'Relays cannot read encrypted messages',
    null,
  ),
  FreeService(
    'Telegram Bot API',
    'මතක් කිරීම් Telegram එකට Alerts',
    'ඔබේ නොමිලේ bot token',
    'Free',
    'Telegram',
    'Only alerts you configure',
    'https://api.telegram.org/',
  ),
];

class FreeServicesScreen extends ConsumerStatefulWidget {
  const FreeServicesScreen({super.key});
  @override
  ConsumerState<FreeServicesScreen> createState() => _FreeServicesState();
}

class _FreeServicesState extends ConsumerState<FreeServicesScreen> {
  final _status = <String, String>{};
  final _testing = <String>{};

  Future<void> _test(FreeService s) async {
    final l = L10n(ref.read(appStateProvider).language);
    if (s.testUrl == null) {
      setState(
        () => _status[s.name] = l.tr(
          'ඇප් එක තුළින් පරීක්ෂා කරන්න',
          'Test it inside the app',
          'アプリ内でテストしてください',
        ),
      );
      return;
    }
    if (_testing.contains(s.name)) return;
    setState(() {
      _testing.add(s.name);
      _status[s.name] = l.tr('පරීක්ෂා කරමින්…', 'Testing…', 'テスト中…');
    });
    try {
      final resp = await http
          .get(
            Uri.parse(s.testUrl!),
            headers: {'User-Agent': 'MyLifeOS/0.1 (com.viduranga.mylifeos)'},
          )
          .timeout(const Duration(seconds: 15));
      if (mounted) {
        setState(
          () =>
              _status[s.name] = resp.statusCode >= 200 && resp.statusCode < 400
              ? '✅ ${l.tr('වැඩ කරයි', 'Works', '動作中')} (${resp.statusCode})'
              : '⚠️ ${resp.statusCode}',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => _status[s.name] =
              '❌ ${l.tr('ජාල දෝෂය', 'Network error', 'ネットワークエラー')}',
        );
      }
    } finally {
      _testing.remove(s.name);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n(ref.watch(appStateProvider.select((a) => a.language)));
    return Scaffold(
      appBar: AppBar(
        title: Text(l.tr('නොමිලේ සේවා', 'Free Services', '無料サービス')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'MyLife OS හි සියලු සේවා නොමිලේය — ගෙවන සේවා කිසිවක් නැත. '
                'All services are free; no paid services anywhere.',
              ),
            ),
          ),
          for (final s in freeServices)
            Card(
              child: ListTile(
                title: Text(s.name),
                subtitle: Text(
                  '${s.what}\n🔑 ${s.key}\n⏱ ${s.limits}\n'
                  '© ${s.attribution}\n🔒 ${s.privacy}'
                  '${_status[s.name] != null ? '\n${_status[s.name]}' : ''}',
                ),
                trailing: IconButton(
                  icon: const Icon(Icons.network_check),
                  tooltip: l.t('test'),
                  onPressed: _testing.contains(s.name) ? null : () => _test(s),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
