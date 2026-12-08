import 'dart:async';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/desktop.dart';
import 'package:island_bot/main.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/mascot.dart';
import 'package:island_bot/pocket.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/system_events.dart';
import 'package:island_bot/voice.dart';

void main() {
  setUp(() {
    // The shared media poller starts with the island, even outside the player.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('island/media'),
          (_) async => null,
        );
  });
  late StreamController<CodexEvent> events;
  final shapes = <List>[];
  final changes = <IslandPreferences>[];
  Future<void> launch(
    WidgetTester tester, {
    int seconds = 15,
    bool quiet = true,
    IslandPreferences? preferences,
    bool Function()? gameCheck,
  }) async {
    tester.view.physicalSize = const Size(380, 210);
    tester.view.devicePixelRatio = 1;
    shapes.clear();
    changes.clear();
    events = StreamController<CodexEvent>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      Desktop.channel,
      (call) async {
        if (call.method == 'shape') shapes.add(call.arguments as List);
        return null;
      },
    );
    await tester.pumpWidget(
      IslandApp(
        events: events.stream,
        gameCheck: gameCheck ?? () => false,
        preferences:
            preferences ??
            IslandPreferences(
              language: 'ru',
              idleSeconds: seconds,
              dropInfo: false,
              quietAgent: quiet,
            ),
        save: (v) async {
          changes.add(v);
        },
      ),
    );
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    unawaited(events.close());
    await tester.pump();
  }

  Future<void> animate(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 950));
  }

  IslandMascot mascot(WidgetTester tester) =>
      tester.widget<IslandMascot>(find.byType(IslandMascot));

  testWidgets('a wider drop keeps the clock and charge during agent work', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemMonitor.channel, (call) async {
      return call.method == 'batteryReading'
          ? {'kind': 'battery', 'value': 93, 'charging': true}
          : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemMonitor.channel, null),
    );
    await launch(
      tester,
      preferences: const IslandPreferences(
        idleSeconds: 15,
        dropMinWidth: 240,
        dropClock: true,
        dropBattery: true,
        dropHover: false,
      ),
    );
    events.add(const CodexEvent('working', CodexPhase.started));
    await animate(tester);
    await tester.pump(const Duration(seconds: 16));
    await animate(tester);
    expect(shapes.last, [240.0, 25.0, 1.0]);
    expect(find.text('93%'), findsOneWidget);
    expect(find.text('Codex  '), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d{2}:\d{2}$')), findsWidgets);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(190, 9));
    await animate(tester);
    expect(shapes.last, [240.0, 25.0, 1.0]);
    await mouse.removePointer();
    await finish(tester);
  });

  testWidgets('game mode suppresses hover and agent peeks but a click opens', (
    tester,
  ) async {
    await launch(
      tester,
      preferences: const IslandPreferences(
        idleSeconds: 0,
        dropMinWidth: 240,
        dropClock: true,
        gameDrop: true,
      ),
    );
    await tester.pump(const Duration(seconds: 7));
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(190, 9));
    events.add(const CodexEvent('working', CodexPhase.started));
    events.add(const CodexEvent('working', CodexPhase.completed, 'Done'));
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    await mouse.removePointer();
    await tester.tapAt(const Offset(190, 9));
    await animate(tester);
    expect(shapes.last, hasLength(2));
    expect(shapes.last[1], greaterThan(100));
    await finish(tester);
  });

  testWidgets('fullscreen mode enters and exits without waking the drop', (
    tester,
  ) async {
    var fullscreen = false;
    await launch(
      tester,
      preferences: const IslandPreferences(
        idleSeconds: 15,
        dropMinWidth: 240,
        autoGameDrop: true,
      ),
      gameCheck: () => fullscreen,
    );
    await tester.pump(const Duration(seconds: 16));
    await animate(tester);
    expect(shapes.last, [240.0, 25.0, 1.0]);
    fullscreen = true;
    await tester.pump(const Duration(seconds: 2));
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    fullscreen = false;
    await tester.pump(const Duration(seconds: 2));
    await animate(tester);
    expect(shapes.last, [240.0, 25.0, 1.0]);
    await finish(tester);
  });

  testWidgets(
    'compact hover highlights the chevron without painting a second pill',
    (tester) async {
      await launch(tester);
      final arrow = find.byIcon(Icons.expand_more_rounded);
      final before = tester.widget<Icon>(arrow).color;
      final surface = tester
          .widgetList<InkWell>(
            find.ancestor(of: arrow, matching: find.byType(InkWell)),
          )
          .singleWhere((w) => w.statesController != null);
      for (final state in [
        WidgetState.hovered,
        WidgetState.pressed,
        WidgetState.focused,
      ]) {
        expect(surface.overlayColor?.resolve({state}), Colors.transparent);
      }
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(190, 23));
      await tester.pump();
      await tester.pump();
      expect(tester.widget<Icon>(arrow).color, isNot(before));
      await mouse.removePointer();
      await finish(tester);
    },
  );

  testWidgets('nearby cursor updates only the gaze and never wakes a droplet', (
    tester,
  ) async {
    await launch(tester);
    Future<void> nearby(int x, int y) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        Desktop.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('nearby', [x, y]),
        ),
        (_) {},
      );
      await tester.pump();
    }

    await nearby(-8, 12);
    expect(mascot(tester).gazeX, -.5);
    expect(mascot(tester).gazeY, .75);
    await tester.pump(const Duration(seconds: 16));
    await animate(tester);
    await nearby(15, 1);
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    expect(find.byType(IslandMascot), findsNothing);
    await finish(tester);
  });

  testWidgets('mascot reacts once to each visible Codex milestone', (
    tester,
  ) async {
    await launch(tester);
    Future<MascotSignal?> emit(CodexEvent event) async {
      events.add(event);
      await tester.pump();
      await tester.pump();
      return mascot(tester).signal;
    }

    const start = CodexEvent('first', CodexPhase.started);
    final started = await emit(start);
    expect(started?.event, MascotEvent.started);
    expect(await emit(start), same(started));
    const comment = CodexEvent(
      'first',
      CodexPhase.progress,
      '',
      null,
      true,
      'Demo',
      'Красим фон',
      null,
      true,
    );
    final progress = await emit(comment);
    expect(progress?.event, MascotEvent.progress);
    expect(await emit(comment), same(progress));
    await tester.pump(const Duration(seconds: 2));
    expect(mascot(tester).signal, same(progress));
    await tester.tapAt(const Offset(215, 32));
    await animate(tester);
    final done = await emit(
      const CodexEvent('first', CodexPhase.completed, 'ok'),
    );
    expect(done?.event, MascotEvent.completed);
    expect(
      await emit(const CodexEvent('first', CodexPhase.completed)),
      same(done),
    );
    await emit(const CodexEvent('second', CodexPhase.started));
    final stopped = await emit(
      const CodexEvent('second', CodexPhase.interrupted),
    );
    expect(stopped?.event, MascotEvent.interrupted);
    await finish(tester);
  });

  testWidgets('Little One reacts to voice recording and transcript recovery', (
    tester,
  ) async {
    await launch(tester);
    Future<void> phase(String value) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        VoiceController.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('event', [value, '']),
        ),
        (_) {},
      );
      await tester.pump();
    }

    await phase('recording');
    expect(mascot(tester).signal?.event, MascotEvent.voiceListening);
    final listening = mascot(tester).signal;
    await phase('recording');
    expect(mascot(tester).signal, same(listening));
    await phase('retry');
    expect(mascot(tester).signal?.event, MascotEvent.voiceReview);
    await phase('saved');
    expect(mascot(tester).signal?.event, MascotEvent.voiceDone);
    await finish(tester);
  });

  testWidgets('quiet work stays in the drop until a fresh comment arrives', (
    tester,
  ) async {
    await launch(tester);
    await tester.pump(const Duration(seconds: 16));
    await animate(tester);
    events.add(const CodexEvent('quiet', CodexPhase.started));
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    events.add(
      CodexEvent(
        'quiet',
        CodexPhase.progress,
        '',
        DateTime.now(),
        true,
        null,
        'Update',
        null,
        true,
      ),
    );
    await animate(tester);
    await animate(tester);
    expect(shapes.last[1], 40.0);
    await finish(tester);
  });

  testWidgets('agent pop-ups can be muted while the drop keeps activity', (
    tester,
  ) async {
    await launch(
      tester,
      preferences: const IslandPreferences(idleSeconds: 15, agentPeek: false),
    );
    await tester.pump(const Duration(seconds: 16));
    await animate(tester);
    events.add(const CodexEvent('quiet', CodexPhase.started));
    events.add(
      CodexEvent(
        'quiet',
        CodexPhase.progress,
        '',
        DateTime.now(),
        true,
        null,
        'Agent progress',
        null,
        true,
      ),
    );
    await animate(tester);
    await animate(tester);
    expect(shapes.last[2], 1.0);
    expect(find.text('Codex  '), findsOneWidget);
    expect(find.text('Agent progress'), findsNothing);
    events.add(const CodexEvent('quiet', CodexPhase.completed, 'Agent done'));
    await animate(tester);
    expect(shapes.last[2], 1.0);
    expect(find.text('Agent done'), findsNothing);
    await finish(tester);
  });

  testWidgets('continuous music sleeps and the next song keeps the live drop', (
    tester,
  ) async {
    const channel = MethodChannel('island/media');
    var title = 'First';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => {
        'title': title,
        'artist': 'Artist',
        'playing': true,
        'position': 1,
        'duration': 120,
      },
    );
    await launch(tester);
    await animate(tester);
    await tester.pump(const Duration(seconds: 16));
    await animate(tester);
    expect(shapes.last, [76.0, 22.0, 1.0]);
    title = 'Second';
    await tester.pump(const Duration(seconds: 6));
    await animate(tester);
    expect(shapes.last, [76.0, 22.0, 1.0]);
    await finish(tester);
  });

  testWidgets('focus, Codex and media coexist in pill and expanded island', (
    tester,
  ) async {
    const channel = MethodChannel('island/media');
    final messenger = tester.binding.defaultBinaryMessenger;
    final actions = <String>[];
    var playing = true;
    var available = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'current') actions.add(call.method);
      if (call.method == 'toggle') playing = !playing;
      return available
          ? <String, Object>{
              'title': 'Трек с очень длинным названием для проверки обрезки текста в строке',
              'artist': 'Квартет',
              'canNext': true,
              'canToggle': true,
              'playing': playing,
              'position': 60,
              'duration': 180,
            }
          : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await launch(tester);
    tester.view.physicalSize = const Size(500, 500);
    await animate(tester);
    await animate(tester);
    expect(shapes.last, [260.0, 40.0]);
    expect(mascot(tester).playing, isTrue);
    final track = mascot(tester).signal;
    expect(track?.event, MascotEvent.track);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(mascot(tester).signal, same(track));
    final miniToggle = find.byKey(const ValueKey('mini-toggle'));
    final miniNext = find.byKey(const ValueKey('mini-next'));
    final focus = find.byKey(const ValueKey('live-focus'));
    final task = find.byKey(const ValueKey('live-codex'));
    await tester.tap(miniToggle);
    await animate(tester);
    expect(actions, ['toggle']);
    expect(mascot(tester).playing, isFalse);
    expect(mascot(tester).signal?.event, MascotEvent.pause);
    await tester.tap(find.byIcon(Icons.expand_more_rounded));
    await animate(tester);
    expect(shapes.last, [500.0, 244.0]);
    await tester.tap(find.text('Пуск'));
    await tester.pump();
    expect(mascot(tester).focusing, isTrue);
    expect(mascot(tester).signal?.event, MascotEvent.focusStart);
    events.add(const CodexEvent('live', CodexPhase.started));
    await animate(tester);
    expect(task, findsOneWidget);
    await tester.tap(task);
    await animate(tester);
    expect(find.text('Codex работает'), findsOneWidget);
    expect(focus, findsOneWidget);
    await tester.tap(miniNext);
    await animate(tester);
    expect(actions, ['toggle', 'next']);
    expect(find.text('Codex работает'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.expand_less_rounded));
    await animate(tester);
    expect(shapes.last, [336.0, 40.0]);
    expect(focus, findsOneWidget);
    expect(miniToggle, findsOneWidget);
    events.add(
      CodexEvent(
        'live',
        CodexPhase.progress,
        '',
        DateTime.now(),
        true,
        'Sample',
        'Проверяю работу',
        null,
        true,
      ),
    );
    await animate(tester);
    // The idle pill no longer schedules continuous frames. Start the event ticker.
    await tester.pump(const Duration(milliseconds: 500));
    expect(shapes.last, [500.0, 40.0]);
    expect(find.text('Проверяю работу'), findsOneWidget);
    expect(miniToggle, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mini-open')));
    await animate(tester);
    expect(find.text('Spotify'), findsOneWidget);
    expect(focus, findsOneWidget);
    expect(task, findsOneWidget);
    await tester.tap(focus);
    await animate(tester);
    expect(find.text('В фокусе'), findsOneWidget);
    expect(miniNext, findsOneWidget);
    available = false;
    await tester.pump(const Duration(seconds: 4));
    await animate(tester);
    expect(miniToggle, findsNothing);
    expect(task, findsOneWidget);
    await tester.tap(find.byIcon(Icons.expand_less_rounded));
    await animate(tester);
    expect(shapes.last, [232.0, 40.0]);
    await finish(tester);
  });

  testWidgets(
    'workspace opens from the bead, receives drops and returns to island',
    (tester) async {
      await launch(tester);
      tester.view.physicalSize = const Size(500, 500);
      await tester.pump(const Duration(seconds: 16));
      await animate(tester);
      expect(shapes.last, [46.0, 14.0, 1.0]);
      Future<void> dispatch(String name, [Object? args]) async {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'island/workspace',
          const StandardMethodCodec().encodeMethodCall(MethodCall(name, args)),
          (_) {},
        );
        await animate(tester);
      }

      await dispatch('openWorkspace');
      expect(shapes.last, [500.0, 490.0]);
      expect(find.text('К островку'), findsOneWidget);
      events.add(const CodexEvent('workspace-turn', CodexPhase.started));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Codex  #'), findsOneWidget);
      await dispatch('filesDropped', <String>[]);
      expect(find.text('Перетащите файлы сюда'), findsOneWidget);
      final pocket = tester
          .widget<PocketPanel>(find.byType(PocketPanel))
          .pocket;
      await tester.runAsync(
        () => pocket.add([File('pubspec.yaml').absolute.path]),
      );
      await tester.pump();
      expect(find.text('pubspec.yaml'), findsOneWidget);
      await tester.tap(find.text('Сессии'));
      await animate(tester);
      expect(find.textContaining('Codex  #'), findsOneWidget);
      await tester.tap(find.text('К островку'));
      await animate(tester);
      await tester.pump();
      expect(mascot(tester).signal?.event, MascotEvent.file);
      expect(shapes.last, [500.0, 200.0]);
      expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
      await finish(tester);
    },
  );

  testWidgets(
    'Codex progress wakes the island and keeps parallel turns separate',
    (tester) async {
      await launch(tester, quiet: false);
      await tester.pump(const Duration(seconds: 16));
      await animate(tester);
      expect(shapes.last, [46.0, 14.0, 1.0]);
      events.add(const CodexEvent('first', CodexPhase.started));
      await animate(tester);
      await animate(tester);
      expect(shapes.last, [156.0, 40.0]);
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is CustomPaint &&
              w.painter?.runtimeType.toString() == '_SpinPaint',
        ),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 17));
      await animate(tester);
      expect(shapes.last, [156.0, 40.0]);
      await tester.tapAt(const Offset(190, 34));
      await animate(tester);
      expect(find.text('Codex работает'), findsOneWidget);
      events.add(const CodexEvent('second', CodexPhase.started));
      await tester.pump();
      await tester.pump();
      expect(find.text('Активных запросов: 2'), findsOneWidget);
      events.add(
        CodexEvent(
          'second',
          CodexPhase.progress,
          '',
          DateTime.now(),
          true,
          'Проект 2',
          'Собираю приложение',
        ),
      );
      await tester.pump();
      await tester.tap(find.text('1/2'));
      await tester.pump();
      expect(find.text('Проект 2'), findsOneWidget);
      expect(find.text('Собираю приложение'), findsOneWidget);
      events.add(const CodexEvent('first', CodexPhase.interrupted));
      await tester.pump();
      await tester.pump();
      expect(find.text('Codex работает'), findsOneWidget);
      events.add(
        const CodexEvent('second', CodexPhase.completed, 'Готовый ответ'),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Готовый ответ'), findsOneWidget);
      events.add(const CodexEvent('third', CodexPhase.started));
      events.add(const CodexEvent('third', CodexPhase.interrupted));
      await tester.pump();
      await tester.pump();
      expect(find.text('Остановлено'), findsOneWidget);
      await finish(tester);
    },
  );
  testWidgets(
    'one mascot follows the same continuous path in both directions',
    (tester) async {
      await launch(tester);
      final face = find.byType(IslandMascot);
      final original = tester.state(face);
      for (final opening in [true, false]) {
        var last = tester.getCenter(face).dx;
        await tester.tap(face);
        await tester.pump();
        expect(tester.state(face), same(original));
        expect(find.bySemanticsLabel('Поиграть с Little One'), findsOneWidget);
        expect(tester.getCenter(face).dx, last);
        if (opening) {
          await tester.tapAt(const Offset(200, 34));
        } else {
          await tester.tap(find.byIcon(Icons.expand_less_rounded));
        }
        await tester.pump();
        for (var i = 0; i < 26; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.state(face), same(original));
          final x = tester.getCenter(face).dx;
          expect((x - last).abs(), lessThan(20));
          expect(opening ? x <= last : x >= last, isTrue);
          last = x;
        }
        expect(last, opening ? 36 : 156);
      }
      await finish(tester);
    },
  );

  testWidgets('portrait grows to the left without covering activity controls', (
    tester,
  ) async {
    await launch(tester);
    tester.view.physicalSize = const Size(816, 500);
    await tester.pump();
    final marker = find.byKey(const ValueKey('moving-face'));
    final face = find.byType(IslandMascot);
    final original = tester.state(face);
    final compact = tester.getRect(marker);
    expect(compact.width, 35);
    await tester.tap(find.byIcon(Icons.expand_more_rounded));
    await animate(tester);
    final portrait = tester.getRect(marker);
    expect(shapes.last, [500.0, 200.0]);
    expect(portrait.width, closeTo(116, .01));
    expect(portrait.height, closeTo(116 * 40 / 48, .01));
    expect(portrait.center.dy, 100);
    expect(portrait.right, lessThan(tester.getTopLeft(find.text('Фокус')).dx));
    await tester.tapAt(portrait.center);
    await animate(tester);
    expect(tester.state(face), same(original));
    expect(mascot(tester).expanded, true);
    await tester.tap(find.byIcon(Icons.expand_less_rounded));
    await animate(tester);
    expect(tester.getRect(marker), compact);
    expect(tester.state(face), same(original));
    await finish(tester);
  });

  testWidgets('idle drop wakes on hover and after a reply', (tester) async {
    await launch(tester);
    await tester.pump(const Duration(seconds: 15));
    await tester.pump(const Duration(milliseconds: 410));
    expect(shapes.last.first, inExclusiveRange(46, 156));
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(190, 5));
    await mouse.moveTo(const Offset(190, 6));
    await animate(tester);
    expect(shapes.last, [136.0, 40.0]);
    expect(mascot(tester).signal?.event, MascotEvent.wake);
    await tester.pump(const Duration(seconds: 20));
    expect(shapes.last, [136.0, 40.0]);
    await mouse.moveTo(const Offset(-5, -5));
    await tester.pump(const Duration(seconds: 16));
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    events.add(const CodexEvent('a', CodexPhase.completed, 'Приватный текст'));
    await animate(tester);
    await animate(tester);
    expect(shapes.last, [156.0, 40.0]);
    expect(find.text('Приватный текст'), findsNothing);
    expect(find.byIcon(Icons.mark_chat_unread_rounded), findsOneWidget);
    await mouse.removePointer();
    await finish(tester);
  });
  testWidgets(
    'explicit expansion stays until dismissed, then respects drop delay',
    (tester) async {
      await launch(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(190, 34));
      await tester.tapAt(const Offset(190, 34));
      await animate(tester);
      await tester.pump(const Duration(seconds: 16));
      await mouse.moveTo(const Offset(182, 38));
      await tester.pump(const Duration(seconds: 19));
      expect(shapes.last, [380.0, 200.0]);
      await tester.pump(const Duration(seconds: 4));
      expect(shapes.last, [380.0, 200.0]);
      await mouse.removePointer();
      await tester.tap(find.byIcon(Icons.expand_less_rounded));
      await animate(tester);
      expect(shapes.last, [136.0, 40.0]);
      await tester.pump(const Duration(seconds: 14));
      expect(shapes.last, [136.0, 40.0]);
      await tester.pump(const Duration(seconds: 1));
      await animate(tester);
      expect(shapes.last, [46.0, 14.0, 1.0]);
      await finish(tester);
    },
  );

  testWidgets('never keeps the explicitly opened panel visible', (
    tester,
  ) async {
    await launch(tester, seconds: 0);
    await tester.tapAt(const Offset(190, 34));
    await animate(tester);
    await tester.pump(const Duration(seconds: 20));
    await animate(tester);
    expect(shapes.last, [380.0, 200.0]);
    await tester.pump(const Duration(minutes: 5));
    await animate(tester);
    expect(shapes.last, [380.0, 200.0]);
    await finish(tester);
  });

  testWidgets(
    'accent and timeout changes, manual preview, no automatic sleep',
    (tester) async {
      await launch(tester);
      tester.view.physicalSize = const Size(500, 500);
      await tester.pump();
      await tester.tapAt(const Offset(250, 24));
      await animate(tester);
      await tester.tap(find.byIcon(Icons.palette_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 175));
      expect(shapes.last.first, inInclusiveRange(381, 500));
      await animate(tester);
      await tester.tap(find.text('Сирень'));
      await tester.pump();
      await tester.tap(find.text('Никогда'));
      await tester.pump();
      expect(changes.last.accent, 'lilac');
      expect(changes.last.idleSeconds, 0);
      await tester.pump(const Duration(seconds: 19));
      expect(shapes.last, [500.0, 490.0]);
      await tester.tap(find.text('Показать'));
      await animate(tester);
      await animate(tester);
      await animate(tester);
      expect(shapes.last, [46.0, 14.0, 1.0]);
      await finish(tester);
    },
  );

  testWidgets(
    'Desktop + hooks count a turn once and protect replies from late markers',
    (tester) async {
      await launch(tester);
      final start = DateTime.now().subtract(const Duration(minutes: 2));
      events.add(CodexEvent('one', CodexPhase.started, '', start, true));
      events.add(const CodexEvent('one', CodexPhase.started));
      await animate(tester);
      await tester.tapAt(const Offset(200, 34));
      await animate(tester);
      expect(find.text('Codex работает'), findsOneWidget);
      expect(find.text('Активных запросов: 2'), findsNothing);
      events.add(
        const CodexEvent('one', CodexPhase.completed, 'ответ из хука'),
      );
      events.add(
        CodexEvent('one', CodexPhase.completed, '', DateTime.now(), true),
      );
      await animate(tester);
      expect(find.text('ответ из хука'), findsOneWidget);
      await tester.tap(find.text('Все проекты'));
      await tester.pump();
      expect(changes.last.desktopStatus, isFalse);
      await finish(tester);
    },
  );
  testWidgets(
    'Spotify stays open during desktop work, then restores the island',
    (tester) async {
      await launch(tester);
      const channel = MethodChannel('island/media');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.view.physicalSize = const Size(500, 500);
      await tester.pump();
      await tester.tapAt(const Offset(250, 34));
      await animate(tester);
      await tester.tap(find.byIcon(Icons.music_note_rounded));
      await animate(tester);
      await tester.tap(find.text('Spotify'));
      await animate(tester);
      expect(shapes.last, [500.0, 490.0]);
      events.add(const CodexEvent('task', CodexPhase.started));
      await tester.pump();
      await tester.pump(const Duration(seconds: 21));
      expect(find.textContaining('Codex ·'), findsOneWidget);
      expect(shapes.last, [500.0, 490.0]);
      await tester.tap(find.text('К островку'));
      await animate(tester);
      await tester.pump();
      expect(mascot(tester).signal?.event, MascotEvent.started);
      expect(shapes.last, [500.0, 200.0]);
      await finish(tester);
    },
  );

  testWidgets('public comment extends pill and retains steps on completion', (
    tester,
  ) async {
    await launch(tester);
    events.add(const CodexEvent('t', CodexPhase.started));
    await animate(tester);
    events.add(
      CodexEvent(
        't',
        CodexPhase.progress,
        '',
        DateTime.now(),
        true,
        'Demo',
        'Первая проверка',
        null,
        true,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(shapes.last.first, inExclusiveRange(156, 420));
    await animate(tester);
    expect(shapes.last.first, 420);
    expect(find.text('Первая проверка'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.push_pin_outlined));
    await tester.pump();
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    expect(find.byIcon(Icons.insights_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await animate(tester);
    expect(shapes.last.first, 156);
    expect(find.byIcon(Icons.push_pin), findsNothing);
    await tester.pump(const Duration(seconds: 8));
    await animate(tester);
    expect(shapes.last, [46.0, 14.0, 1.0]);
    events.add(
      CodexEvent(
        't',
        CodexPhase.progress,
        '',
        DateTime.now(),
        true,
        'Demo',
        'Проверка готова',
        null,
        true,
      ),
    );
    await animate(tester);
    events.add(const CodexEvent('t', CodexPhase.completed, 'Результат'));
    await animate(tester);
    await tester.tapAt(const Offset(190, 34));
    await animate(tester);
    expect(find.text('Результат'), findsOneWidget);
    expect(find.text('1. Первая проверка'), findsOneWidget);
    expect(find.text('2. Проверка готова'), findsOneWidget);
    await finish(tester);
  });
}
