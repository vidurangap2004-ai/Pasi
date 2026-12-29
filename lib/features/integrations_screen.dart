import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ai_chain.dart' show orderByPriority;
import '../core/app_state.dart';
import '../core/l10n.dart';
import '../core/integrations.dart';
import '../core/logic.dart';
import 'generic_module.dart' show disposeControllersLater;

/// Settings → Integrations / ඒකාබද්ධතා.
/// Keyless public APIs work immediately. Key-based services use the user's
/// own free key, entered here and stored in Keystore-backed secure storage.
/// Nothing is hardcoded; the app falls back to local/manual mode smoothly.
class IntegrationsScreen extends ConsumerStatefulWidget {
  const IntegrationsScreen({super.key});
  @override
  ConsumerState<IntegrationsScreen> createState() => _State();
}

class _State extends ConsumerState<IntegrationsScreen> {
  final Map<String, bool> _busy = {};
  final Map<String, bool> _hasKey = {};
  final Map<String, Timer> _modelSaveTimers = {};
  late final TextEditingController _city;

  @override
  void initState() {
    super.initState();
    final app = ref.read(appStateProvider);
    _city = TextEditingController(
      text: app.settings['weather_city'] ?? 'Tokyo',
    );
    _refreshKeys();
  }

  @override
  void dispose() {
    for (final t in _modelSaveTimers.values) {
      t.cancel();
    }
    _city.dispose();
    super.dispose();
  }

  List<AiProvider> _orderedProviders(AppState app) => orderByPriority(
    AiProvider.values.map((p) => p.id).toList(),
    app.settings['ai_priority'],
  ).map(AiProvider.fromId).toList();

  Future<void> _moveProvider(AppState app, String id, int delta) async {
    final ids = _orderedProviders(app).map((p) => p.id).toList();
    final i = ids.indexOf(id);
    final j = i + delta;
    if (j < 0 || j >= ids.length) return;
    ids[i] = ids[j];
    ids[j] = id;
    await app.setSetting('ai_priority', ids.join(','));
    if (mounted) setState(() {});
  }

  Future<void> _refreshKeys() async {
    try {
      for (final p in AiProvider.values) {
        _hasKey[p.keyStorageKey] = await SecureKeys.has(p.keyStorageKey);
      }
      _hasKey['transport_api_key'] = await SecureKeys.has('transport_api_key');
      _hasKey['odpt_challenge_key'] = await SecureKeys.has(
        'odpt_challenge_key',
      );
    } catch (_) {
      // Secure storage unavailable: treat keys as absent, never crash.
    }
    if (mounted) setState(() {});
  }

  /// [id] keys the busy spinner; [statusId] (defaults to [id]) keys the
  /// persisted status chip, so per-provider tests can disable only their
  /// own button while sharing one status.
  Future<void> _run(
    String id,
    Future<String> Function() fn, {
    String? statusId,
  }) async {
    if (_busy[id] == true) return;
    final app = ref.read(appStateProvider);
    final status = statusId ?? id;
    if (mounted) setState(() => _busy[id] = true);
    try {
      final msg = await fn();
      await app.setSetting('integ_status_$status', 'connected');
      await app.setSetting(
        'integ_checked_$status',
        DateTime.now().toIso8601String(),
      );
      _snack(msg);
    } on IntegrationException catch (e) {
      await app.setSetting('integ_status_$status', 'error');
      _snack(e.message);
    } catch (e) {
      await app.setSetting('integ_status_$status', 'error');
      _snack('$e');
    } finally {
      if (mounted) setState(() => _busy[id] = false);
    }
  }

  Future<bool> _confirmDeleteKey(String label) async {
    final l = L10n(ref.read(appStateProvider).language);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.tr('යතුර මකන්නද?', 'Delete this key?', 'キーを削除しますか？')),
        content: Text(label),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l.t('delete')),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  void _snack(String m) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    }
  }

  Widget _statusChip(AppState app, String id, {bool keyless = false}) {
    final status = app.settings['integ_status_$id'];
    final (label, color) = switch (status) {
      'connected' => ('සම්බන්ධයි Connected', Colors.green),
      'error' => ('දෝෂය Error', Colors.red),
      _ =>
        keyless
            ? ('යතුරක් නැතුව වැඩ කරයි Keyless', Colors.blue)
            : ('සම්බන්ධ නැත Not connected', Colors.grey),
    };
    return Chip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      avatar: Icon(Icons.circle, size: 10, color: color),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _card({
    required String title,
    required String body,
    required Widget status,
    List<Widget> actions = const [],
    List<Widget> children = const [],
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                status,
              ],
            ),
            const SizedBox(height: 6),
            Text(body),
            ...children,
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _keyDialog(String storageKey, String label) async {
    final l = L10n(ref.read(appStateProvider).language);
    final ctrl = TextEditingController();
    String? errorText;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          void submit() {
            if (ctrl.text.trim().isEmpty) {
              setDialogState(() => errorText = l.t('required'));
              return;
            }
            Navigator.pop(ctx, true);
          }

          return AlertDialog(
            title: Text(label),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l.tr(
                      'ඔබේම යතුර මෙහි අලවන්න. එය Android Keystore ආරක්ෂිත '
                          'ගබඩාවේ සුරැකේ; නැවත පෙන්වන්නේ නැත. Chat එකේ යතුරු එවන්න එපා.',
                      'Paste your own key here. It is stored in Android '
                          'Keystore-backed secure storage and never shown again. '
                          'Never send keys in chat.',
                      '自分のキーをここに貼り付けてください。Android Keystore の'
                          '安全なストレージに保存され、再表示されません。チャットでキーを送らないでください。',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ctrl,
                    obscureText: true,
                    autocorrect: false,
                    autofocus: true,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => submit(),
                    onChanged: (_) {
                      if (errorText != null) {
                        setDialogState(() => errorText = null);
                      }
                    },
                    decoration: InputDecoration(
                      hintText: 'API key',
                      border: const OutlineInputBorder(),
                      errorText: errorText,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l.t('cancel')),
              ),
              FilledButton(
                onPressed: submit,
                child: Text(
                  l.tr('ආරක්ෂිතව සුරකින්න', 'Save securely', '安全に保存'),
                ),
              ),
            ],
          );
        },
      ),
    );
    final value = ctrl.text.trim();
    disposeControllersLater([ctrl]);
    if (ok == true && value.isNotEmpty) {
      try {
        await SecureKeys.set(storageKey, value);
        await _refreshKeys();
        _snack(l.t('saved'));
      } catch (e) {
        _snack('${l.t('error')}: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = ref.watch(appStateProvider);
    final l = app.l;
    return Scaffold(
      appBar: AppBar(title: Text(l.tr('ඒකාබද්ධතා', 'Integrations', '連携'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'යතුරක් නැති සේවා වහාම වැඩ කරයි. නොමිලේ AI/ප්‍රවාහන සේවා සඳහා '
            'ඔබේම නොමිලේ යතුරක් අවශ්‍යයි — එය ඇප් එක තුළම ආරක්ෂිතව ඇතුළත් කරන්න. '
            'යතුරක් නැතිව හෝ offline වූ විට ඇප් එක දේශීය (local) ආකාරයෙන් සුමටව වැඩ කරයි.',
          ),
          const SizedBox(height: 8),
          Text(
            'යතුරක් නැති සේවා / Keyless public APIs',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          _card(
            title: '🌤️ කාලගුණය Weather (Open-Meteo)',
            body:
                'Dashboard එකේ කාලගුණ කාඩ්පත. නගරය වෙනස් කරන්න. '
                'දත්ත: Open-Meteo (non-commercial).',
            status: _statusChip(app, 'weather', keyless: true),
            children: [
              const SizedBox(height: 8),
              TextField(
                controller: _city,
                decoration: const InputDecoration(
                  labelText: 'නගරය City (e.g. Tokyo, Osaka, Colombo)',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) {
                    app.setSetting('weather_city', v.trim());
                  }
                },
              ),
            ],
            actions: [
              FilledButton(
                onPressed: _busy['weather'] == true
                    ? null
                    : () => _run('weather', () async {
                        final city = _city.text.trim();
                        if (city.isEmpty) {
                          throw IntegrationException(
                            l.tr(
                              'නගරයක් ඇතුළත් කරන්න.',
                              'Enter a city.',
                              '都市を入力してください。',
                            ),
                          );
                        }
                        await app.setSetting('weather_city', city);
                        final w = await WeatherService.fetchForCity(city);
                        return '${w.city}: ${w.temperatureC}°C, '
                            '${w.conditionLabel(app.language)}';
                      }),
                child: const Text('පරීක්ෂා කරන්න Test'),
              ),
            ],
          ),
          _card(
            title: '漢 Kanji (KanjiAPI.dev) + වචන (Jisho)',
            body:
                'Japanese Study → Online tab එකේ kanji/වචන සෙවීම. '
                'Jisho endpoint එක public නමුත් undocumented; අසාර්ථක වුවහොත් '
                'ඇප් එකේ දේශීය දත්ත භාවිතා වේ.',
            status: _statusChip(app, 'study_online', keyless: true),
            actions: [
              FilledButton(
                onPressed: _busy['study_online'] == true
                    ? null
                    : () => _run('study_online', () async {
                        final k = await KanjiService.lookup('日');
                        return 'KanjiAPI OK: 日 = ${k.meanings.join(', ')}';
                      }),
                child: const Text('පරීක්ෂා කරන්න Test'),
              ),
            ],
          ),
          _card(
            title:
                '💱 මුදල් පරිවර්තනය Currency (ExchangeRate-API / Frankfurter)',
            body: 'Finance → Converter tab එකේ JPY ↔ LKR/USD. අනුපාත දිනය පෙන්වයි.',
            status: _statusChip(app, 'currency', keyless: true),
            actions: [
              FilledButton(
                onPressed: _busy['currency'] == true
                    ? null
                    : () => _run('currency', () async {
                        final r = await CurrencyService.fetchJpyRates();
                        return '¥1 = Rs ${r.rates['LKR']?.toStringAsFixed(3) ?? '—'} '
                            '(${r.source})';
                      }),
                child: const Text('පරීක්ෂා කරන්න Test'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'නොමිලේ AI / Free AI (ඔබේම යතුර)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          _card(
            title: '🤖 AI සහායකයන් AI Provider Hub',
            body:
                'Gemini, Groq, OpenRouter (නොමිලේ) සහ Pollinations/LLM7 '
                'MyLife OS තුළින්ම chat කළ හැක.\n'
                'වැදගත්: Gemini වැනි ගිණුමට email/password වලින් '
                'වෙනත් ඇප් එකක් තුළ login විය නොහැක (සපයන්නන් එය අවහිර කරයි). '
                'නිවැරදි ක්‍රමය: ඔබේම email ගිණුමෙන් නොමිලේ/ගෙවන API key එකක් '
                'සාදා මෙහි එක් වරක් අලවන්න — ඉන්පසු chat එක සම්පූර්ණයෙන්ම '
                'ඇප් එක තුළම සිදු වේ. යතුරු ආරක්ෂිත ගබඩාවේ පමණක් සුරැකේ; '
                'backup එකට ඇතුළත් නොවේ.\n'
                'Auto mode: ප්‍රමුඛතා පිළිවෙළට උත්සාහ කර සීමාව ඉවර වූ විට '
                'ස්වයංක්‍රීයව ඊළඟ එකට මාරු වේ. Manual mode: ඔබ තෝරන AI එක පමණි. '
                'පෞද්ගලික දත්ත ප්‍රශ්න උපාංගය තුළම පිළිතුරු ලබයි.',
            status: _statusChip(app, 'ai'),
            children: [
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'auto',
                    label: Text(
                      'Auto ස්වයංක්‍රීය',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment(
                    value: 'manual',
                    label: Text(
                      'Manual අතින්',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                selected: {
                  app.settings['ai_mode'] == 'manual' ? 'manual' : 'auto',
                },
                onSelectionChanged: (s) => app.setSetting('ai_mode', s.first),
              ),
              if (app.settings['ai_mode'] == 'manual')
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue:
                      {
                        ...AiProvider.values.map((p) => p.id),
                        'pollinations',
                        'llm7',
                      }.contains(app.settings['ai_manual_provider'])
                      ? app.settings['ai_manual_provider']
                      : 'gemini',
                  decoration: const InputDecoration(
                    labelText: 'භාවිතා කරන AI එක',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final p in AiProvider.values)
                      DropdownMenuItem(value: p.id, child: Text(p.label)),
                    const DropdownMenuItem(
                      value: 'pollinations',
                      child: Text('Pollinations (නොමිලේ)'),
                    ),
                    const DropdownMenuItem(
                      value: 'llm7',
                      child: Text('LLM7 (නොමිලේ)'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      app.setSetting('ai_manual_provider', v);
                    }
                  },
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'පෞද්ගලික සාරාංශය මගේ යතුරු AI එකට යවන්න (අවදානමක් ඇත)',
                ),
                subtitle: const Text(
                  'Default අක්‍රියයි. සක්‍රිය කළ විට කාර්ය/මුදල් සාරාංශයක් ඔබේම '
                  'යතුරු සපයන්නාට පමණක් යැවේ; Pollinations/LLM7 වෙත කිසිවිටෙක නැත.',
                ),
                value: app.settings['ai_send_context'] == 'true',
                onChanged: (v) => app.setSetting('ai_send_context', '$v'),
              ),
              for (final (index, provider) in _orderedProviders(app).indexed)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    '${index + 1}. ${provider.label}${_hasKey[provider.keyStorageKey] == true ? ' ✓' : ''}',
                  ),
                  subtitle: Text(aiProviderGuides[provider.id] ?? ''),
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('සක්‍රිය කරන්න Enable'),
                      value:
                          app.settings['ai_enabled_${provider.id}'] != 'false',
                      onChanged: (v) =>
                          app.setSetting('ai_enabled_${provider.id}', '$v'),
                    ),
                    TextFormField(
                      initialValue:
                          app.settings['ai_model_${provider.id}'] ??
                          provider.defaultModel,
                      decoration: const InputDecoration(
                        labelText: 'Model (වෙනස් කළ හැක)',
                        border: OutlineInputBorder(),
                      ),
                      onFieldSubmitted: (v) {
                        if (v.trim().isNotEmpty) {
                          app.setSetting('ai_model_${provider.id}', v.trim());
                        }
                      },
                      onChanged: (v) {
                        // Debounced save: persists even without pressing
                        // Enter, without a settings write per keystroke.
                        _modelSaveTimers[provider.id]?.cancel();
                        _modelSaveTimers[provider.id] = Timer(
                          const Duration(milliseconds: 800),
                          () {
                            if (v.trim().isNotEmpty) {
                              app.setSetting(
                                'ai_model_${provider.id}',
                                v.trim(),
                              );
                            }
                          },
                        );
                      },
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () => _keyDialog(
                            provider.keyStorageKey,
                            provider.label,
                          ),
                          child: Text(
                            _hasKey[provider.keyStorageKey] == true
                                ? 'යතුර වෙනස් කරන්න'
                                : 'යතුර ඇතුළත් කරන්න',
                          ),
                        ),
                        FilledButton(
                          onPressed: _busy['ai_${provider.id}'] == true
                              ? null
                              : () => _run('ai_${provider.id}', () async {
                                  final key = await SecureKeys.get(
                                    provider.keyStorageKey,
                                  );
                                  if (key == null || key.isEmpty) {
                                    throw IntegrationException(
                                      'මුලින් යතුර ඇතුළත් කරන්න',
                                    );
                                  }
                                  return AiService.testConnection(
                                    provider,
                                    key,
                                    app.settings['ai_model_${provider.id}'] ??
                                        provider.defaultModel,
                                    customBase: app.settings['ai_base_url'],
                                  );
                                }, statusId: 'ai'),
                          child: const Text('පරීක්ෂා කරන්න Test'),
                        ),
                        IconButton(
                          icon: const Icon(Icons.arrow_upward),
                          tooltip: 'ප්‍රමුඛතාව වැඩි කරන්න',
                          onPressed: index == 0
                              ? null
                              : () => _moveProvider(app, provider.id, -1),
                        ),
                        IconButton(
                          icon: const Icon(Icons.arrow_downward),
                          tooltip: 'ප්‍රමුඛතාව අඩු කරන්න',
                          onPressed: index == _orderedProviders(app).length - 1
                              ? null
                              : () => _moveProvider(app, provider.id, 1),
                        ),
                        if (_hasKey[provider.keyStorageKey] == true)
                          TextButton(
                            onPressed: () async {
                              if (!await _confirmDeleteKey(provider.label)) {
                                return;
                              }
                              await SecureKeys.delete(provider.keyStorageKey);
                              await _refreshKeys();
                              _snack(l.t('saved'));
                            },
                            child: Text(
                              l.tr('යතුර මකන්න', 'Delete key', 'キーを削除'),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Pollinations නොමිලේ AI (යතුරක් නැත)'),
                subtitle: const Text(
                  'සාමාන්‍ය ප්‍රශ්න පමණක් යැවේ; පෞද්ගලික දත්ත කිසිවිටෙක නැත.',
                ),
                value: app.settings['ai_pollinations_enabled'] != 'false',
                onChanged: (v) =>
                    app.setSetting('ai_pollinations_enabled', '$v'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('LLM7 නොමිලේ AI (යතුරක් නැත)'),
                subtitle: const Text('සාමාන්‍ය ප්‍රශ්න පමණක් යැවේ.'),
                value: app.settings['ai_llm7_enabled'] != 'false',
                onChanged: (v) => app.setSetting('ai_llm7_enabled', '$v'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'ප්‍රවාහනය / Transport (ODPT)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          _card(
            title: '🚆 ODPT සජීවී දුම්රිය තොරතුරු',
            body:
                'ODPT නොමිලේය, නමුත් developer ලියාපදිංචිය සහ consumer key එකක් '
                'අවශ්‍යයි (අනුමැතියට සාමාන්‍යයෙන් වැඩ කරන දින ~2ක්). '
                'ලියාපදිංචි වන්න: developer.odpt.org → අයදුම් කරන්න → ලැබෙන '
                'consumer key එක මෙහි ඇතුළත් කරන්න. යතුර නැතිව ඔබේම සුරකින ලද '
                'මාර්ග/ඉතිහාසය සාමාන්‍ය පරිදි වැඩ කරයි. යතුරක් නැති සජීවී දුම්රිය '
                'දත්ත නීත්‍යානුකූලව නොමැත; අපි scrape කරන්නේ නැත.\n'
                'Hosts: api-public.odpt.org = යතුරක් නැතිව Toei පමණි. '
                'api.odpt.org + consumer key = Tokyo Metro/Toei ආදිය. '
                'api-challenge.odpt.org + වෙනම challenge token = JR East ආදිය '
                '(challenge එකට වෙනම අයදුම් කරන්න).',
            status: _statusChip(app, 'transport'),
            actions: [
              OutlinedButton(
                onPressed: () =>
                    _keyDialog('transport_api_key', 'ODPT consumer key'),
                child: Text(
                  _hasKey['transport_api_key'] == true
                      ? 'යතුර වෙනස් කරන්න Change key'
                      : 'යතුර ඇතුළත් කරන්න Add key',
                ),
              ),
              FilledButton(
                onPressed: _busy['transport'] == true
                    ? null
                    : () => _run('transport', () async {
                        final key = await SecureKeys.get('transport_api_key');
                        if (key == null || key.isEmpty) {
                          throw IntegrationException(
                            'මුලින් ODPT යතුර ඇතුළත් කරන්න / Add ODPT key first',
                          );
                        }
                        final info = await OdptService.fetchTrainInfo(key);
                        return 'ODPT සම්බන්ධයි: තොරතුරු ${info.length} ක් ලැබුණි';
                      }),
                child: const Text('පරීක්ෂා කරන්න Test'),
              ),
              if (_hasKey['transport_api_key'] == true)
                TextButton(
                  onPressed: () async {
                    if (!await _confirmDeleteKey('ODPT consumer key')) {
                      return;
                    }
                    await SecureKeys.delete('transport_api_key');
                    await app.setSetting(
                      'integ_status_transport',
                      'not_connected',
                    );
                    await _refreshKeys();
                  },
                  child: const Text('යතුර මකන්න Remove'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'තවම සම්බන්ධ නැත / Not yet connected',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          _card(
            title: '✉️ Email · ❤️ Health Connect · 🏦 Bank · ☁️ Cloud sync',
            body:
                'මේවාට ඔබේ ගිණුමේ OAuth අවසරය/විශේෂ setup එකක් අවශ්‍ය බැවින් '
                'v0.1 හි සක්‍රිය නැත. එතෙක්: email templates සහ reply reminders, '
                'අතින් සටහන් කරන wellness වාර්තා, අතින් finance වාර්තා සහ '
                'JSON backup/restore සාමාන්‍ය පරිදි වැඩ කරයි. Banking passwords '
                'කිසිවිටෙක ඉල්ලන්නේ නැත.',
            status: _statusChip(app, 'other'),
          ),
          const SizedBox(height: 8),
          const Text(
            'Attribution: Weather by Open-Meteo.com · Kanji data by KanjiAPI.dev · '
            'Word data by Jisho.org · Rates by ExchangeRate-API / Frankfurter (ECB) · '
            'Transport by ODPT (when connected).',
            style: TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// Dashboard weather card with cache + offline fallback.
class WeatherCard extends ConsumerStatefulWidget {
  const WeatherCard({super.key});
  @override
  ConsumerState<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends ConsumerState<WeatherCard> {
  WeatherNow? _weather;
  String? _error;
  bool _loading = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final app = ref.read(appStateProvider);
    final rawCity = (app.settings['weather_city'] ?? '').trim();
    final city = rawCity.isEmpty ? 'Tokyo' : rawCity;
    if (mounted && _weather != null) {
      setState(() => _loading = true);
    }
    // Show cached value immediately (smooth), then refresh.
    final cached = app.settings['weather_cache'];
    if (cached != null) {
      final parts = cached.split('|');
      if (parts.length == 5) {
        _weather = WeatherNow(
          city: parts[0],
          temperatureC: double.tryParse(parts[1]) ?? 0,
          weatherCode: int.tryParse(parts[2]) ?? -1,
          rainChancePercent: int.tryParse(parts[3]),
          observedAt: parts[4],
        );
        _loading = false;
      }
    }
    if (app.settings['data_saver'] == 'true' && _weather != null) {
      // Data saver: show cache only, no auto network load.
      _loading = false;
      if (mounted) setState(() {});
      return;
    }
    try {
      final w = await WeatherService.fetchForCity(city);
      await app.setSetting(
        'weather_cache',
        '${w.city}|${w.temperatureC}|${w.weatherCode}|${w.rainChancePercent ?? ''}|${w.observedAt}',
        notify: false,
      );
      if (mounted && generation == _generation) {
        setState(() {
          _weather = w;
          _error = null;
          _loading = false;
        });
      }
    } on IntegrationException catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = '$e';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Reload when the configured city changes elsewhere (Settings), instead
    // of showing the previous city's weather until a manual refresh.
    ref.listen(appStateProvider.select((a) => a.settings['weather_city']), (
      previous,
      next,
    ) {
      if (previous != next) _load();
    });
    final app = ref.watch(appStateProvider);
    final w = _weather;
    final body = _loading
        ? 'පූරණය වෙමින්… Loading…'
        : w == null
        ? 'කාලගුණය ලබාගත නොහැක (offline විය හැක). ${_error ?? ''}'
        : '${w.temperatureC.toStringAsFixed(1)}°C · '
              '${w.conditionLabel(app.language)}'
              '${w.rainChancePercent == null ? '' : ' · වැසි සම්භාවිතාව ${w.rainChancePercent}%'}'
              '\nඅවසන් යාවත්කාලීනය: ${w.observedAt.replaceAll('T', ' ')} · Open-Meteo';
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: ListTile(
        leading: const Icon(Icons.wb_sunny),
        title: Text(
          'කාලගුණය Weather · ${w?.city ?? app.settings['weather_city'] ?? 'Tokyo'}',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(body),
        trailing: IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: app.l.t('retry'),
          onPressed: _loading ? null : _load,
        ),
      ),
    );
  }
}

/// Finance currency converter (JPY ↔ LKR/USD) with manual fallback.
class CurrencyConverter extends StatefulWidget {
  const CurrencyConverter({super.key});
  @override
  State<CurrencyConverter> createState() => _CurrencyState();
}

class _CurrencyState extends State<CurrencyConverter> {
  final _amount = TextEditingController(text: '10000');
  final _manualRate = TextEditingController();
  String _from = 'JPY';
  String _to = 'LKR';
  CurrencyRates? _rates;
  String? _error;
  bool _loading = false;

  @override
  void dispose() {
    _amount.dispose();
    _manualRate.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final r = await CurrencyService.fetchJpyRates();
      if (mounted) setState(() => _rates = r);
    } on IntegrationException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  @override
  Widget build(BuildContext context) {
    final parsedAmount = double.tryParse(_amount.text.trim());
    final amountValid = parsedAmount != null && parsedAmount >= 0;
    final amount = amountValid ? parsedAmount : 0.0;
    double? result = amountValid ? _rates?.convert(amount, _from, _to) : null;
    final manual = double.tryParse(_manualRate.text);
    if (result == null && manual != null && manual > 0) {
      result = amount * manual;
    }
    Widget dropdown(String value, ValueChanged<String?> onChanged) =>
        DropdownButton<String>(
          value: value,
          items: const [
            'JPY',
            'LKR',
            'USD',
            'EUR',
          ].map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
          onChanged: onChanged,
        );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'මුදල් පරිවර්තනය Currency converter',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'ප්‍රමාණය Amount',
            border: const OutlineInputBorder(),
            errorText: _amount.text.trim().isEmpty || amountValid
                ? null
                : '0 හෝ ඊට වැඩි අගයක් / Enter a number ≥ 0',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            dropdown(_from, (v) => setState(() => _from = v ?? 'JPY')),
            IconButton(
              icon: const Icon(Icons.swap_horiz),
              onPressed: () => setState(() {
                final t = _from;
                _from = _to;
                _to = t;
              }),
            ),
            dropdown(_to, (v) => setState(() => _to = v ?? 'LKR')),
            FilledButton.icon(
              icon: const Icon(Icons.refresh),
              label: const Text('අනුපාත ගන්න'),
              onPressed: _loading ? null : _fetch,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          Text(
            'අනුපාත ලබාගත නොහැක: $_error\nපහත අතින් අනුපාතය ඇතුළත් කරන්න.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (result != null)
          Text(
            '${formatMoney(amount, _from)} ≈ ${formatMoney(result, _to)}',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        if (_rates != null)
          Text('අනුපාත දිනය: ${_rates!.dateLabel} · ${_rates!.source}'),
        const Divider(height: 32),
        TextField(
          controller: _manualRate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'අතින් අනුපාතය Manual rate (1 $_from = ? $_to)',
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }
}

/// Online kanji/word lookup for Japanese Study, with local fallback note.
class OnlineLookup extends StatefulWidget {
  const OnlineLookup({super.key});
  @override
  State<OnlineLookup> createState() => _OnlineLookupState();
}

class _OnlineLookupState extends State<OnlineLookup> {
  final _query = TextEditingController();
  String? _result;
  String? _error;
  bool _loading = false;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty) {
      setState(
        () => _error =
            'Kanji අකුරක් හෝ වචනයක් ඇතුළත් කරන්න. '
            'Enter a kanji or word.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _result = null;
    });
    final buf = StringBuffer();
    try {
      if (q.runes.length == 1) {
        final k = await KanjiService.lookup(q);
        buf.writeln('${k.kanji} — ${k.meanings.join(', ')}');
        buf.writeln('On: ${k.onReadings.join('、')}');
        buf.writeln('Kun: ${k.kunReadings.join('、')}');
        buf.writeln(
          'Strokes: ${k.strokeCount ?? '—'} · JLPT: ${k.jlpt == null ? '—' : 'N${k.jlpt}'} · Grade: ${k.grade ?? '—'}',
        );
        buf.writeln('(KanjiAPI.dev)');
      }
    } on IntegrationException catch (e) {
      buf.writeln('KanjiAPI: ${e.message}');
    }
    try {
      final entries = await JishoService.search(q);
      if (entries.isEmpty) {
        buf.writeln('Jisho: ප්‍රතිඵල නැත.');
      }
      for (final e in entries.take(5)) {
        buf.writeln(
          '• ${e.word} (${e.reading}) ${e.jlpt.join(' ')} — ${e.definitions.join('; ')}',
        );
      }
      buf.writeln('(Jisho.org — undocumented public endpoint)');
    } on IntegrationException catch (e) {
      buf.writeln('Jisho: ${e.message}');
    }
    if (mounted) {
      setState(() {
        _result = buf.toString().trim();
        _loading = false;
        if (_result!.isEmpty) {
          _error = 'Online සෙවීම අසාර්ථකයි. Vocab/Kanji tabs වල දේශීය දත්ත භාවිතා කරන්න.';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Online සෙවීම / Online lookup',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const Text(
          'Kanji අකුරක් (උදා: 水) හෝ වචනයක් ඇතුළත් කරන්න. Internet අවශ්‍යයි; '
          'නැති විට අනෙකුත් tabs වල දේශීය starter දත්ත වැඩ කරයි.',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _query,
                decoration: const InputDecoration(
                  hintText: '水 / みず / water',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _search(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              icon: const Icon(Icons.search),
              label: const Text('සොයන්න'),
              onPressed: _loading ? null : _search,
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (_result != null) SelectableText(_result!),
      ],
    );
  }
}
