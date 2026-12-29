import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/ai_chain.dart';
import 'package:mylife_os/core/integrations.dart';
import 'package:mylife_os/core/sinhala_ai.dart';

void main() {
  group('v1.3 Sinhala / Singlish detection', () {
    test('Singlish is detected, plain English is not', () {
      expect(isSinglish('mata udaw karanna puluwanda?'), isTrue);
      expect(isSinglish('kohomada'), isTrue);
      expect(isSinglish('ada weda monawada'), isTrue);
      expect(isSinglish('mama gedara yanawa'), isTrue);
      expect(isSinglish('How much did I spend this month?'), isFalse);
      expect(isSinglish('Please add an expense of 500'), isFalse);
      expect(
        isSinglish('මේ මාසේ වියදම කීයද?'),
        isFalse,
      ); // script, not Singlish
      expect(isSinglish(''), isFalse);
    });

    test('Singlish gets a Sinhala reply even with English app UI', () {
      expect(wantsSinhalaReply('mata udaw karanna puluwanda', 'en'), isTrue);
      expect(replyLanguageFor('kohomada', 'en'), 'si');
      expect(replyLanguageFor('වියදම කීයද?', 'en'), 'si');
      expect(replyLanguageFor('hello there', 'en'), 'en');
      expect(replyLanguageFor('こんにちは', 'ja'), 'ja');
    });

    test('mostly-English with a Sinhala word does not count as Sinhala', () {
      expect(
        isMostlySinhala('Your balance is fine, ශේෂය is good this month.'),
        isFalse,
      );
      expect(isMostlySinhala('හරි, මම ඒක බලන්නම්.'), isTrue);
      expect(isMostlySinhala('水（みず, mizu）= වතුර. තව වචනයක් ඕනේද?'), isTrue);
    });

    test('Singlish intents reach on-device answers', () {
      expect(detectSiIntent('kohomada'), SiIntent.greeting);
      expect(detectSiIntent('sthuthi'), SiIntent.thanks);
      expect(detectSiIntent('me mase wiyadam kiyada'), SiIntent.money);
      expect(detectSiIntent('ada weda monawada'), SiIntent.tasks);
      expect(detectSiIntent('dan welawa kiyada'), SiIntent.dateTime);
      // Not a greeting: a how-to question that ends in kohomada.
      expect(detectSiIntent('alarm eka danne kohomada'), SiIntent.howTo);
    });

    test('translation questions in Singlish and capitalised English', () {
      expect(
        isTranslationQuestion('wathura japan walin kiyanne kohomada'),
        isTrue,
      );
      expect(translationPhrase('How do you say water in Japanese'), 'water');
      expect(
        translationPhrase('wathura japan walin kiyanne kohomada'),
        'wathura',
      );
    });
  });

  group('v1.3 system prompt', () {
    test('Sinhala prompt: spoken Sinhala, Singlish, clarify, identity', () {
      final p = aiSystemPromptFor('si');
      expect(p, contains('සිංහල අකුරින්'));
      expect(p, contains('English වලින් උත්තර දෙන්න එපා'));
      expect(p, contains('කතා කරන සරල'));
      expect(p, contains('Singlish'));
      expect(p, contains('කෙටි ප්‍රශ්නයක් එකක්'));
      expect(p, contains('Mira'));
      expect(p, contains('Muse නෙවෙයි'));
      expect(p, contains('hiragana + romaji'));
    });

    test('English and Japanese prompts also fix identity', () {
      expect(aiSystemPromptFor('en'), contains('You are Mira'));
      expect(aiSystemPromptFor('en'), contains('not'));
      expect(aiSystemPromptFor('en'), contains('Muse'));
      expect(aiSystemPromptFor('ja'), contains('ミラ'));
      expect(aiSystemPromptFor('ja'), contains('Muse'));
    });

    test('ensureSinhalaReply converts the draft, keeps facts', () async {
      final prompts = <String>[];
      final out = await ensureSinhalaReply(
        (msg) async {
          prompts.add(msg);
          return prompts.length == 1
              ? 'You spent 50000 yen.'
              : 'ඔබ වියදම් කරලා තියෙන්නේ ¥50,000 ක්.';
        },
        'වියදම කීයද?',
        requireSinhala: true,
      );
      expect(isMostlySinhala(out), isTrue);
      expect(prompts.last, contains('50000')); // draft handed over
      expect(prompts.last, contains('අලුත් තොරතුරු එකතු කරන්න එපා'));
    });
  });

  group('v1.3 provider ordering, labels, timeouts', () {
    test('canonical specs: own key first, sane timeouts', () {
      expect(aiProviderSpecs.map((s) => s.id).toList(), [
        'own_gemini',
        'own_groq',
        'own_openrouter',
        'pollinations',
        'llm7',
        'on_device',
      ]);
      for (final s in aiProviderSpecs) {
        expect(s.timeout.inSeconds, inInclusiveRange(5, 11));
      }
      expect(AiChain.overallDeadline, const Duration(seconds: 16));
      expect(aiSourceLabel('own_gemini', 'x'), 'Gemini · your key');
      expect(
        aiSourceLabel('pollinations', 'x'),
        'Pollinations · free (no key)',
      );
      expect(aiSourceLabel('on_device', 'x'), 'App AI (on-device)');
      expect(aiSourceLabel('unknown', 'Caller label'), 'Caller label');
    });

    test('own-key tier before keyless, user priority kept within tier', () {
      AiAttempt a(String id) => AiAttempt(id, id, () async => 'x');
      final sorted = sortAttemptsCanonically([
        a('llm7'),
        a('own_groq'),
        a('pollinations'),
        a('own_gemini'),
      ]);
      expect(sorted.map((e) => e.id).toList(), [
        'own_groq',
        'own_gemini',
        'llm7',
        'pollinations',
      ]);
    });

    test('cooldowns: quota longest, timeout shortest, Retry-After clamped', () {
      expect(
        AiChain.cooldownSecondsFor(IntegrationException('q', statusCode: 429)),
        600,
      );
      expect(
        AiChain.cooldownSecondsFor(IntegrationException('k', statusCode: 401)),
        900,
      );
      expect(
        AiChain.cooldownSecondsFor(IntegrationException('s', statusCode: 503)),
        120,
      );
      expect(
        AiChain.cooldownSecondsFor(
          IntegrationException('q', statusCode: 429, retryAfterSeconds: 999999),
        ),
        3600,
      );
      expect(AiChain.cooldownSecondsFor(Exception('x')), 120);
    });
  });

  group('v1.3 hedged race and fallback honesty', () {
    AiChain chain() => AiChain(cooldowns: {}, saveCooldown: (_, _) async {});

    test('fast own-key answer never starts keyless providers', () async {
      var freeCalls = 0;
      final r = await askWithFallback(
        chain(),
        [
          AiAttempt('pollinations', 'P', () async {
            freeCalls++;
            return 'නොමිලේ උත්තරය';
          }),
          AiAttempt('own_gemini', 'G', () async => 'ඔබේ යතුරෙන් උත්තරය'),
        ],
        onDevice: () async => 'fallback',
        requireSinhala: true,
      );
      expect(r.providerId, 'own_gemini');
      expect(r.providerLabel, 'Gemini · your key');
      expect(r.triedProviders, ['own_gemini']);
      expect(freeCalls, 0);
    });

    test('failure starts the next provider immediately', () async {
      final sw = Stopwatch()..start();
      final r = await askWithFallback(
        chain(),
        [
          AiAttempt(
            'own_gemini',
            'G',
            () async => throw IntegrationException('q', statusCode: 429),
          ),
          AiAttempt('pollinations', 'P', () async => 'නොමිලේ උත්තරය'),
        ],
        onDevice: () async => 'fallback',
        requireSinhala: true,
      );
      expect(r.providerId, 'pollinations');
      expect(r.providerLabel, 'Pollinations · free (no key)');
      expect(sw.elapsed, lessThan(AiChain.hedgeDelay));
    });

    test('all in cooldown: on-device label, nobody claimed as tried', () async {
      final future = DateTime.now()
          .add(const Duration(minutes: 5))
          .millisecondsSinceEpoch;
      final c = AiChain(
        cooldowns: {'pollinations': future, 'llm7': future},
        saveCooldown: (_, _) async {},
      );
      final r = await askWithFallback(c, [
        AiAttempt('pollinations', 'P', () async => 'x'),
        AiAttempt('llm7', 'L', () async => 'y'),
      ], onDevice: () async => 'මම මෙතන ඉන්නවා');
      expect(r.providerId, 'on_device');
      expect(r.providerLabel, 'App AI (on-device)');
      expect(r.triedProviders, isEmpty);
    });

    test('English winner + Sinhala note is labelled as both sources', () async {
      final r = await askWithFallback(
        chain(),
        [AiAttempt('llm7', 'L', () async => 'Your balance is fine.')],
        onDevice: () async => 'ඔබේ ශේෂය හොඳ තත්ත්වයේ තියෙනවා.',
        requireSinhala: true,
      );
      expect(r.text, contains('සිංහලෙන් කෙටියෙන්'));
      expect(r.providerLabel, contains('LLM7'));
      expect(r.providerLabel, contains('on-device'));
    });

    test('empty answer cools the provider down', () async {
      final c = chain();
      final r = await c.ask([
        AiAttempt('pollinations', 'P', () async => '  '),
        AiAttempt('llm7', 'L', () async => 'උත්තරය'),
      ]);
      expect(r?.providerId, 'llm7');
      expect(c.inCooldown('pollinations'), isTrue);
    });
  });

  group('v1.3 answer cache', () {
    test('normalised keys, TTL expiry, volatile questions refused', () {
      var now = DateTime(2026, 12, 29, 12);
      final cache = AiAnswerCache(now: () => now);
      cache.put('Japan walin wathura kiyanne kohomada?', '水', 'Gemini');
      expect(cache.get('japan walin wathura kiyanne kohomada')?.$1, '水');
      now = now.add(const Duration(minutes: 11));
      expect(cache.get('japan walin wathura kiyanne kohomada'), isNull);

      expect(isCacheableAiQuestion('මේ මාසේ වියදම කීයද?'), isFalse);
      expect(isCacheableAiQuestion('ada weda monawada'), isFalse);
      expect(isCacheableAiQuestion('dan welawa kiyada'), isFalse);
      expect(isCacheableAiQuestion('ජපන් වචනයක් කියන්න'), isTrue);
      cache.put('මේ මාසේ වියදම කීයද?', '¥1', 'on-device');
      expect(cache.get('මේ මාසේ වියදම කීයද?'), isNull);
    });
  });
}
