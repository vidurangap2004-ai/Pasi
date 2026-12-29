import 'package:flutter_test/flutter_test.dart';
import 'package:mylife_os/features/stickers.dart';

void main() {
  test('sticker search SI/EN/JA', () {
    expect(searchStickers('ස්තූතියි').single.id, 'thankyou');
    expect(searchStickers('thank').single.id, 'thankyou');
    expect(searchStickers('ありがとう').single.id, 'thankyou');
    expect(searchStickers('眠い').single.id, 'sleepy');
    expect(searchStickers('お金').single.id, 'money');
    expect(searchStickers('勉強').single.id, 'studying');
    expect(searchStickers('ごはん').single.id, 'ramen');
    expect(searchStickers('大好き').single.id, 'love');
    expect(searchStickers('').length, 12);
  });

  test('smart suggestions from typed text', () {
    expect(suggestStickers('බොහොම ස්තූතියි!').single.id, 'thankyou');
    expect(suggestStickers('I am tired').single.id, 'sleepy');
    expect(suggestStickers('salary day money').single.id, 'money');
    expect(suggestStickers(''), isEmpty);
  });

  test('sticker message encode/parse', () {
    expect(stickerMessage('hello'), '[sticker:hello]');
    expect(parseStickerMessage('[sticker:love]'), 'love');
    expect(parseStickerMessage('hello'), isNull);
  });
}
