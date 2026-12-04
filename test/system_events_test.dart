import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/main.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/system_events.dart';
import 'package:island_bot/desktop.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/settings_panel.dart';
import 'package:island_bot/widget_tiles.dart';

void main() {
  test(
    'brightness keys require opt in and preserve existing volume key settings',
    () {
      final prior = EventPreferences.read({'volumeKeys': true});
      expect(prior.brightnessKeys, isFalse);
      final next = EventPreferences.read(
        prior.copyWith(brightnessKeys: true).toJson(),
      );
      expect(next.volumeKeys && next.brightnessKeys, isTrue);
    },
  );
  test('touchpad notifications require an explicit toggle state', () {
    expect(SystemSignal.parse({'kind': 'touchpad'}), isNull);
    final e = SystemSignal.parse({'kind': 'touchpad', 'connected': false})!;
    expect(e.connected, isFalse);
    expect(e.title(const EventPreferences(), english: true), 'Touchpad');
  });

  test('device event validation, privacy and fallback', () {
    expect(SystemSignal.parse({'kind': 'volume', 'value': 101}), isNull);
    expect(SystemSignal.parse({'kind': 'usb'}), isNull);
    final audio = SystemSignal.parse({
      'kind': 'audio',
      'connected': true,
      'name': 'Private',
    })!;
    expect(
      audio.title(const EventPreferences(names: false)),
      SystemKind.audio.title,
    );
    final p = EventPreferences.read({
      'duration': 0,
      'off': ['battery', 'bad'],
      'batteryThreshold': 30,
    });
    expect(p.duration, 3);
    expect(EventPreferences.read(p.toJson()).disabled, {SystemKind.battery});
    expect(
      SystemSignal.parse({'kind': 'battery', 'value': 28})!.title(p),
      'Низкий заряд',
    );
  });
  late StreamController<CodexEvent> events;
  final opened = <Uri>[];
  final shapes = <List>[];
  final watched = <bool>[];
  Future<void> launch(
    WidgetTester t, {
    double width = 816,
    IslandPreferences prefs = const IslandPreferences(),
  }) async {
    t.view.physicalSize = Size(width, 500);
    t.view.devicePixelRatio = 1;
    events = StreamController<CodexEvent>();
    opened.clear();
    shapes.clear();
    watched.clear();
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      const MethodChannel('island/media'),
      (_) async => null,
    );
    m.setMockMethodCallHandler(
      SystemMonitor.channel,
      (c) async => c.method == 'configure'
          ? true
          : {for (final k in SystemKind.values) k.name: true},
    );
    m.setMockMethodCallHandler(Desktop.channel, (c) async {
      if (c.method == 'shape') shapes.add(c.arguments as List);
      if (c.method == 'watchOutside') watched.add(c.arguments as bool);
      return null;
    });
    await t.pumpWidget(
      IslandApp(
        events: events.stream,
        preferences: prefs.copyWith(language: 'ru'),
        launchThread: (u) async => opened.add(u),
      ),
    );
    await t.pump();
  }

  Future<void> send(
    WidgetTester t,
    MethodChannel ch,
    String name, [
    Object? data,
  ]) async {
    unawaited(
      t.binding.defaultBinaryMessenger.handlePlatformMessage(
        ch.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(name, data)),
        (_) {},
      ),
    );
    await t.pump();
  }

  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 900));
    await t.pump();
  }

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    unawaited(events.close());
    await t.pump();
  }

  testWidgets(
    'interruptible HUD replaces a sleeping drop and coalesces levels',
    (t) async {
      await launch(
        t,
        prefs: const IslandPreferences(
          idleSeconds: 15,
          events: EventPreferences(disabled: {SystemKind.usb}),
        ),
      );
      await t.pump(const Duration(seconds: 16));
      await settle(t);
      expect(shapes.last, [204.0, 28.0, 1.0]);
      await send(t, SystemMonitor.channel, 'event', {
        'kind': 'usb',
        'connected': true,
      });
      await settle(t);
      expect(find.byType(EventBanner), findsNothing);
      for (final level in [25, 33, 71]) {
        await send(t, SystemMonitor.channel, 'event', {
          'kind': 'volume',
          'value': level,
        });
        await settle(t);
      }
      expect(find.text('71%'), findsOneWidget);
      expect(find.byType(EventBanner), findsOneWidget);
      expect(shapes.last.first, 336);
      await t.pump(const Duration(seconds: 3));
      await settle(t);
      expect(shapes.last.first, 156);
      await finish(t);
    },
  );
  for (final width in [500.0, 816.0]) {
    testWidgets('settings, pin and outside click at $width', (t) async {
      await launch(t, width: width);
      await send(t, Desktop.channel, 'openSettings');
      await settle(t);
      expect(find.byType(SettingsPanel), findsOneWidget);
      expect(watched.last, isTrue);
      for (final name in [
        'Буфер',
        'ИИ-агент',
        'Хранилище',
        'Островок',
        'Виджеты таблетки',
      ]) {
        await t.tap(find.byTooltip(name));
        await settle(t);
      }
      for (final k in ['Часы', 'Календарь', 'Фокус']) {
        await t.tap(find.text(k));
        await settle(t);
      }
      await t.tap(find.byTooltip('К островку'));
      await settle(t);
      expect(find.byType(SidePins), findsOneWidget);
      expect(shapes.last[1], 200.0);
      await t.tap(find.byIcon(Icons.settings_outlined));
      await settle(t);
      await send(t, Desktop.channel, 'outsideClick');
      await settle(t);
      await settle(t);
      expect(find.byType(SettingsPanel), findsNothing);
      expect(watched.last, isFalse);
      expect(shapes.last, [264.0, 40.0]);
      await finish(t);
    });
  }
  testWidgets(
    'switch language and agent, check updates UI and vertical layout',
    (t) async {
      await launch(t);
      await send(t, Desktop.channel, 'openSettings');
      await settle(t);
      Future<void> press(Finder f) async {
        await t.ensureVisible(f.first);
        await settle(t);
        await t.tap(f.first);
        await settle(t);
      }

      await press(find.text('UK'));
      expect(find.text('Налаштування'), findsOneWidget);
      expect(find.byTooltip('Буфер обміну'), findsOneWidget);
      await press(find.text('EN'));
      expect(find.text('Settings'), findsOneWidget);
      for (final name in [
        'Updates',
        'Clipboard',
        'Storage',
        'Island',
        'AI agent',
      ]) {
        await press(find.byTooltip(name));
      }
      await press(find.text('Claude'));
      expect(find.text('Copy JSON'), findsOneWidget);
      await press(find.byTooltip('Pill widgets'));
      await press(find.text('Below'));
      await press(find.text('Clock'));
      await press(find.byTooltip('Back to island'));
      expect(find.text('Claude'), findsOneWidget);
      expect(find.byType(SidePins), findsNothing);
      expect(shapes.last.first, 500);
      expect(shapes.last[1], 358);
      await press(find.text('Claude'));
      events.add(
        const CodexEvent(
          'claude:123',
          CodexPhase.started,
          '',
          null,
          false,
          'Example',
        ),
      );
      events.add(
        const CodexEvent(
          'claude:123',
          CodexPhase.progress,
          '',
          null,
          false,
          'Example',
          'Needs your input',
          'attention',
          true,
        ),
      );
      await settle(t);
      await settle(t);
      expect(find.text('Needs input'), findsOneWidget);
      await press(find.byIcon(Icons.settings_outlined));
      await press(find.text('RU'));
      expect(find.text('Настройки'), findsOneWidget);
      await finish(t);
    },
  );
  for (final width in [500.0, 816.0]) {
    testWidgets('dictation settings and mouse bindings at $width', (t) async {
      await launch(t, width: width);
      await settle(t);
      await t.tap(find.byIcon(Icons.expand_more_rounded));
      await settle(t);
      await t.tap(find.byIcon(Icons.settings_outlined));
      await settle(t);
      final mic = find.byTooltip('Диктовка');
      await t.ensureVisible(mic);
      await settle(t);
      await t.tap(mic);
      await settle(t);
      expect(find.text('Ctrl+Alt+Space'), findsOneWidget);
      await t.tap(find.text('Мышь 4').first);
      await settle(t);
      await t.tap(find.text('Удерживать'));
      await settle(t);
      expect(t.takeException(), isNull);
      await finish(t);
    });
  }
  testWidgets('open a finished reply from the medium panel', (t) async {
    await launch(t);
    const id = '11223344-1111-2222-3333-444455556666';
    events.add(
      const CodexEvent(
        'result',
        CodexPhase.completed,
        'Пример ответа',
        null,
        true,
        'Project',
        null,
        null,
        false,
        id,
      ),
    );
    await settle(t);
    await settle(t);
    await t.tap(find.byIcon(Icons.expand_more_rounded));
    await settle(t);
    await t.tap(find.text('Пример ответа', findRichText: true).first);
    await settle(t);
    expect(opened.single.toString(), 'codex://threads/$id');
    await finish(t);
  });
  testWidgets(
    'completion targets the finished chat even while a different chat runs',
    (t) async {
      await launch(t);
      const id = '11223344-1111-2222-3333-444455556666';
      events.add(
        const CodexEvent(
          'one',
          CodexPhase.started,
          '',
          null,
          true,
          'Project',
          null,
          null,
          false,
          id,
        ),
      );
      events.add(
        const CodexEvent(
          'two',
          CodexPhase.started,
          '',
          null,
          true,
          'Other',
          null,
          null,
          false,
          'abcdefff-1111-2222-3333-444455556666',
        ),
      );
      events.add(const CodexEvent('one', CodexPhase.completed, '### Готово'));
      await settle(t);
      await settle(t);
      await t.tap(find.text('Codex · Задача завершена ↗'));
      await settle(t);
      expect(opened.single.toString(), 'codex://threads/$id');
      await finish(t);
    },
  );
}
