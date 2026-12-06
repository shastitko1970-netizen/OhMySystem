import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/main.dart';
import 'package:island_bot/voice.dart';
import 'package:island_bot/voice_strip.dart';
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
      expect(shapes.last, [82.0, 25.0, 1.0]);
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
      expect(shapes.last.first, 136);
      await finish(t);
    },
  );
  testWidgets(
    'system levels never overlap an active agent or expanded controls',
    (t) async {
      await launch(t);
      events.add(const CodexEvent('work', CodexPhase.started));
      await settle(t);
      final face = find.byKey(const ValueKey('moving-face'));
      final initial = t.getRect(face);
      final banner = find.byType(EventBanner);
      Future<void> level(String kind) =>
          send(t, SystemMonitor.channel, 'event', {'kind': kind, 'value': 6});
      void separate() {
        expect(banner, findsOneWidget);
        expect(t.getRect(banner).overlaps(t.getRect(face)), isFalse);
      }

      await level('volume');
      await t.pump(const Duration(milliseconds: 90));
      separate();
      await settle(t);
      separate();
      expect(find.text('6%'), findsOneWidget);
      expect(shapes.last.take(2), [336.0, 48.0]);
      await level('brightness');
      await t.pump(const Duration(milliseconds: 70));
      separate();
      await t.tapAt(t.getCenter(banner));
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      separate();
      await settle(t);
      expect(t.getRect(face), initial);
      await t.tap(find.byIcon(Icons.expand_more_rounded).first);
      await settle(t);
      final settings = find.byIcon(Icons.settings_outlined).first;
      final before = t.getRect(settings);
      final height = shapes.last[1] as double;
      await level('volume');
      await settle(t);
      separate();
      expect(t.getRect(settings).top, before.top + 48);
      expect(shapes.last[1], height + 48);
      await t.pump(const Duration(seconds: 4));
      await settle(t);
      expect(t.getRect(settings), before);
      await finish(t);
    },
  );

  testWidgets(
    'recording survives island, settings, outside click and undo discard',
    (t) async {
      final actions = <Object?>[];
      final m = t.binding.defaultBinaryMessenger;
      m.setMockMethodCallHandler(VoiceController.channel, (call) async {
        if (call.method == 'configure') return [true, true, true];
        if (call.method == 'action') actions.add(call.arguments);
        return null;
      });
      addTearDown(
        () => m.setMockMethodCallHandler(VoiceController.channel, null),
      );
      await launch(t);
      t.view.physicalSize = const Size(816, 552);
      await send(t, VoiceController.channel, 'event', ['recording', '']);
      await settle(t);
      expect(shapes.last, [380.0, 54.0]);
      final strip = find.byType(VoiceStrip);
      final state = t.state(strip);
      await t.tap(find.byKey(const ValueKey('voice-island')));
      await settle(t);
      expect(shapes.last, [500.0, 254.0]);
      await t.tap(find.byIcon(Icons.settings_outlined).first);
      await settle(t);
      expect(shapes.last, [816.0, 544.0]);
      expect(find.byType(SettingsPanel), findsOneWidget);
      expect(t.state(strip), same(state));
      await send(t, Desktop.channel, 'outsideClick');
      await settle(t);
      await settle(t);
      expect(shapes.last, [380.0, 54.0]);
      await t.tap(find.byIcon(Icons.delete_outline_rounded).first);
      await t.pump();
      await t.tap(find.byIcon(Icons.undo_rounded).first);
      await t.pump();
      expect(actions, ['navigate', 'resumeKeys']);
      expect(t.state(strip), same(state));
      await t.tap(find.byKey(const ValueKey('voice-island')));
      await settle(t);
      await send(t, VoiceController.channel, 'escape');
      await settle(t);
      expect(shapes.last, [380.0, 54.0]);
      expect(t.state(strip), same(state));
      await t.tap(find.byIcon(Icons.stop_circle_rounded).first);
      await t.pump();
      expect(actions, ['navigate', 'resumeKeys', 'stop']);
      await send(t, VoiceController.channel, 'escape');
      await settle(t);
      expect(find.text('Удалить?'), findsOneWidget);
      expect(actions, ['navigate', 'resumeKeys', 'stop']);
      await send(t, VoiceController.channel, 'escape');
      await settle(t);
      expect(actions, ['navigate', 'resumeKeys', 'stop', 'cancel']);
      await finish(t);
    },
  );
  testWidgets('all six workspaces open from the desktop shortcut bridge', (
    t,
  ) async {
    await launch(t);
    final labels = [
      'Сессии',
      'Файлы',
      'Заметки',
      'Буфер',
      'Виджеты',
      'Проекты',
    ];
    for (final (i, label) in labels.indexed) {
      await send(t, Desktop.channel, 'workspaceSection', i);
      await settle(t);
      expect(find.text(label), findsWidgets, reason: label);
      expect(t.takeException(), isNull, reason: label);
    }
    await finish(t);
  });
  for (final width in [500.0, 816.0]) {
    testWidgets('visit every settings section at $width', (t) async {
      await launch(t, width: width);
      await send(t, Desktop.channel, 'openSettings');
      await settle(t);
      for (final name in [
        'События',
        'Виджеты таблетки',
        'Буфер',
        'ИИ-агент',
        'Хранилище',
        'Островок',
        'Диктовка',
        'Обновления',
        'OMS Launcher',
        'Сервисы',
      ]) {
        final tab = find.byTooltip(name);
        await t.ensureVisible(tab.first);
        await settle(t);
        await t.tap(tab.first);
        await settle(t);
        expect(find.text(name), findsWidgets, reason: name);
        expect(t.takeException(), isNull, reason: name);
      }
      await finish(t);
    });
  }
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
