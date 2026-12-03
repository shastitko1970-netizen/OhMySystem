import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/notebook.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

const _note = NotebookEntry(
  id: 'note',
  title: 'Планы',
  body: 'Прогулка в парке',
);
const _link = NotebookEntry(
  id: 'link',
  title: 'Документы',
  body: 'Избранное',
  link: 'https://example.org/doc?a=1&b=2',
);

class _Memory extends NotebookStore {
  _Memory([this.entries = const []]);
  List<NotebookEntry> entries;
  bool fail = false;
  Completer<void>? delay;
  @override
  Future<List<NotebookEntry>> load() async => List.of(entries);
  @override
  Future<void> save(List<NotebookEntry> next) async {
    if (delay != null) await delay!.future;
    if (fail) throw const FileSystemException();
    entries = List.of(next);
  }
}

Future<void> _mount(
  WidgetTester t,
  _Memory memory, {
  bool reduced = false,
  Future<void> Function(Uri)? open,
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Center(
          child: SizedBox(
            width: 468,
            height: 385,
            child: Notebook(
              colors: const IslandColors(),
              store: memory,
              openUrl: open,
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder finder) async {
  await t.tap(finder);
  await t.pumpAndSettle();
}

void main() {
  setUp(() => uiLanguage = 'ru');
  testWidgets('manual Dots handoff copies a note but sends no data in the URL', (t) async {
    final opened = <Uri>[];
    final copies = <String>[];
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copies.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await _mount(t, _Memory([_note]), open: (u) async => opened.add(u));
    await _tap(t, find.byTooltip('Копировать и открыть…'));
    expect(copies, isEmpty);
    expect(opened, isEmpty);
    await _tap(t, find.text('Копировать и открыть ChatGPT Dots'));
    expect(copies, [_note.copyText]);
    expect(opened.single.toString(), 'https://chatgpt.com/dots');
    await t.pump(const Duration(seconds: 4));
  });
  testWidgets(
    'new draft survives panel disposal in memory, explicit back discards it',
    (t) async {
      final store = _Memory();
      await _mount(t, store);
      await _tap(t, find.text('Заметка'));
      await t.enterText(find.byType(TextField).first, 'Мой план');
      await t.enterText(
        find.byType(TextField).last,
        'Первая строка\nВторая строка ',
      );
      await _tap(t, find.byTooltip('Закрепить'));
      await t.pumpWidget(const SizedBox.shrink());
      expect(store.entries, isEmpty);
      await _mount(t, store);
      expect(find.text('Мой план'), findsOneWidget);
      expect(find.text('Первая строка\nВторая строка '), findsOneWidget);
      expect(find.byTooltip('Открепить'), findsOneWidget);
      await _tap(t, find.byTooltip('Назад без сохранения'));
      await t.pumpWidget(const SizedBox.shrink());
      await _mount(t, store);
      expect(find.text('Новая заметка'), findsNothing);
      expect(find.text('Мой план'), findsNothing);
      expect(store.entries, isEmpty);
    },
  );

  testWidgets(
    'failed link edit restores its ID, successful save clears the draft',
    (t) async {
      final store = _Memory([_link])..fail = true;
      await _mount(t, store);
      await _tap(t, find.byTooltip('Изменить'));
      await t.enterText(
        find.byType(TextField).first,
        'https://example.org/new',
      );
      await _tap(t, find.text('Сохранить'));
      await t.pumpWidget(const SizedBox.shrink());
      await _mount(t, store);
      expect(find.text('Изменить ссылку'), findsOneWidget);
      expect(find.text('https://example.org/new'), findsOneWidget);
      store.fail = false;
      await _tap(t, find.text('Сохранить'));
      expect(store.entries.single.id, _link.id);
      expect(store.entries.single.link, 'https://example.org/new');
      await t.pumpWidget(const SizedBox.shrink());
      await _mount(t, store);
      expect(find.text('Изменить ссылку'), findsNothing);
      expect(find.text('Документы'), findsOneWidget);
    },
  );

  testWidgets(
    'successful pending save cannot resurrect a draft after switching tabs',
    (t) async {
      final store = _Memory()..delay = Completer<void>();
      await _mount(t, store);
      await _tap(t, find.text('Заметка'));
      await t.enterText(find.byType(TextField).last, 'Финальная версия');
      await t.pump();
      await t.tap(find.text('Сохранить'));
      await t.pumpWidget(const SizedBox.shrink());
      store.delay!.complete();
      await _mount(t, store);
      expect(find.text('Новая заметка'), findsNothing);
      expect(store.entries.single.body, 'Финальная версия');
      expect(find.text('Финальная версия'), findsOneWidget);
    },
  );

  test('only absolute HTTP(S) links without credentials are accepted', () {
    for (final invalid in [
      '',
      'file:///C:/folder',
      'mailto:a@example.org',
      'data:text/plain,test',
      'https:example.org',
      'https://',
      'https://user@example.org',
      'https://site.test:65536',
      'https://a.test/with spaces',
      'https://example.org/"',
      'https://example.org/\u0000test',
      r'https://test.org\path',
    ]) {
      expect(notebookWebUri(invalid), isNull, reason: invalid);
    }
    expect(notebookWebUri(' http://localhost:8000/a?q=x#id ')?.port, 8000);
    expect(notebookWebUri(_link.link)?.toString(), _link.link);
  });

  test('local notebook creates and replaces one JSON file and protects unreadable data', () async {
    final root = await Directory.systemTemp.createTemp('island-notebook-');
    addTearDown(() => root.delete(recursive: true));
    final folder = Directory.fromUri(root.uri.resolve('child/'));
    final store = NotebookStore(directory: folder);
    expect(await store.load(), isEmpty);
    expect(await folder.exists(), isFalse);
    await store.save([_note]);
    await store.save([_link, _note.pin()]);
    final read = await store.load();
    expect(read.first.link, _link.link);
    expect(read.last.pinned, isTrue);
    expect(read.last.body, _note.body);
    final file = File.fromUri(folder.uri.resolve('notebook.json'));
    expect(await folder.list().map((item) => item.path).toList(), [file.path]);
    await file.writeAsString('{"version":9001,"entries":[]}');
    await expectLater(store.load(), throwsFormatException);
    expect(await file.readAsString(), '{"version":9001,"entries":[]}');
  });

  testWidgets('create, edit, pin, search, delete and restore a note', (
    t,
  ) async {
    final store = _Memory();
    await _mount(t, store);
    await _tap(t, find.text('Заметка'));
    await t.enterText(find.byType(TextField).first, 'Поездка');
    await t.enterText(find.byType(TextField).last, 'Проверить расписание');
    await t.pump();
    await _tap(t, find.text('Сохранить'));
    expect(store.entries.single.title, 'Поездка');
    await _tap(t, find.byTooltip('Закрепить'));
    expect(store.entries.single.pinned, isTrue);
    await _tap(t, find.byTooltip('Изменить'));
    await t.enterText(find.byType(TextField).last, 'Билеты на поезд');
    await t.pump();
    await _tap(t, find.text('Сохранить'));
    expect(store.entries.single.pinned, isTrue);
    expect(store.entries.single.body, 'Билеты на поезд');
    await t.enterText(find.byType(TextField), 'ТЕАТР');
    await t.pump();
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'БИЛЕТЫ');
    await t.pump();
    expect(find.text('Поездка'), findsOneWidget);
    await _tap(t, find.byTooltip('Удалить'));
    expect(store.entries, isEmpty);
    await _tap(t, find.text('Отменить'));
    expect(store.entries.single.title, 'Поездка');
    expect(store.entries.single.pinned, isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'links open or copy only by explicit action and filter independently',
    (t) async {
      final store = _Memory([_note.pin()]);
      final opened = <Uri>[], copied = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData')
          copied.add(call.arguments['text']);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _mount(
        t,
        store,
        reduced: true,
        open: (url) async => opened.add(url),
      );
      await _tap(t, find.text('Ссылка'));
      await t.enterText(find.byType(TextField).first, 'file:///C:/path');
      await t.pump();
      await _tap(t, find.text('Сохранить'));
      expect(store.entries, hasLength(1));
      await t.enterText(find.byType(TextField).first, _link.link);
      await t.enterText(find.byType(TextField).at(1), 'Документы');
      await t.pump();
      await _tap(t, find.text('Сохранить'));
      expect(
        t.getTopLeft(find.text('Планы')).dy,
        lessThan(t.getTopLeft(find.text('Документы')).dy),
      );
      await _tap(t, find.text('Ссылки'));
      expect(find.text('Планы'), findsNothing);
      expect(opened, isEmpty);
      expect(copied, isEmpty);
      await _tap(t, find.byTooltip('Копировать'));
      expect(copied, [_link.link]);
      expect(opened, isEmpty);
      await _tap(t, find.byTooltip('Открыть в браузере'));
      expect(opened.single.toString(), _link.link);
      await _tap(t, find.text('Заметки'));
      expect(find.text('Планы'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('failed writes leave the editor and existing records intact', (
    t,
  ) async {
    final store = _Memory([_note])..fail = true;
    await _mount(t, store);
    await _tap(t, find.byTooltip('Удалить'));
    expect(find.text('Планы'), findsOneWidget);
    expect(find.text('Отменить'), findsNothing);
    await _tap(t, find.byTooltip('Изменить'));
    await t.enterText(find.byType(TextField).last, 'Обновлённая запись');
    await t.pump();
    await _tap(t, find.text('Сохранить'));
    expect(find.textContaining('Не удалось сохранить'), findsOneWidget);
    expect(find.text('Обновлённая запись'), findsOneWidget);
    expect(store.entries.single.body, _note.body);
    store.fail = false;
    await _tap(t, find.text('Сохранить'));
    expect(store.entries.single.body, 'Обновлённая запись');
  });
}
