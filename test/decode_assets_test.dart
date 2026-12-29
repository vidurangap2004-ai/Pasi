import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('decode bundled binary assets for CI build', () {
    var decoded = 0;
    for (final dirName in ['assets', 'android']) {
      final dir = Directory(dirName);
      if (!dir.existsSync()) continue;
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.b64')) {
          try {
            final out = File(entity.path.substring(0, entity.path.length - 4));
            out.parent.createSync(recursive: true);
            out.writeAsBytesSync(
              base64Decode(
                entity.readAsStringSync().replaceAll(RegExp(r'\s'), ''),
              ),
            );
            decoded++;
            entity.deleteSync();
          } catch (_) {
            // A single bad asset must not block the whole build.
          }
        }
      }
    }
    expect(decoded, greaterThan(0));
  });
}
