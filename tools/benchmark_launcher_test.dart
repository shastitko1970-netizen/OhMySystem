// Run with flutter test --no-pub tools/benchmark_launcher_test.dart.
// Measures only in-memory ranking. No installed app names or personal data.
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/launcher.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('rank a synthetic multilingual application catalog', () {
    for (final size in [500, 5000]) {
      final catalog = [
        ...commands('Codex', true),
        for (var i = 0; i < size; i++)
          LauncherEntry(
            'app:$i',
            '${['Studio', 'Editor', 'Terminal', 'Studio Beta'][i % 4]} $i',
            Icons.apps,
            CommandGroup.app,
          ),
      ];
      final recent = [for (var i = 0; i < 12; i++) 'app:${i * 31}'];
      for (final q in ['', 's', 'studio 12', 'ыеувшщ', 'xyz']) {
        int rank() => rankCommands(catalog, q, recent).length;
        final expected = rank();
        for (var i = 0; i < 20; i++) {
          rank();
        }
        final samples = <int>[];
        for (var batch = 0; batch < 11; batch++) {
          var count = 0;
          final watch = Stopwatch()..start();
          for (var i = 0; i < 20; i++) {
            count += rank();
          }
          samples.add(watch.elapsedMicroseconds ~/ 20);
          expect(count, expected * 20);
        }
        samples.sort();
        debugPrint('$size "$q" $expected matches, median ${samples[5]} us');
      }
    }
  });
}
