import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/ai_chain.dart';
import 'package:mylife_os/core/sinhala_ai.dart';

void main() {
  group('Sinhala detection', () {
    test('detects Sinhala script', () {
      expect(containsSinhala('මේ මාසේ වියදම කීයද?'), isTrue);
      expect(containsSinhala('How much did I spend?'), isFalse);
      expect(containsSinhala('水はいくらですか'), isFalse);
    });

    test('wants Sinhala reply for Sinhala input or Sinhala app', () {
      expect(wantsSinhalaReply('වියදම කීයද?', 'en'), isTrue);
      expect(wantsSinhalaReply('hello', 'si'), isTrue);
      expect(wantsSinhalaReply('hello', 'en'), isFalse);
      expect(wantsSinhalaReply('こんにちは', 'ja'), isFalse);
    });

    test('isMostlySinhala judges replies', () {
      expect(isMostlySinhala('මේ මාසේ වියදම ¥50,000 යි.'), isTrue);
      expect(isMostlySinhala('水（みず, mizu）= වතුර. තව වචනයක් ඕනේද?'), isTrue);
      expect(isMostlySinhala('Your expense this month is 50000 yen.'), isFalse);
      expect(isMostlySinhala(''), isFalse);
    });

    test('Sinhala system prompt demands Sinhala script', () {
      final p = aiSystemPromptFor('si');
      expect(p, contains('සිංහල අකුරින්'));
      expect(p, contains('English වලින් උත්තර දෙන්න එපා'));
      expect(aiSystemPromptFor('en'), contains('English'));
    });
  });

  group('Sinhala reply enforcement', () {
    test('English answer triggers one Sinhala retry', () async {
      var calls = 0;
      final out = await ensureSinhalaReply(
        (msg) async {
          calls++;
          return calls == 1
              ? 'You spent 50000 yen this month.'
              : 'මේ මාසේ ඔබ වියදම් කරලා තියෙන්නේ ¥50,000 ක්.';
        },
        'මේ මාසේ වියදම කීයද?',
        requireSinhala: true,
      );
      expect(calls, 2);
      expect(isMostlySinhala(out), isTrue);
    });

    test('Sinhala answer is not retried', () async {
      var calls = 0;
      final out = await ensureSinhalaReply(
        (msg) async {
          calls++;
          return 'ආයුබෝවන්! කොහොමද?';
        },
        'ආයුබෝවන්',
        requireSinhala: true,
      );
      expect(calls, 1);
      expect(out, contains('ආයුබෝවන්'));
    });

    test(
      'still English after retry gets Sinhala note, never pure English',
      () async {
        final out = await ensureSinhalaReply(
          (msg) async => 'Sorry, I cannot answer in Sinhala.',
          'වියදම කීයද?',
          requireSinhala: true,
        );
        expect(containsSinhala(out), isTrue);
        expect(out, contains('Gemini'));
      },
    );

    test(
      'chain appends Sinhala summary when provider returns English',
      () async {
        final chain = AiChain(cooldowns: {}, saveCooldown: (_, _) async {});
        final r = await askWithFallback(
          chain,
          [AiAttempt('a', 'A', () async => 'Your balance is fine.')],
          onDevice: () async => 'ඔබේ ශේෂය හොඳ තත්ත්වයේ තියෙනවා.',
          requireSinhala: true,
        );
        expect(r.text, contains('සිංහලෙන් කෙටියෙන්'));
        expect(containsSinhala(r.text), isTrue);
      },
    );
  });

  group('on-device Sinhala intents', () {
    test('detects Sinhala intents', () {
      expect(detectSiIntent('මේ මාසේ වියදම කීයද?'), SiIntent.money);
      expect(detectSiIntent('අද tasks මොනවද?'), SiIntent.tasks);
      expect(detectSiIntent('ජපන් වචනයක් කියන්න'), SiIntent.studyWord);
      expect(detectSiIntent('ස්තූතියි'), SiIntent.thanks);
      expect(detectSiIntent('දැන් වෙලාව කීයද?'), SiIntent.dateTime);
      expect(detectSiIntent('අලාම් එකක් දාන්නේ කොහොමද?'), SiIntent.howTo);
      expect(detectSiIntent('ありがとう'), SiIntent.phrase);
    });

    test('Japanese phrase gives Sinhala meaning', () {
      final a = japanesePhraseAnswerSi('ありがとう කියන්නේ මොකක්ද?');
      expect(a, isNotNull);
      expect(a, contains('ස්තූතියි'));
      expect(japanesePhraseAnswerSi('sumimasen'), contains('සමාවෙන්න'));
    });

    test('date/time answer is Sinhala', () {
      final a = sinhalaDateTimeAnswer(DateTime(2026, 12, 29, 17, 30));
      expect(a, contains('දෙසැම්බර්'));
      expect(a, contains('පස්වරු 5:30'));
    });

    test('how-to answers in Sinhala', () {
      expect(howToAnswerSi('බජට් එකක් දාන්නේ කොහොමද?'), contains('Finance'));
      expect(howToAnswerSi('gemini key එක දාන්නේ කොහොමද?'), contains('යතුර'));
      expect(howToAnswerSi('අහඹු ප්‍රශ්නයක්'), isNull);
    });
  });
}
