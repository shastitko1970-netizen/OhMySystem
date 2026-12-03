import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/island_storage.dart';
import 'package:island_bot/notebook.dart';
import 'package:island_bot/pocket.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  late Directory root, local, destination;
  late IslandStorage storage;
  late NotebookStore notebook;
  late Pocket pocket;
  late File first, second;
  const note = NotebookEntry(
    id: 'one',
    title: 'Идея',
    body: 'Важный текст',
    pinned: true,
  );
  const link = NotebookEntry(
    id: 'two',
    title: 'Ссылка',
    body: '',
    link: 'https://example.org/',
  );

  File at(Directory dir, String relative) =>
      File.fromUri(dir.uri.resolve(relative));
  Directory folder(String name) => Directory.fromUri(root.uri.resolve(name));

  setUp(() async {
    root = await Directory.systemTemp.createTemp('island-storage-');
    local = folder('profile');
    destination = await folder('chosen').create();
    storage = IslandStorage(local: local);
    pocket = Pocket(storage: storage);
    notebook = NotebookStore(storage: storage);
    first = at(root, 'one/notes.txt');
    second = at(root, 'two/notes.txt');
    await first.create(recursive: true);
    await second.create(recursive: true);
    await first.writeAsString('first');
    await second.writeAsString('second');
    await storage.initialize();
  });
  tearDown(() async {
    await pocket.flush();
    pocket.dispose();
    storage.dispose();
    await root.delete(recursive: true);
  });

  testWidgets(
    'compact save action creates a durable copy and shows its status',
    (tester) async {
      await tester.runAsync(() => pocket.add([first.path]));
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Center(
              child: SizedBox(
                width: 468,
                height: 385,
                child: PocketPanel(
                  pocket: pocket,
                  colors: const IslandColors(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Сохранить'));
        await pocket.flush();
      });
      await tester.pumpAndSettle();
      expect(find.textContaining('Сохранено  ·'), findsOneWidget);
      expect(find.text('Сохранить'), findsNothing);
      expect(pocket.items.single.saved, isTrue);
      expect(
        await tester.runAsync(
          () => File(pocket.items.single.path).readAsString(),
        ),
        'first',
      );
    },
  );

  test('only explicit copies survive restart, removal keeps bytes and undo restores index', () async {
    await pocket.add([first.path, second.path]);
    expect(await local.exists(), isFalse);
    pocket.choose(first.path);
    await pocket.save();
    final copy = pocket.items.singleWhere((f) => f.saved);
    expect(copy.path, isNot(first.path));
    expect(pocket.selected, {copy.path});
    await first.writeAsString('source changed');
    expect(await File(copy.path).readAsString(), 'first');
    pocket.remove([copy.path]);
    await pocket.flush();
    expect(await storage.savedFiles(), isEmpty);
    expect(await File(copy.path).readAsString(), 'first');
    pocket.undo();
    await pocket.flush();
    final restarted = Pocket(storage: IslandStorage(local: local));
    addTearDown(restarted.dispose);
    await restarted.restore();
    expect(restarted.items.single.path, copy.path);
    expect(restarted.items.single.saved, isTrue);
    expect(await first.readAsString(), 'source changed');
    expect(await second.readAsString(), 'second');
  });

  test(
    'names collide without overwriting files, including user-owned files',
    () async {
      final occupied = at(local, 'Files/notes.txt');
      await occupied.create(recursive: true);
      await occupied.writeAsString('mine');
      await pocket.add([first.path, second.path]);
      await pocket.save();
      expect(pocket.items.map((e) => e.name), [
        'notes (2).txt',
        'notes (3).txt',
      ]);
      expect(await occupied.readAsString(), 'mine');
      expect(await File(pocket.items.first.path).readAsString(), 'second');
      expect(await File(pocket.items.last.path).readAsString(), 'first');
      await pocket.save();
      expect(await storage.savedFiles(), hasLength(2));
    },
  );

  test('failed batch retains temporary references and removes only its partial copies', () async {
    await pocket.add([first.path, second.path]);
    await first.delete();
    await pocket.save();
    expect(pocket.items.every((e) => !e.saved), isTrue);
    expect(await storage.savedFiles(), isEmpty);
    expect(await at(local, 'Files/notes.txt').exists(), isFalse);
    expect(await second.readAsString(), 'second');
  });

  test('migration isolates files and notes from app data, preserves originals and resumes on restart', () async {
    final occupied = at(destination, 'IslandBot/notebook.json');
    await occupied.create(recursive: true);
    await occupied.writeAsString('unrelated');
    await notebook.save([note]);
    await at(local, 'clipboard.vault').writeAsString('must remain local');
    final special = File.fromUri(root.uri.resolve('фото%23%25.png'));
    await special.writeAsBytes([10, 32, 6, 0, 255]);
    await pocket.add([first.path, special.path]);
    pocket.choose(special.path);
    await pocket.save();
    final oldPath = pocket.items.first.path;
    final changed = pocket.changeFolder(destination.path);
    final queued = notebook.save([note, link]);
    expect(await changed, isTrue);
    await queued;
    final dir = Directory(storage.path);
    expect(
      dir.uri.pathSegments.where((s) => s.isNotEmpty).last,
      'IslandBot (2)',
    );
    expect(await occupied.readAsString(), 'unrelated');
    expect(await at(dir, 'clipboard.vault').exists(), isFalse);
    expect(await at(dir, 'storage.json').exists(), isFalse);
    expect(
      await at(local, 'clipboard.vault').readAsString(),
      'must remain local',
    );
    expect(await NotebookStore(directory: local).load(), hasLength(1));
    expect(pocket.items.last.path, first.path);
    expect(pocket.items.first.path, isNot(oldPath));
    expect(pocket.selected, {pocket.items.first.path});
    expect(await File(oldPath).readAsBytes(), await special.readAsBytes());
    expect(
      await File(pocket.items.first.path).readAsBytes(),
      await special.readAsBytes(),
    );
    final reopened = IslandStorage(local: local);
    final notes = await NotebookStore(storage: reopened).load();
    expect(notes.first.pinned, isTrue);
    expect(notes.last.link, link.link);
    expect(reopened.path, dir.path);
    expect((await reopened.savedFiles()).single.path, pocket.items.first.path);
  });

  test('missing managed file rolls back a migration and leaves active notes unchanged', () async {
    await notebook.save([note]);
    await pocket.add([first.path, second.path]);
    await pocket.save();
    await File(pocket.items.last.path).delete();
    expect(await pocket.changeFolder(destination.path), isFalse);
    expect(storage.path, local.path);
    expect(await destination.list().isEmpty, isTrue);
    expect(await at(local, 'storage.json').exists(), isFalse);
    expect((await notebook.load()).single.body, note.body);
    expect(await first.readAsString(), 'first');
    expect(await second.readAsString(), 'second');
  });

  test(
    'unavailable target never silently falls back to the old notebook',
    () async {
      await notebook.save([note]);
      expect(await pocket.changeFolder(destination.path), isTrue);
      await Directory(storage.path).rename(folder('offline').path);
      final reopened = NotebookStore(storage: IslandStorage(local: local));
      await expectLater(reopened.load(), throwsA(isA<FileSystemException>()));
      await expectLater(
        reopened.save([link]),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        (await NotebookStore(directory: local).load()).single.body,
        note.body,
      );
    },
  );

  test(
    'malformed index cannot import an unrelated path or overwrite current data',
    () async {
      final index = at(local, 'pocket.json');
      await index.create(recursive: true);
      final invalid = jsonEncode({
        'version': 1,
        'files': ['../other.txt'],
      });
      await index.writeAsString(invalid);
      await pocket.restore();
      expect(pocket.items, isEmpty);
      expect(pocket.message, isNotNull);
      await pocket.add([first.path]);
      await pocket.save();
      expect(await index.readAsString(), invalid);
      expect(await pocket.changeFolder(destination.path), isFalse);
      expect(await destination.list().isEmpty, isTrue);
    },
  );
}
