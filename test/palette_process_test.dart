import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/palette_process.dart';

void main() {
  test('palette wire protocol preserves exact length, localized queries and icon bytes', () {
    for (final frame in <List<Object?>>[
      [
        0,
        [
          'uk',
          'Codex',
          true,
          {'accent': 1234},
        ],
      ],
      [72, 'files', 'щоденник'],
      [33, Uint8List(2201)],
      [2, null],
    ]) {
      expect(decodePaletteFrame(encodePaletteFrame(frame)), equals(frame));
    }
    expect(decodePaletteFrame('not a frame'), isNull);
  });
}
