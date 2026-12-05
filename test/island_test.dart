import 'package:island_bot/preferences.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/desktop.dart';
import 'package:island_bot/main.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/focus_timer.dart';

void main() {
  test('timer catches up after sleep, supports pause and restart', () {
    final t = FocusTimer();
    final start = DateTime(2026);
    t.toggle(start);
    t.toggle(start.add(const Duration(seconds: 3)));
    expect(t.label, '24:57');
    t.toggle(start.add(const Duration(hours: 1)));
    expect(t.update(start.add(const Duration(hours: 2))), isTrue);
    expect(t.label, '00:00');
    expect(t.running, isFalse);
    t.toggle(start);
    expect(t.label, '25:00');
  });
  testWidgets(
    'pill opens, timer and replies work without stealing screen space',
    (tester) async {
      tester.view.physicalSize = const Size(380, 210);
      tester.view.devicePixelRatio = 1;
      final events = StreamController<CodexEvent>();
      final shapes = <List>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        Desktop.channel,
        (call) async {
          if (call.method == 'shape') shapes.add(call.arguments as List);
          return null;
        },
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('island/media'),
        (_) async => null,
      );
      await tester.pumpWidget(
        IslandApp(
          preferences: const IslandPreferences(language: 'ru'),
          events: events.stream,
        ),
      );
      expect(shapes.last, [136.0, 40.0]);
      await tester.tapAt(const Offset(190, 24));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(shapes.last, [380.0, 200.0]);
      await tester.tap(find.text('5'));
      await tester.pump();
      expect(find.text('05:00'), findsOneWidget);
      await tester.tap(find.text('Пуск'));
      await tester.pump();
      expect(find.text('Пауза'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.expand_less_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(shapes.last, [156.0, 40.0]);
      events.add(const CodexEvent('a', CodexPhase.completed, 'Привет'));
      await tester.pump();
      await tester.pump();
      expect(find.byIcon(Icons.mark_chat_unread_rounded), findsOneWidget);
      await tester.tapAt(const Offset(190, 24));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Привет'), findsOneWidget);
      events.add(const CodexEvent('b', CodexPhase.completed));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('недоступен'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      unawaited(events.close());
      await tester.pump();
    },
  );
}
