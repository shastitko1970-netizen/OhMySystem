import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/optical.dart';
import 'package:island_bot/media_panel.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/system_events.dart';

void main() {
  testWidgets(
    'stable paused tracks skip redundant redraws, seek still updates',
    (t) async {
      const channel = MethodChannel('island/media');
      final m = t.binding.defaultBinaryMessenger;
      var position = 1;
      m.setMockMethodCallHandler(
        channel,
        (c) async => {'playing': false, 'position': position},
      );
      final controller = MediaController();
      var count = 0;
      controller.addListener(() => count++);
      controller.start();
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      expect(count, 1);
      position++;
      await t.pump(const Duration(seconds: 3));
      expect(count, 2);
      controller.stop();
      controller.dispose();
      m.setMockMethodCallHandler(channel, null);
    },
  );
  testWidgets('level overlay settles at both endpoints with motion disabled', (
    t,
  ) async {
    for (final level in [0, 55, 100]) {
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Center(
              child: SizedBox(
                width: 336,
                height: 48,
                child: EventBanner(
                  event: SystemSignal(SystemKind.volume, level: level),
                  prefs: const EventPreferences(),
                  accent: Colors.white,
                ),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      expect(find.text('$level%'), findsOneWidget);
      expect(
        t.widget<LevelGlass>(find.byType(LevelGlass)).duration,
        Duration.zero,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
    }
  });
  test('accent and light themes use distinct selected surfaces', () {
    const dark = IslandColors();
    final light = dark.copyWith(
      background: Colors.white,
      panel: Colors.white,
      text: Colors.black,
    );
    for (final c in [light, dark]) {
      expect(
        optical(c, 14).gradient,
        isNot(optical(c, 14, selected: true).gradient),
      );
    }
  });
}
