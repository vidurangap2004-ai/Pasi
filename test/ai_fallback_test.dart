import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/core/ai_chain.dart';
import 'package:mylife_os/core/integrations.dart';

void main() {
  AiChain chain() => AiChain(cooldowns: {}, saveCooldown: (_, _) async {});

  test('first working provider answers and is labelled', () async {
    final r = await askWithFallback(chain(), [
      AiAttempt('a', 'Provider A', () async => throw Exception('down')),
      AiAttempt('b', 'Provider B', () async => 'ආයුබෝවන්!'),
    ], onDevice: () async => 'fallback');
    expect(r.text, 'ආයුබෝවන්!');
    expect(r.providerLabel, 'Provider B');
  });

  test(
    'all providers fail -> visible on-device answer, never silence',
    () async {
      final r = await askWithFallback(chain(), [
        AiAttempt(
          'pollinations',
          'Pollinations',
          () async => throw IntegrationException('quota', statusCode: 402),
        ),
        AiAttempt(
          'llm7',
          'LLM7',
          () async => throw IntegrationException('quota', statusCode: 429),
        ),
      ], onDevice: () async => 'මම Mira, මෙතන ඉන්නවා');
      expect(r.text, isNotEmpty);
      expect(r.providerId, 'on_device');
    },
  );

  test('empty on-device text still produces a visible message', () async {
    final r = await askWithFallback(chain(), [
      AiAttempt('a', 'A', () async => ''),
    ], onDevice: () async => '  ');
    expect(r.text.trim(), isNotEmpty);
  });

  test('parseOpenAiText handles string and list content', () {
    expect(
      parseOpenAiText({
        'choices': [
          {
            'message': {'content': 'hello'},
          },
        ],
      }),
      'hello',
    );
    expect(
      parseOpenAiText({
        'choices': [
          {
            'message': {
              'content': [
                {'type': 'text', 'text': 'hel'},
                {'type': 'text', 'text': 'lo'},
              ],
            },
          },
        ],
      }),
      'hello',
    );
  });
}
