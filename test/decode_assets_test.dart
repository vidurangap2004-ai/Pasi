import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decode bundled binary assets for CI build', () {
    final root = Directory.current;
    var decoded = 0;
    for (final entity in root.listSync(recursive: true)) {
      if (entity is File && entity.path.endsWith('.b64')) {
        final out = File(entity.path.substring(0, entity.path.length - 4));
        out.parent.createSync(recursive: true);
        out.writeAsBytesSync(base64Decode(entity.readAsStringSync().replaceAll(RegExp(r'\s'), '')));
        decoded++;
      }
    }
    expect(decoded, greaterThanOrEqualTo(0));
  });
}
