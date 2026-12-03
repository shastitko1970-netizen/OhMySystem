import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/clipboard_history.dart';
import 'package:island_bot/clipboard_panel.dart';
import 'package:island_bot/history_store.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

class _MemoryStore extends HistoryStore {
  _MemoryStore() : super('test');
  Object? snapshot;
  @override
  Future<void> write(Object value) async => snapshot = value;
  @override
  Future<Object?> read() async => snapshot;
  @override
  Future<void> clear() async => snapshot = null;
}

void main() {
  setUp(() => uiLanguage = 'ru');
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ClipboardHistory history;
  late _MemoryStore store;
  late ValueNotifier<int> request;
  late List<MethodCall> writes;
  late String pasteResult;
  late int pasted;

  setUp(() {
    store = _MemoryStore();
    history = ClipboardHistory(onOpen: () {}, store: store);
    request = ValueNotifier(0);
    pasted = 0;
    writes = [];
    pasteResult = 'pasted';
    messenger.setMockMethodCallHandler(clipboardChannel, (call) async {
      if (call.method == 'copy' || call.method == 'paste') writes.add(call);
      return switch (call.method) {
        'enable' => true,
        'targetName' => 'Editor.exe',
        'paste' => pasteResult,
        'copy' => 'copied',
        _ => null,
      };
    });
  });

  tearDown(() {
    history.dispose();
    request.dispose();
    messenger.setMockMethodCallHandler(clipboardChannel, null);
  });

  Future<void> emit(Map<String, Object> data) async {
    await messenger.handlePlatformMessage(
      clipboardChannel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('item', data)),
      (_) {},
    );
  }

  Future<void> text(String value) => emit({'kind': 'text', 'text': value});

  Future<void> mount(
    WidgetTester tester, {
    bool enabled = true,
    double width = 468,
    List<String> seed = const [],
  }) async {
    await history.start(enabled);
    for (final value in seed) {
      await text(value);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: width,
              height: 385,
              child: ClipboardPanel(
                history: history,
                colors: const IslandColors(),
                active: true,
                request: request,
                onPasted: () => pasted++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  for (final width in [468.0, 780.0]) {
    testWidgets('storage opt-in, revoke and re-enable at $width', (
      tester,
    ) async {
      await mount(tester, enabled: false, width: width);
      expect(history.persistent, isFalse);
      await tap(tester, find.text('Сохранять на диске'));
      expect(find.textContaining('DPAPI'), findsOneWidget);
      expect(history.enabled, isFalse);
      await tap(tester, find.text('Включить историю'));
      expect(history.persistent, isTrue);
      await text('remember this');
      await tester.pumpAndSettle();
      expect(store.snapshot, isNotNull);
      expect(
        tester.getSize(find.byType(ListView)).width,
        width == 468 ? 190 : 300,
      );
      await tap(tester, find.text('На диске'));
      await tap(tester, find.text('Отмена'));
      expect(history.persistent, isTrue);
      await tap(tester, find.text('На диске'));
      await tap(tester, find.text('Удалить с диска'));
      expect(store.snapshot, isNull);
      expect(history.items.single.text, 'remember this');
      await tap(tester, find.text('В памяти'));
      expect(find.textContaining('DPAPI'), findsOneWidget);
      await tap(tester, find.text('Сохранять'));
      expect(store.snapshot, isNotNull);
      expect(find.text('На диске'), findsOneWidget);
    });
  }

  testWidgets(
    'hotkey reopens the latest copies without old filters and search',
    (tester) async {
      await mount(tester, seed: ['another item']);
      await tester.enterText(find.byType(TextField), 'missing');
      await tester.pumpAndSettle();
      await emit({
        'kind': 'text',
        'source': 'Telegram.exe',
        'text': 'новое сообщение',
      });
      request.value++;
      await tester.pumpAndSettle();
      expect(find.text('новое сообщение'), findsWidgets);
      expect(find.text('missing'), findsNothing);
      await text('password=private');
      await tester.pumpAndSettle();
      expect(find.text('Копия пропущена фильтром'), findsOneWidget);
      expect(history.items.length, 2);
    },
  );
  testWidgets('opt in, pause capture, resume and confirm erasure', (
    tester,
  ) async {
    await mount(tester, enabled: false);
    expect(find.byType(TextField), findsNothing);
    await tap(tester, find.text('Включить историю'));
    await tap(tester, find.byTooltip('Пауза записи'));
    await text('ignored');
    await tap(tester, find.byTooltip('Продолжить запись'));
    await text('visible');
    await tester.pumpAndSettle();
    expect(find.text('ignored'), findsNothing);
    expect(find.text('visible'), findsWidgets);
    await tap(tester, find.byTooltip('Выключить историю'));
    expect(history.items, isNotEmpty);
    await tap(tester, find.text('Выключить'));
    expect(history.items, isEmpty);
    expect(find.text('Включить историю'), findsOneWidget);
  });

  testWidgets('search and type filters intersect, preview expands and closes', (
    tester,
  ) async {
    const code = 'def greet():\n    return "morning"';
    const link = 'https://example.org/morning';
    await mount(tester, seed: [code, link, 'unrelated']);
    await tester.enterText(find.byType(TextField), 'MORNING');
    await tester.pumpAndSettle();
    expect(find.text('unrelated'), findsNothing);
    await tap(tester, find.text('Код').first);
    expect(find.text(code, findRichText: true), findsWidgets);
    expect(find.text(link), findsNothing);
    await tap(tester, find.byTooltip('Развернуть превью'));
    expect(find.byType(ListView), findsNothing);
    await tap(tester, find.byTooltip('К списку'));
    await tap(tester, find.text('Ссылки').first);
    expect(find.text('example.org'), findsWidgets);
    expect(find.text(link), findsWidgets);
    await tester.enterText(find.byType(TextField), 'unrelated');
    await tester.pumpAndSettle();
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await tap(tester, find.byTooltip('Очистить поиск'));
    expect(find.text(link), findsWidgets);
  });

  testWidgets('shows PNG, file paths and RGB previews at island size', (
    tester,
  ) async {
    await mount(tester, seed: ['#123456']);
    expect(find.text('RGB  18  52  86'), findsOneWidget);
    const file = r'C:\Temp\photo.png';
    await emit({
      'kind': 'files',
      'paths': [file],
    });
    await emit({
      'kind': 'image',
      'width': 1,
      'height': 1,
      'bytes': base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    });
    await tester.pumpAndSettle();
    await tap(tester, find.text('Фото').first);
    expect(find.byType(Image), findsNWidgets(2));
    await tap(tester, find.text('Файлы').first);
    expect(find.text(file), findsOneWidget);
    await tap(tester, find.text('Копировать'));
    expect(writes.single.method, 'copy');
    expect(writes.single.arguments, {
      'kind': 'files',
      'paths': [file],
    });
    expect(pasted, 0);
  });

  testWidgets('pin filter, delete and undo retain pins through clear', (
    tester,
  ) async {
    await mount(tester, seed: ['first', 'keep']);
    await tap(tester, find.byTooltip('Закрепить'));
    await tap(tester, find.byTooltip('Только закреплённые'));
    expect(find.text('first'), findsNothing);
    await tap(tester, find.byTooltip('Удалить запись'));
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await tap(tester, find.byTooltip('Вернуть запись'));
    expect(find.byTooltip('Открепить'), findsOneWidget);
    await tap(tester, find.byTooltip('Очистить историю'));
    await tap(tester, find.text('Очистить'));
    expect(history.items.single.text, 'keep');
    expect(history.items.single.pinned, isTrue);
  });

  testWidgets('search autofocus routes arrows and Enter to the selected item', (
    tester,
  ) async {
    await mount(tester, seed: ['oldest', 'middle', 'newest']);
    expect(find.text('Вставка в Editor'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
      isTrue,
    );
    for (final key in [
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.enter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }
    expect(writes.single.method, 'paste');
    expect(writes.single.arguments, {'kind': 'text', 'text': 'middle'});
    expect(pasted, 1);
  });

  testWidgets(
    'keyboard selection scrolls and Ctrl+Enter copies without pasting',
    (tester) async {
      await mount(tester, seed: List.generate(15, (i) => 'row $i'));
      for (var i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      expect(find.text('row 4').hitTestable(), findsNWidgets(2));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(writes.single.method, 'copy');
      expect(writes.single.arguments, {'kind': 'text', 'text': 'row 4'});
      expect(pasted, 0);
    },
  );

  testWidgets(
    'double tap uses the tapped row, copy fallback keeps the island open',
    (tester) async {
      await mount(tester, seed: ['older', 'latest']);
      pasteResult = 'copied';
      final row = find.text('older');
      await tester.tap(row);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(writes.single.method, 'paste');
      expect(writes.single.arguments, {'kind': 'text', 'text': 'older'});
      expect(pasted, 0);
      expect(find.textContaining('Ctrl+V'), findsOneWidget);
    },
  );
}
