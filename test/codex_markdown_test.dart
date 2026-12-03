import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/codex_markdown.dart';
import 'package:island_bot/codex_project_image.dart';
import 'package:island_bot/codex_thread.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/session_board.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  const colors = IslandColors();
  const id = 'aaaaaaaa-0000-0000-0000-000000000001';
  const png =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
  Widget view(Widget child) => MaterialApp(
    home: Material(
      child: Center(
        child: SizedBox(
          width: 322,
          height: 240,
          child: SingleChildScrollView(child: child),
        ),
      ),
    ),
  );

  testWidgets(
    'compact and full answers render headings, nested lists, code and tables',
    (t) async {
      for (final compact in [true, false]) {
        await t.pumpWidget(
          view(
            CodexMarkdown(
              colors: colors,
              compact: compact,
              text: '''## Сводка

- **Готово** и `x < 3`
  - Вложенный шаг
- Проверка

> Заметка

~~~dart
print("Вывод");
~~~

| A | B |
|--|--|
| 1 | 2 |
''',
            ),
          ),
        );
        await t.pump();
        expect(find.text('Сводка'), findsOneWidget);
        expect(find.text('Готово и x < 3'), findsOneWidget);
        expect(find.text('Вложенный шаг'), findsOneWidget);
        expect(find.text('print("Вывод");'), findsOneWidget);
        expect(find.text('Заметка'), findsOneWidget);
        expect(find.text('A'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'web links need a click and image URLs and other schemes stay inert',
    (t) async {
      final links = <Uri>[];
      await t.pumpWidget(
        view(
          CodexMarkdown(
            colors: colors,
            openLink: (url) async {
              links.add(url);
            },
            text:
                '[Сайт](https://example.org/docs) [Запуск](javascript:go) '
                '[Файл](file:///C:/test.exe) [Вход](https://user@example.org/) '
                '![Фото](https://example.org/image.png)',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(CodexProjectImage), findsNothing);
      expect(find.byType(Image), findsNothing);
      expect(find.byType(InkWell), findsOneWidget);
      expect(links, isEmpty);
      await t.tap(find.text('Сайт'));
      await t.pump();
      expect(links.single.toString(), 'https://example.org/docs');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('regular project image links share the four-preview limit', (
    t,
  ) async {
    await t.pumpWidget(
      view(
        const CodexMarkdown(
          colors: colors,
          projectRoot: '',
          text: '[Пример](demo.png) ![Фото](photo.jpg) ![Фото](photo2.jpeg) ![Фото](photo3.jpg) ![Фото](photo4.jpeg)',
        ),
      ),
    );
    expect(find.byType(CodexProjectImage), findsNWidgets(4));
    final image = t.widget<CodexProjectImage>(
      find.byType(CodexProjectImage).first,
    );
    expect(image.source, 'demo.png');
    await t.pumpWidget(const SizedBox());
  });

  test(
    'only bounded local images inside the trusted project are read',
    () async {
      final root = await Directory.systemTemp.createTemp('island-md-');
      addTearDown(() => root.delete(recursive: true));
      final project = await Directory.fromUri(root.uri.resolve('project/'))
          .create();
      final inside = File.fromUri(project.uri.resolve('image.png'));
      await inside.writeAsBytes(base64Decode(png));
      await File.fromUri(root.uri.resolve('outside.png'))
          .writeAsBytes(base64Decode(png));
      Future<Uint8List?> read(String path) =>
          readCodexImage(path, projectRoot: project.path);
      for (final path in [
        'image.png',
        inside.absolute.path,
        inside.uri.toString(),
      ]) {
        expect(await read(path), base64Decode(png), reason: path);
      }
      for (final path in [
        '../outside.png',
        '%2e%2e%2foutside.png',
        'https://example.org/image.png',
        '//remote/image.png',
        'file://otherhost/image.png',
        'image.png:stream.png',
        'test.exe',
      ]) {
        expect(await read(path), isNull, reason: path);
      }
      await inside.writeAsString('not an image');
      expect(await read('image.png'), isNull);
      await inside.writeAsBytes(Uint8List(4 * 1024 * 1024 + 1));
      expect(await read('image.png'), isNull);
    },
  );

  testWidgets(
    'thread lookup and action use the session UUID, never the turn hash',
    (t) async {
      final journal = SessionJournal();
      addTearDown(journal.dispose);
      journal.record(const CodexEvent('turn', CodexPhase.started));
      expect(journal.threadFor('turn'), isNull);
      journal.record(
        const CodexEvent(
          'turn',
          CodexPhase.progress,
          '',
          null,
          true,
          'Demo',
          'Тест',
          null,
          true,
          id,
        ),
      );
      expect(journal.threadFor('turn'), id);
      expect(journal.threadFor(null), isNull);
      final opened = <Uri>[];
      await t.pumpWidget(
        view(
          CodexThreadButton(
            threadId: journal.threadFor('turn')!,
            color: colors.accent,
            openThread: (url) async {
              opened.add(url);
            },
          ),
        ),
      );
      expect(opened, isEmpty);
      await t.tap(find.byTooltip('Открыть чат в Codex'));
      await t.pump();
      expect(opened.single.toString(), 'codex://threads/$id');
    },
  );
}
