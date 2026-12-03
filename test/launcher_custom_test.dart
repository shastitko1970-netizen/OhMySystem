import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/l10n.dart';
import 'package:island_bot/launcher.dart';
import 'package:island_bot/launcher_custom.dart';
import 'package:island_bot/preferences.dart';

String manifest(String action) => jsonEncode({
  'version': 1,
  'name': 'Writer',
  'commands': [
    {'title': 'Notes', 'target': action},
    {'title': 'Web', 'target': 'https://example.org/path'},
  ],
});

void main() {
  late Directory dir;
  late LauncherCustom custom;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('oms-launcher-');
    custom = LauncherCustom(directory: dir);
    await custom.load();
  });
  tearDown(() async {
    uiLanguage = 'en';
    custom.dispose();
    await dir.delete(recursive: true);
  });

  test(
    'permissions default off, persist independently and fail closed',
    () async {
      expect(custom.ready, isTrue);
      Future<({bool notes, bool clipboard})> flags() =>
          LauncherCustom.permissions(directory: dir);
      expect(await flags(), (notes: false, clipboard: false));
      await custom.setPermissions(notes: true);
      expect(await flags(), (notes: true, clipboard: false));
      await custom.setPermissions(clipboard: true, notes: false);
      await custom.load();
      expect(await flags(), (notes: false, clipboard: true));
      expect(custom.notes, isFalse);
      expect(custom.clipboard, isTrue);
      await File.fromUri(dir.uri.resolve('launcher.json'))
          .writeAsString('broken');
      await custom.load();
      expect(custom.ready, isFalse);
      expect(custom.clipboard, isFalse);
      expect(await flags(), (notes: false, clipboard: false));
      await expectLater(
        custom.put('demo', 'notes'),
        throwsA(isA<FileSystemException>()),
      );
    },
  );

  test(
    'local app, quicklink and command aliases survive restart and edits',
    () async {
      await custom.put('work', 'app:Example.App');
      await custom.put('website', 'https://example.org/home');
      await custom.put('note', 'notes');
      await custom.load();
      expect(custom.entries.map((e) => custom.target(e.id)), [
        'app:Example.App',
        'https://example.org/home',
        'notes',
      ]);
      expect(
        rankCommands(custom.entries, 'example.org', []).single.title,
        'website',
      );
      await custom.put('Timer', 'timer25', index: 0);
      await custom.remove(1);
      expect(custom.entries.map((e) => e.title), ['Timer', 'note']);
      await expectLater(custom.put('TIMER', 'notes'), throwsFormatException);
      await expectLater(
        custom.put('secret', 'https://user:pw@example.org/'),
        throwsFormatException,
      );
      expect(custom.entries.length, 2);
    },
  );

  test('an imported pack is atomic, cannot launch app IDs or modify privacy, can be disabled and removed', () async {
    for (final target in [
      'file:///C:/example',
      'app:Example.App',
      'https://u:p@host/',
      'cmd.exe',
      'bogus',
      'custom:a',
      'data:text/plain,a',
    ]) {
      await expectLater(
        custom.install(manifest(target)),
        throwsFormatException,
      );
    }
    await expectLater(
      custom.install(manifest('notes').replaceFirst('{', '{"clipboard":true,')),
      throwsFormatException,
    );
    expect(custom.entries, isEmpty);
    await custom.install(manifest('notes'));
    final id = custom.entries.first.id;
    expect(custom.target(id), 'notes');
    expect(rankCommands(custom.entries, 'writer', []).length, 2);
    await custom.enable(0, false);
    await custom.load();
    expect(custom.entries, isEmpty);
    expect(custom.target(id), isNull);
    await custom.enable(0, true);
    expect(custom.target(id), 'notes');
    expect(custom.clipboard, isFalse);
    await custom.remove(0);
    await custom.load();
    expect(custom.entries, isEmpty);
  });

  for (final language in ['en', 'uk', 'ru']) {
    testWidgets('management on a 460px panel • $language', (t) async {
      uiLanguage = language;
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 460,
              height: 435,
              child: CustomPanel(
                controller: custom,
                targets: commands('Codex', true),
                colors: const IslandColors(),
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(Switch), findsNWidgets(2));
      await t.tap(find.byIcon(Icons.extension_outlined));
      await t.pumpAndSettle();
      await t.tap(
        find.text(tr('Вставить пример', 'Use example', 'Вставити приклад')),
      );
      await t.pumpAndSettle();
      await t.tap(find.text(tr('Проверить', 'Review', 'Перевірити')));
      await t.pumpAndSettle();
      expect(find.text('Writing desk'), findsOneWidget);
      expect(find.text('https://www.wiktionary.org/'), findsOneWidget);
      expect(custom.entries, isEmpty);
    });
  }
}
