// Run on Windows with flutter test --no-pub --no-test-assets tools/render_docs.dart.
// This mounts the actual app with synthetic events, media and system readings.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data' show Endian;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/clipboard_history.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/desktop.dart';
import 'package:island_bot/focus_timer.dart';
import 'package:island_bot/l10n.dart';
import 'package:island_bot/launcher.dart';
import 'package:island_bot/launcher_custom.dart';
import 'package:island_bot/launcher_math.dart';
import 'package:island_bot/palette.dart';
import 'package:island_bot/main.dart' show IslandApp;
import 'package:island_bot/media_panel.dart';
import 'package:island_bot/mascot.dart';
import 'package:island_bot/pocket.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/session_board.dart';
import 'package:island_bot/system_events.dart';
import 'package:island_bot/widget_layout.dart';
import 'package:island_bot/widget_tiles.dart';
import 'package:island_bot/workspace.dart';

const _key = ValueKey('capture');

Future<void> loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/flutter';
    for (final font in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'Consolas': 'C:/Windows/Fonts/consola.ttf',
      'MaterialIcons':
          '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    }.entries) {
      final bytes = File(font.value).readAsBytesSync();
      await (FontLoader(
        font.key,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
}

Future<void> capture(
  WidgetTester tester,
  String name, {
  double scale = 2,
  Key key = _key,
}) async {
  expect(tester.takeException(), isNull);
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: scale);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('docs/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

class _Radio extends MediaController {
  @override
  Map<String, Object?> get track => {
    'title': 'Midnight Drive',
    'artist': 'Island Radio',
    'subtitle': 'After Hours',
    'playing': true,
    'canToggle': true,
    'canNext': true,
    'canPrevious': true,
    'duration': 180.0,
    'position': 62.0,
  };
}

Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 940));
  await t.pump(const Duration(milliseconds: 460));
  await t.pump();
}

void main() {
  testWidgets('Render the launcher with sample recent commands', (t) async {
    await loadFonts(t);
    uiLanguage = 'en';
    t.view.physicalSize = const Size(696, 456);
    t.view.devicePixelRatio = 1;
    // The icon renderer embeds each size as a PNG. Reuse the largest one.
    final ico = ByteData.sublistView(
      File('windows/runner/resources/app_icon.ico').readAsBytesSync(),
    );
    final pos = 6 + 16 * (ico.getUint16(4, Endian.little) - 1);
    final icon = ico.buffer.asUint8List(
      ico.getUint32(pos + 12, Endian.little),
      ico.getUint32(pos + 8, Endian.little),
    );
    File('docs/icon.png').writeAsBytesSync(icon);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      LauncherController.channel,
      (call) async => switch (call.method) {
        'apps' => [
          {'id': 'sample-oms', 'name': 'Oh My System'},
        ],
        'icon' => icon,
        'files' =>
          call.arguments == 'roadmap'
              ? [
                  {
                    'name': 'Roadmap.pdf',
                    'folder': false,
                    'id': 'file:1',
                    'path': r'C:\Users\Demo\Documents\Roadmap.pdf',
                    'openable': true,
                  },
                ]
              : [],
        _ => null,
      },
    );
    final controller = LauncherController();
    for (final id in [
      'sample-oms',
      'notes',
      'sound',
      'timer25',
      'explorer',
      'latest',
      'clipboard',
    ]) {
      controller.remember(id);
    }
    final custom = LauncherCustom();
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          fontFamily: 'Segoe UI',
          colorSchemeSeed: const IslandColors().accent,
        ),
        home: RepaintBoundary(
          key: _key,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: PaletteScreen(
              controller: controller,
              colors: const IslandColors(),
              agent: 'Codex',
              hasTask: true,
              custom: custom,
              calculator: CalculatorService(),
              close: () async {},
            ),
          ),
        ),
      ),
    );
    await _settle(t);
    final context = t.element(find.byType(PaletteScreen));
    await t.runAsync(() => precacheImage(MemoryImage(icon), context));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await _settle(t);
    expect(find.text('Latest session · Codex'), findsOneWidget);
    await capture(t, 'launcher');
    Directory('.tools/omsfilm').createSync(recursive: true);
    var frame = 0;
    Future<void> hold(int count) async {
      for (int i = 0; i < count; i++) {
        await t.pump(const Duration(milliseconds: 100));
        await capture(
          t,
          '../.tools/omsfilm/frame' + (frame++).toString().padLeft(4, '0'),
          scale: 1.5,
        );
      }
    }

    Future<void> type(String value) async {
      t.testTextInput.enterText('');
      await hold(2);
      for (int i = 1; i <= value.length; i++) {
        t.testTextInput.enterText(value.substring(0, i));
        await hold(1);
      }
      await hold(6);
    }

    Future<void> actions() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyK);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await hold(3);
    }

    await hold(12);
    await type('roadmap');
    await actions();
    expect(find.text('Copy path'), findsOneWidget);
    await capture(t, 'actions');
    await hold(13);
    await actions();
    await type('12 km to mi');
    await capture(t, 'calculator');
    await hold(14);
    await type('window');
    await hold(13);
    await type('25');
    await hold(12);
    custom.dispose();
    await t.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('Render the English desktop islands', (t) async {
    await loadFonts(t);
    t.view.physicalSize = const Size(816, 500);
    t.view.devicePixelRatio = 1;
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(
      const MethodChannel('island/media'),
      (_) async => null,
    );
    m.setMockMethodCallHandler(
      const MethodChannel('island/voice'),
      (c) async => c.method == 'configure' ? [true, true, true] : null,
    );
    m.setMockMethodCallHandler(SystemMonitor.channel, (c) async {
      if (c.method == 'stats')
        return {
          'cpu': 27,
          'ram': 61,
          'volume': 42,
          'brightness': 68,
          'battery': 76,
          'ac': true,
          'charging': true,
        };
      if (c.method == 'configure') return true;
      if (c.method == 'available')
        return {for (final k in SystemKind.values) k.name: true};
      return null;
    });
    final shape = ValueNotifier(const Size(156, 48));
    m.setMockMethodCallHandler(Desktop.channel, (c) async {
      if (c.method == 'shape') {
        final xy = c.arguments as List;
        shape.value = Size(xy[0], xy[1]);
      }
      return null;
    });
    final events = StreamController<CodexEvent>.broadcast();
    Future<void> mount(List<TileKind> pins) async {
      final app = IslandApp(
        events: events.stream,
        preferences: IslandPreferences(english: true, pins: pins),
      );
      await t.pumpWidget(
        Align(
          alignment: Alignment.topCenter,
          child: ValueListenableBuilder(
            valueListenable: shape,
            child: app,
            builder: (_, size, child) => SizedBox.fromSize(
              size: size,
              child: RepaintBoundary(
                key: _key,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      Positioned(
                        top: -10,
                        width: 816,
                        height: 500,
                        child: child!,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(t);
    }

    await mount([]);
    await capture(t, 'pill');
    await t.tap(find.byIcon(Icons.expand_more_rounded));
    await _settle(t);
    await capture(t, 'focus');
    Directory('.tools/juggle').createSync(recursive: true);
    final gesture = await t.startGesture(
      t.getCenter(find.byType(IslandMascot)),
    );
    await gesture.moveBy(const Offset(0, -24));
    await gesture.up();
    for (var i = 0; i < 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
      await capture(
        t,
        '../.tools/juggle/frame${i.toString().padLeft(3, "0")}',
        scale: 1.5,
      );
    }
    await t.tap(find.byIcon(Icons.palette_outlined));
    await _settle(t);
    await capture(t, 'palette', scale: 1.5);
    await m.handlePlatformMessage(
      Desktop.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('openSettings'),
      ),
      (_) {},
    );
    await _settle(t);
    await capture(t, 'settings', scale: 1.5);
    await t.tap(find.byTooltip('AI agent'));
    await _settle(t);
    await capture(t, 'agents', scale: 1.5);
    await t.ensureVisible(find.byTooltip('Services'));
    await _settle(t);
    await t.tap(find.byTooltip('Services'));
    await _settle(t);
    expect(find.text('Gmail'), findsOneWidget);
    await capture(t, 'services', scale: 1.5);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    await mount([TileKind.clock, TileKind.system, TileKind.volume]);
    final now = DateTime.now();
    const thread = '33637bd3-9cd1-48c3-920e-4a24f2b61bc7';
    events.add(
      CodexEvent(
        'sample',
        CodexPhase.started,
        '',
        now.subtract(const Duration(seconds: 141)),
        true,
        'Oh My System',
        null,
        null,
        false,
        thread,
      ),
    );
    for (final (i, step) in [
      'Reviewing the widget layout.',
      'Adding playback controls.',
      'Checking the new layout on narrow screens.',
    ].indexed) {
      events.add(
        CodexEvent(
          'sample',
          CodexPhase.progress,
          '',
          now.subtract(Duration(seconds: 35 - i * 14)),
          true,
          'Oh My System',
          step,
          'Testing',
          true,
          thread,
        ),
      );
    }
    await _settle(t);
    await t.tap(find.byIcon(Icons.expand_more_rounded));
    await _settle(t);
    await capture(t, 'side-widgets');
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    unawaited(events.close());
    shape.dispose();
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData(fontFamily: 'Segoe UI'),
        home: Center(
          child: RepaintBoundary(
            key: _key,
            child: ColoredBox(
              color: const Color(0xff0d1117),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final k in SystemKind.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: SizedBox(
                          width: 336,
                          height: 48,
                          child: EventBanner(
                            english: true,
                            event: SystemSignal.sample(k),
                            prefs: const EventPreferences(),
                            accent: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(t);
    await capture(t, 'events');
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Render the English widget board and editor', (t) async {
    await loadFonts(t);
    t.view.physicalSize = const Size(816, 490);
    t.view.devicePixelRatio = 1;
    english = true;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemMonitor.channel,
      (c) async {
        if (c.method == 'stats')
          return {
            'volume': 42,
            'cpu': 27,
            'ram': 61,
            'battery': 76,
            'ac': true,
            'charging': true,
          };
        return null;
      },
    );
    final prefs = ValueNotifier(
      IslandPreferences(
        english: true,
        tiles: [
          for (final kind in [
            TileKind.music,
            TileKind.clock,
            TileKind.calendar,
            TileKind.focus,
            TileKind.codex,
            TileKind.volume,
          ])
            tileDefaults[kind]!,
        ],
      ),
    );
    final section = ValueNotifier(4);
    final clips = ClipboardHistory(onOpen: () {});
    final journal = SessionJournal();
    final pocket = Pocket();
    final player = _Radio();
    final timer = FocusTimer()
      ..remaining = const Duration(minutes: 17, seconds: 23);
    final shortcut = ValueNotifier('Ctrl+Alt+V'), request = ValueNotifier(0);
    await t.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark().copyWith(
          textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Segoe UI'),
        ),
        home: RepaintBoundary(
          key: _key,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: ValueListenableBuilder(
              valueListenable: prefs,
              builder: (_, p, _) => WorkspacePanel(
                colors: p.colors,
                journal: journal,
                pocket: pocket,
                section: section,
                clips: clips,
                clipRequest: request,
                onClose: () {},
                preferences: p,
                configure: (v) => prefs.value = v,
                shortcut: shortcut,
                chooseShortcut: (_) async => true,
                tilesData: () => TileData(
                  now: DateTime(2026, 12, 3, 18, 42),
                  timer: timer,
                  player: player,
                  toggleTimer: () {},
                  open: (_) {},
                  project: 'Oh My System',
                  task: 'In progress',
                  tasks: 1,
                  pocket: 0,
                  lastFile: '',
                  copies: 0,
                  recording: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await _settle(t);
    await capture(t, 'widgets', scale: 1.5);
    await t.tap(find.text('Customize'));
    await _settle(t);
    await t.tap(find.byTooltip('Customize Clock'));
    await _settle(t);
    await capture(t, 'widget-editor', scale: 1.5);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    clips.dispose();
    journal.dispose();
    pocket.dispose();
    player.dispose();
    prefs.dispose();
    section.dispose();
    shortcut.dispose();
    request.dispose();
  });
}
