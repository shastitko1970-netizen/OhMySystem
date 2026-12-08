import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/l10n.dart';
import 'package:island_bot/launcher.dart';
import 'package:island_bot/launcher_custom.dart';
import 'package:island_bot/launcher_math.dart';
import 'package:island_bot/launcher_layout.dart';
import 'package:island_bot/palette.dart';
import 'package:island_bot/ai_panel.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

class _Permissions extends LauncherCustom {
  bool allowNotes = false, allowClipboard = false;
  @override
  bool get notes => allowNotes;
  @override
  bool get clipboard => allowClipboard;
  @override
  bool get ready => true;
  @override
  Future<void> setPermissions({bool? notes, bool? clipboard}) async {
    allowNotes = notes ?? allowNotes;
    allowClipboard = clipboard ?? allowClipboard;
    notifyListeners();
  }
}

class _Harness {
  _Harness(this.t);
  final WidgetTester t;
  final custom = _Permissions();
  final host = LauncherController();
  final calls = <MethodCall>[];
  final copies = <String>[];
  final blocked = Completer<List<Object>>();
  final transcript = Completer<String>();
  int closes = 0;
  List<String> callsFor(String name) => calls
      .where((call) => call.method == name)
      .map((call) => call.arguments.toString())
      .toList();
  Future<void> start({
    String language = 'en',
    bool attached = false,
    int edgeSize = 0,
    bool phoneCard = false,
    double width = 680,
    List<String> favorites = const [],
    LauncherLayout layout = const LauncherLayout(),
    String? voiceSelection,
  }) async {
    uiLanguage = language;
    final m = t.binding.defaultBinaryMessenger;
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(
      width,
      attached ? (edgeSize == 0 ? 248 : 540) : 448,
    );
    addTearDown(() {
      t.view.resetDevicePixelRatio();
      t.view.resetPhysicalSize();
      m.setMockMethodCallHandler(LauncherController.channel, null);
      m.setMockMethodCallHandler(SystemChannels.platform, null);
      uiLanguage = 'en';
      host.dispose();
      custom.dispose();
    });
    m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData')
        copies.add(call.arguments['text'] as String);
      return null;
    });
    m.setMockMethodCallHandler(LauncherController.channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'google':
          if (call.arguments[1] == 'slow') return blocked.future;
          return [
            {
              'id': '1',
              'title': 'Sample subject',
              'sub': 'Example',
              'body': 'Sample preview',
              'url': 'https://drive.google.com/',
            },
          ];
        case 'apps':
          return [
            {'name': 'Example Writer', 'id': 'app:writer'},
            {'name': 'Example Paint', 'id': 'app:paint'},
          ];
        case 'trayApps':
          return [
            ['42/1', 'Example background app', Uint8List(0)],
          ];
        case 'voiceQuery':
          return transcript.future;
        case 'stopQuery':
          transcript.complete('uppercase');
          return true;
        case 'asideHistory':
          return 'Example page · reference';
        case 'files':
          if (call.arguments == 'oldquery') return blocked.future;
          if (call.arguments == 'paper')
            return [
              {
                'id': 'file:1',
                'name': 'paper.txt',
                'path': r'C:\Example\paper.txt',
                'openable': true,
                'folder': false,
              },
              {
                'id': 'file:2',
                'name': 'paper bin.exe',
                'path': r'C:\Example\paper bin.exe',
                'openable': false,
                'folder': false,
              },
              {
                'id': 'file:3',
                'name': 'paper folder',
                'path': r'C:\Example\paper folder',
                'openable': true,
                'folder': true,
              },
            ];
          return [];
        case 'private':
          return [
            if (custom.notes) ['note:1', 'Notebook example', 'Synthetic note'],
            if (custom.clipboard)
              ['clip:1', 'Clipboard example', 'Synthetic clip'],
          ];
        case 'favorites':
        case 'launcherLayout':
        case 'trayAppOpen':
        case 'asideSearch':
        case 'launch':
        case 'command':
        case 'reveal':
        case 'copyPrivate':
          return true;
        default:
          return null;
      }
    });
    await t.pumpWidget(
      MaterialApp(
        home: PaletteScreen(
          attached: attached,
          edgeSize: edgeSize,
          phoneCard: phoneCard,
          favorites: favorites,
          layout: layout,
          voiceSelection: voiceSelection,
          phoneReader: () async => [
            (name: 'Test Android', seen: DateTime(2026, 12, 2, 0, 12)),
          ],
          controller: host,
          custom: custom,
          calculator: CalculatorService(),
          agent: 'Codex',
          hasTask: true,
          colors: const IslandColors(),
          close: () async {
            closes++;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    if (voiceSelection != null) return;
    expect(
      t.widget<TextField>(find.byType(TextField)).focusNode!.hasPrimaryFocus,
      isTrue,
    );
  }

  Future<void> search(String s) async {
    t.testTextInput.enterText(s);
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    await t.pump();
  }

  Future<void> key(LogicalKeyboardKey k, {bool ctrl = false}) async {
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(k);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
  }
}

void main() {
  testWidgets('wide edge Launcher exposes Desktop and can hand off to Island', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start(attached: true, edgeSize: 2, width: 816);
    expect(find.text('Desktop'), findsOneWidget);
    expect(find.byTooltip('OMS Launcher settings'), findsOneWidget);
    await t.tap(find.byTooltip('Open Island'));
    await t.pumpAndSettle();
    expect(h.closes, 1);
    expect(h.callsFor('openIsland'), hasLength(1));
  });

  for (final edge in [true, false]) {
    testWidgets('Phone Link last contact without Bluetooth, edge=$edge', (
      t,
    ) async {
      final h = _Harness(t);
      await h.start(attached: edge, width: edge ? 514 : 816, phoneCard: true);
      expect(find.text('Test Android'), findsOneWidget);
      expect(find.textContaining('02.12 00:12'), findsOneWidget);
      await t.tap(find.text('Test Android'));
      await t.pumpAndSettle();
      expect(h.callsFor('launch'), contains('phoneLink'));
    });
  }

  for (final edge in [true, false]) {
    testWidgets('AI Actions visible and opens from Launcher, edge=$edge', (
      t,
    ) async {
      final h = _Harness(t);
      const channel = MethodChannel('oms/palette');
      final m = t.binding.defaultBinaryMessenger;
      m.setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(() => m.setMockMethodCallHandler(channel, null));
      await h.start(attached: edge, width: edge ? 514 : 816);
      await h.search('Example');
      await t.tap(find.byKey(const ValueKey('launcher-ai')));
      t.view.physicalSize = const Size(816, 540);
      await t.pump();
      await t.pump(const Duration(milliseconds: 450));
      expect(find.byType(ActionPanel), findsOneWidget);
      expect(t.widget<ActionPanel>(find.byType(ActionPanel)).source, 'Example');
      expect(h.callsFor('launch'), isEmpty);
      t.widget<ActionPanel>(find.byType(ActionPanel)).close();
      await t.pump();
      await t.pump();
      if (edge) t.view.physicalSize = const Size(514, 248);
      await t.pumpAndSettle();
      expect(find.text('Example'), findsOneWidget);
      expect(
        find.byIcon(Icons.open_in_full_rounded),
        edge ? findsOneWidget : findsNothing,
      );
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('edge search keeps its query when detached', (t) async {
    final h = _Harness(t);
    const channel = MethodChannel('oms/palette');
    final calls = <MethodCall>[];
    final m = t.binding.defaultBinaryMessenger;
    m.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
    await h.start(attached: true, width: 514);
    await h.search('writer');
    await t.tap(find.byIcon(Icons.open_in_full_rounded));
    t.view.physicalSize = const Size(816, 540);
    await t.pumpAndSettle();
    expect(
      calls.any((c) => c.method == 'attach' && c.arguments == false),
      isTrue,
    );
    expect(find.text('writer'), findsOneWidget);
    expect(find.text('Example Writer'), findsOneWidget);
  });

  testWidgets('Desktop opens the OMS tray with a Windows fallback', (t) async {
    final h = _Harness(t);
    await h.start(width: 816);
    await t.tap(find.text('System tray').first);
    await t.pumpAndSettle();
    expect(h.callsFor('trayApps'), ['null']);
    expect(h.callsFor('launch'), isEmpty);
    expect(find.text('Example background app'), findsOneWidget);
    await t.tap(find.text('Open Windows tray'));
    await t.pumpAndSettle();
    expect(h.callsFor('launch'), ['tray']);
    expect(h.closes, 1);
  });

  testWidgets('Voice selection opens the mic and runs a local command', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start(width: 816, voiceSelection: 'Example draft');
    expect(h.callsFor('voiceQuery'), ['null']);
    expect(h.copies, isEmpty);
    await t.tap(find.text('Stop and run · ChatGPT if needed'));
    await t.pumpAndSettle();
    expect(find.text('EXAMPLE DRAFT'), findsOneWidget);
    expect(find.text('Example draft'), findsOneWidget);
    expect(h.copies, isEmpty);
    await t.tap(find.text('Copy result'));
    expect(h.copies, ['EXAMPLE DRAFT']);
  });

  testWidgets('Aside history receives the explicit query only', (t) async {
    final h = _Harness(t);
    await h.start(width: 816, voiceSelection: '');
    expect(h.callsFor('voiceQuery'), isEmpty);
    await t.enterText(find.byType(TextField).first, 'Private draft');
    await t.tap(find.text('History · Aside'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'example reference');
    await t.pump();
    expect(h.callsFor('asideHistory'), isEmpty);
    await t.tap(find.text('Search with Aside'));
    await t.pumpAndSettle();
    expect(h.callsFor('asideHistory'), ['example reference']);
    expect(find.text('Example page · reference'), findsOneWidget);
    expect(h.copies, isEmpty);
  });
  test('tray search works in English, Russian and Ukrainian', () {
    for (final q in [
      'tray',
      'трей',
      'скрытые значки',
      'приховані піктограми',
    ]) {
      expect(
        rankCommands(commands('Codex', false), q, []).first.id,
        'tray',
        reason: q,
      );
    }
  });

  testWidgets('large home pins an installed app above recent commands', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start(width: 816);
    expect(find.text('Desktop'), findsOneWidget);
    await h.search('Example Writer');
    await t.tap(find.byIcon(Icons.push_pin_outlined).first);
    await t.pumpAndSettle();
    expect(h.callsFor('favorites'), ['[app:writer]']);
    await h.search('');
    expect(find.text('Pinned'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin_rounded), findsOneWidget);
    await t.tap(find.byIcon(Icons.push_pin_rounded));
    await t.pumpAndSettle();
    expect(h.callsFor('favorites').last, '[]');
  });
  testWidgets('dragging a pinned app persists its new order', (t) async {
    final h = _Harness(t);
    await h.start(width: 816, favorites: ['app:writer', 'app:paint']);
    final writer = find.byKey(const ValueKey('launcher-grip:app:writer'));
    final paint = find.byKey(const ValueKey('launcher-grip:app:paint'));
    final offset = t.getCenter(paint) - t.getCenter(writer);
    await t.drag(writer, offset + const Offset(0, 1));
    await t.pumpAndSettle();
    expect(h.callsFor('favorites'), ['[app:paint, app:writer]']);
    expect(t.getCenter(paint).dy, lessThan(t.getCenter(writer).dy));
  });

  testWidgets(
    'home section visibility and order are editable without changing search',
    (t) async {
      final h = _Harness(t);
      await h.start(width: 816, favorites: ['app:writer']);
      await t.tap(find.byTooltip('Search options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Customize home'));
      await t.pumpAndSettle();
      await t.tap(find.byType(Switch).first);
      await t.tap(find.byTooltip('Move down').first);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(
        h.calls
            .where((call) => call.method == 'launcherLayout')
            .single
            .arguments,
        containsPair('order', ['recent', 'pinned', 'quick', 'apps']),
      );
      expect(find.text('Pinned'), findsNothing);
      await h.search('writer');
      expect(find.text('Example Writer'), findsOneWidget);
    },
  );
  testWidgets('web query requires an explicit action', (t) async {
    final h = _Harness(t);
    await h.start(width: 960);
    await h.search('unmatched-local-test-abcde');
    await h.key(LogicalKeyboardKey.enter);
    expect(h.callsFor('asideSearch'), isEmpty);
    await h.key(LogicalKeyboardKey.keyG, ctrl: true);
    await t.pumpAndSettle();
    expect(h.callsFor('asideSearch'), ['unmatched-local-test-abcde']);
  });
  testWidgets(
    'delete once per key including repeats and stale launcher modifiers',
    (t) async {
      final h = _Harness(t);
      await h.start();
      await h.search('file paper👩‍💻');
      final ctl = t.widget<TextField>(find.byType(TextField)).controller!;
      await h.key(LogicalKeyboardKey.backspace);
      expect(ctl.text, 'file paper');
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.backspace);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.backspace);
      await t.sendKeyUpEvent(LogicalKeyboardKey.backspace);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(ctl.text, 'file pap');
      ctl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
      await h.key(LogicalKeyboardKey.delete);
      expect(ctl.text, 'pap');
      ctl.selection = const TextSelection.collapsed(offset: 3);
      await h.key(LogicalKeyboardKey.backspace, ctrl: true);
      expect(ctl.text, '');
      await t.pumpAndSettle();
      expect(ctl.text, '');
    },
  );

  testWidgets('preview and Esc keep the current file query local', (t) async {
    final h = _Harness(t);
    await h.start();
    await h.search('file paper');
    await h.key(LogicalKeyboardKey.keyP, ctrl: true);
    await t.pumpAndSettle();
    expect(find.byType(SelectableText), findsOneWidget);
    await h.key(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byType(SelectableText), findsNothing);
    expect(h.closes, 0);
    expect(h.callsFor('private'), isEmpty);
    expect(
      t.widget<TextField>(find.byType(TextField)).controller!.text,
      'file paper',
    );
  });

  testWidgets(
    'file scope uses file names only and preserves the search field',
    (t) async {
      final h = _Harness(t);
      await h.start();
      await h.custom.setPermissions(notes: true, clipboard: true);
      await t.tap(find.text('Files'));
      await t.pumpAndSettle();
      expect(find.text('Find files and folders'), findsOneWidget);
      await h.search('paper');
      expect(h.callsFor('files'), ['paper']);
      expect(h.callsFor('private'), isEmpty);
      expect(find.text('paper.txt', findRichText: true), findsOneWidget);
      await t.tap(find.text('All'));
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(h.callsFor('private'), ['paper']);
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'paper');
      expect(field.focusNode!.hasPrimaryFocus, isTrue);
    },
  );

  testWidgets(
    'file scope shortcut exits a typed prefix without losing the query',
    (t) async {
      final h = _Harness(t);
      await h.start();
      await h.search('file writer');
      expect(find.text('Example Writer', findRichText: true), findsNothing);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await h.key(LogicalKeyboardKey.keyF, ctrl: true);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump(const Duration(milliseconds: 200));
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        'writer',
      );
      expect(find.text('Example Writer', findRichText: true), findsOneWidget);
      await h.key(LogicalKeyboardKey.enter);
      expect(h.callsFor('launch'), ['app:writer']);
    },
  );

  testWidgets('Google search is scoped and opens inside Launcher', (t) async {
    final h = _Harness(t);
    await h.start();
    await h.search('gmail');
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Search Gmail', findRichText: true), findsOneWidget);
    await h.key(LogicalKeyboardKey.enter);
    await t.pump();
    await t.pump();
    expect(h.callsFor('command'), isEmpty);
    await t.pump(const Duration(milliseconds: 10));
    expect(h.callsFor('google'), ['[gmail, ]']);
    expect(find.text('Sample subject'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'slow');
    await t.pump(const Duration(milliseconds: 400));
    await t.tap(find.text('Drive'));
    await t.pump(const Duration(milliseconds: 10));
    await t.pump();
    h.blocked.complete([]);
    await t.pump();
    expect(h.callsFor('google').last, '[drive, ]');
    expect(find.text('Sample subject'), findsOneWidget);
    await h.key(LogicalKeyboardKey.escape);
    expect(h.callsFor('private'), isEmpty);
  });

  testWidgets('calculator preview supports action menu and click to copy', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start();
    await h.search('42/2');
    await h.key(LogicalKeyboardKey.keyK, ctrl: true);
    expect(find.text('Close'), findsOneWidget);
    await h.key(LogicalKeyboardKey.escape);
    await t.tap(find.text('21'));
    await t.pumpAndSettle();
    expect(h.copies, ['21']);
  });

  testWidgets('clearing a pending search cancels native work and keeps focus', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start();
    await h.search('file oldquery');
    await t.tap(find.byTooltip('Clear'));
    await t.pump();
    expect(h.callsFor('files'), ['oldquery', '']);
    h.blocked.complete([]);
    await t.pumpAndSettle();
    expect(find.text('Quick access'), findsOneWidget);
    expect(
      t.widget<TextField>(find.byType(TextField)).focusNode!.hasPrimaryFocus,
      isTrue,
    );
  });

  testWidgets(
    'fast edits only send the final query, without flashing a spinner',
    (t) async {
      final h = _Harness(t);
      await h.start();
      for (final value in ['pa', 'pap', 'paper']) {
        t.testTextInput.enterText(value);
        await t.pump(const Duration(milliseconds: 45));
        expect(find.byType(CircularProgressIndicator), findsNothing);
      }
      await t.pump(const Duration(milliseconds: 145));
      expect(h.callsFor('files'), ['paper']);
      await t.pumpAndSettle();
      expect(find.text('paper.txt', findRichText: true), findsOneWidget);
    },
  );

  testWidgets('page navigation is clamped and keeps the query editable', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start();
    await h.search('file paper');
    await h.key(LogicalKeyboardKey.pageDown);
    await h.key(LogicalKeyboardKey.pageDown);
    await h.key(LogicalKeyboardKey.enter);
    expect(h.callsFor('launch'), ['file:3']);
    await h.key(LogicalKeyboardKey.pageUp);
    await h.key(LogicalKeyboardKey.enter);
    expect(h.callsFor('launch'), ['file:3', 'file:1']);
  });

  testWidgets(
    'edit during file search, repeat Backspace, Delete, select all and clear',
    (t) async {
      final h = _Harness(t);
      await h.start();
      final field = t.widget<TextField>(find.byType(TextField));
      final c = field.controller!;
      await h.search('oldquery');
      expect(h.callsFor('files'), ['oldquery']);
      await t.sendKeyDownEvent(LogicalKeyboardKey.backspace);
      await t.sendKeyRepeatEvent(LogicalKeyboardKey.backspace);
      await t.sendKeyUpEvent(LogicalKeyboardKey.backspace);
      await t.pump();
      expect(c.text, 'oldque');
      c.selection = const TextSelection.collapsed(offset: 3);
      await h.key(LogicalKeyboardKey.delete);
      expect(c.text, 'oldue');
      h.blocked.complete([]);
      await t.pump();
      expect(c.text, 'oldue');
      await h.key(LogicalKeyboardKey.keyA, ctrl: true);
      await h.key(LogicalKeyboardKey.backspace);
      expect(c.text, isEmpty);
      await h.search('Привіт👩‍💻');
      await h.key(LogicalKeyboardKey.backspace);
      expect(c.text, 'Привіт');
      await h.key(LogicalKeyboardKey.backspace);
      expect(c.text, 'Приві');
      expect(field.focusNode!.hasPrimaryFocus, isTrue);
      await t.pump(const Duration(milliseconds: 500));
    },
  );
  for (final language in ['en', 'uk', 'ru']) {
    testWidgets(
      'detached launcher • keyboard actions, focus and Escape • $language',
      (t) async {
        final h = _Harness(t);
        await h.start(language: language, width: language == 'en' ? 680 : 460);
        expect(h.callsFor('private'), isEmpty);
        expect(h.callsFor('files'), isEmpty);
        await h.search('writer');
        expect(find.text('Example Writer', findRichText: true), findsOneWidget);
        await h.key(LogicalKeyboardKey.keyK, ctrl: true);
        final copy = tr('Копировать название', 'Copy name', 'Скопіювати назву');
        expect(find.text(copy), findsOneWidget);
        await h.key(LogicalKeyboardKey.escape);
        expect(find.text(copy), findsNothing);
        expect(h.closes, 0);
        await h.key(LogicalKeyboardKey.enter);
        expect(h.callsFor('launch'), ['app:writer']);
        expect(h.closes, 1);
      },
    );
  }

  testWidgets('calculator result is copied without a file or private query', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start();
    await h.custom.setPermissions(notes: true, clipboard: true);
    await h.search('2 + 3 * 7');
    expect(find.text('23'), findsOneWidget);
    expect(h.callsFor('private'), isEmpty);
    expect(h.callsFor('files'), isEmpty);
    await h.key(LogicalKeyboardKey.enter);
    expect(h.copies, ['23']);
    expect(h.closes, 1);
  });

  testWidgets(
    'file mode strips its prefix, allows Copy path and never opens a restricted result',
    (t) async {
      final h = _Harness(t);
      await h.start();
      await h.custom.setPermissions(notes: true);
      await h.search('files paper');
      expect(h.callsFor('files'), ['paper']);
      expect(h.callsFor('private'), isEmpty);
      expect(find.text('paper.txt', findRichText: true), findsOneWidget);
      expect(find.text('paper folder', findRichText: true), findsOneWidget);
      await h.key(LogicalKeyboardKey.keyK, ctrl: true);
      expect(find.text('Show in folder'), findsOneWidget);
      await t.tap(find.text('Copy path'));
      await t.pump();
      expect(h.copies, [r'C:\Example\paper.txt']);
      await h.search('file paper');
      await h.key(LogicalKeyboardKey.arrowDown);
      await h.key(LogicalKeyboardKey.enter);
      expect(h.callsFor('reveal'), ['file:2']);
      expect(h.callsFor('launch'), isEmpty);
    },
  );

  testWidgets(
    'no private lookup before opt-in, Ctrl+, opens both switches, query minimum applies',
    (t) async {
      final h = _Harness(t);
      await h.start();
      await h.search('personal');
      expect(h.callsFor('private'), isEmpty);
      await h.key(LogicalKeyboardKey.comma, ctrl: true);
      expect(find.byType(Switch), findsNWidgets(2));
      await t.tap(find.byType(Switch).first);
      await t.pumpAndSettle();
      expect(h.custom.notes, isTrue);
      expect(h.custom.clipboard, isFalse);
      await h.key(LogicalKeyboardKey.escape);
      // Fast results no longer keep the frame scheduler alive with a spinner.
      await t.pump(const Duration(milliseconds: 160));
      await t.pumpAndSettle();
      expect(h.callsFor('private'), ['personal']);
      h.calls.clear();
      await h.search('x');
      expect(h.callsFor('private'), isEmpty);
      await h.search('sample');
      expect(h.callsFor('private'), ['sample']);
      expect(find.text('Synthetic note'), findsOneWidget);
      expect(find.text('Synthetic clip'), findsNothing);
      await h.key(LogicalKeyboardKey.enter);
      expect(h.callsFor('copyPrivate'), ['note:1']);
      expect(h.closes, 1);
    },
  );

  testWidgets('revoking one permission removes only its results', (t) async {
    final h = _Harness(t);
    await h.start();
    await h.custom.setPermissions(notes: true, clipboard: true);
    await h.search('examplequery');
    expect(find.text('Synthetic note'), findsOneWidget);
    expect(find.text('Synthetic clip'), findsOneWidget);
    await h.custom.setPermissions(notes: false);
    await t.pump();
    expect(find.text('Synthetic note'), findsNothing);
    expect(find.text('Synthetic clip'), findsOneWidget);
    await h.key(LogicalKeyboardKey.enter);
    expect(h.callsFor('copyPrivate'), ['clip:1']);
  });

  testWidgets('a delayed file result cannot overwrite the current query', (
    t,
  ) async {
    final h = _Harness(t);
    await h.start();
    await h.search('file oldquery');
    await h.search('file paper');
    h.blocked.complete([
      {'id': 'file:old', 'name': 'stale.txt', 'path': r'C:\Example\stale.txt'},
    ]);
    await t.pumpAndSettle();
    expect(find.text('paper.txt', findRichText: true), findsOneWidget);
    expect(find.text('stale.txt', findRichText: true), findsNothing);
  });
}
