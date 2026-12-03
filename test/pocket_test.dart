import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/pocket.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Pocket pocket;
  late File first, second;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  File file(String name) => File.fromUri(root.uri.resolve(name));

  Future<File> make(String name, List<int> bytes) async {
    final f = file(name);
    await f.parent.create(recursive: true);
    return f.writeAsBytes(bytes, flush: true);
  }

  Future<Map<String, List<int>>> unpack(File zip) async {
    final archive = ZipDecoder().decodeBytes(
      await zip.readAsBytes(),
      verify: true,
    );
    return {for (final item in archive) item.name: item.content};
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('island-pocket-test-');
    pocket = Pocket();
    first = await make('alpha/Отчёт.txt', [0, 1, 127, 128, 255]);
    second = await make('beta/отчёт.TXT', [17, 19]);
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(workspaceChannel, null);
    pocket.dispose();
    await root.delete(recursive: true);
  });

  test(
    'Codex uses one file or an explicit selection, never an unselected batch',
    () async {
      final calls = <String>[];
      final batches = <List<String>>[];
      messenger.setMockMethodCallHandler(workspaceChannel, (call) async {
        calls.add(call.method);
        batches.add((call.arguments as List).cast<String>());
        return call.method == 'pasteToCodex'
            ? (calls.length == 1 ? 'copied' : 'pasted')
            : true;
      });
      await pocket.add([first.path]);
      await pocket.transfer(codex: true);
      expect(pocket.message, contains('Ctrl+V'));
      await pocket.add([second.path]);
      await pocket.transfer(codex: true);
      expect(calls, hasLength(1));
      pocket.choose(second.path);
      await pocket.transfer(codex: true);
      expect(pocket.message, contains('без отправки'));
      await pocket.transfer(dragPath: first.path);
      pocket.choose(first.path);
      await pocket.transfer(dragPath: second.path);
      await pocket.transfer();
      expect(calls, [
        'pasteToCodex',
        'pasteToCodex',
        'dragFiles',
        'dragFiles',
        'copyFiles',
      ]);
      expect(batches, [
        [first.path],
        [second.path],
        [first.path],
        [second.path, first.path],
        [second.path, first.path],
      ]);
    },
  );

  test('failed native transfer does not claim a successful paste', () async {
    await pocket.add([first.path]);
    messenger.setMockMethodCallHandler(workspaceChannel, (_) async => 'failed');
    await pocket.transfer(codex: true);
    expect(pocket.message, contains('Не удалось'));
    expect(pocket.transferring, isFalse);
    expect(pocket.items.single.path, first.path);
  });
  group('Pocket ZIP', () {
    test('flat case-insensitive collision handling preserves every byte and extension', () async {
      final reserved = await make('gamma/Отчёт (2).txt', [99]);
      final plain = await make('alpha/README', [32]);
      final other = await make('beta/README', [45]);
      final output = file('Снимок.ZIP');
      await createPocketZip([
        first.path,
        reserved.path,
        second.path,
        plain.path,
        other.path,
      ], output.path);
      expect(await unpack(output), {
        'Отчёт.txt': [0, 1, 127, 128, 255],
        'Отчёт (2).txt': [99],
        'отчёт (3).TXT': [17, 19],
        'README': [32],
        'README (2)': [45],
      });
      expect(await first.readAsBytes(), [0, 1, 127, 128, 255]);
      expect(await second.readAsBytes(), [17, 19]);
    });

    test('refuses to overwrite a pre-existing archive even when it is also an input', () async {
      final old = await make('existing.zip', [100, 200, 33]);
      for (final input in [
        [first.path],
        [old.path],
      ]) {
        await expectLater(
          createPocketZip(input, old.path),
          throwsA(isA<FileSystemException>()),
        );
        expect(await old.readAsBytes(), [100, 200, 33]);
      }
    });

    test(
      'invalid requests and unavailable inputs leave no incomplete output',
      () async {
        final target = file('incomplete.zip');
        await expectLater(
          createPocketZip([], target.path),
          throwsFormatException,
        );
        final wrong = file('wrong.txt');
        await expectLater(
          createPocketZip([first.path], wrong.path),
          throwsFormatException,
        );
        expect(await wrong.exists(), isFalse);
        for (final path in [file('gone.txt').path, root.path, target.path]) {
          await expectLater(
            createPocketZip([first.path, path], target.path),
            throwsA(isA<FileSystemException>()),
          );
          expect(await target.exists(), isFalse);
          expect(await first.readAsBytes(), [0, 1, 127, 128, 255]);
        }
      },
    );

    test(
      'save dialog cancellation, occupied name, selection and whole pocket',
      () async {
        final old = await make('old.zip', [90]);
        final subset = file('subset.zip'), all = file('all.zip');
        final destinations = <String?>[null, old.path, subset.path, all.path];
        final methods = <String>[];
        messenger.setMockMethodCallHandler(workspaceChannel, (call) async {
          methods.add(call.method);
          return destinations.removeAt(0);
        });
        await pocket.archive();
        expect(methods, isEmpty);
        await pocket.add([first.path, second.path]);
        pocket.choose(first.path);
        await pocket.archive();
        expect(pocket.latestZip, isNull);
        expect(pocket.busy, isFalse);
        await pocket.archive();
        expect(await old.readAsBytes(), [90]);
        expect(pocket.message, contains('занято'));
        expect(pocket.busy, isFalse);
        final request = pocket.archive();
        expect(pocket.busy, isTrue);
        await pocket.archive();
        await request;
        expect(pocket.latestZip, subset.path);
        expect((await unpack(subset)).keys, [first.uri.pathSegments.last]);
        pocket.choose(first.path);
        await pocket.archive();
        expect(pocket.latestZip, all.path);
        expect(await unpack(all), hasLength(2));
        expect(pocket.items, hasLength(2));
        expect(methods, List.filled(4, 'saveZip'));
        expect(pocket.busy, isFalse);
      },
    );
  });

  group('Pocket model', () {
    test(
      'accepts only distinct local files and exposes an immutable snapshot',
      () async {
        await pocket.add([
          first.path,
          first.path,
          second.path,
          root.path,
          'relative.txt',
          file('absent.txt').path,
          r'\\share\folder\file',
          '//server/share/file',
        ]);
        final snapshot = pocket.items;
        expect(snapshot.map((e) => e.path), [second.path, first.path]);
        expect(snapshot.first.name, 'отчёт.TXT');
        expect(snapshot.first.bytes, 2);
        expect(snapshot.last.bytes, 5);
        expect(pocket.message, isNotNull);
        expect(() => snapshot.clear(), throwsUnsupportedError);
        pocket.remove([second.path]);
        expect(snapshot, hasLength(2));
        expect(pocket.items, hasLength(1));
      },
    );

    test('removing selected references clears selection and undo never duplicates re-added files', () async {
      await pocket.add([first.path, second.path]);
      pocket.choose(first.path);
      pocket.choose(second.path);
      pocket.choose(second.path);
      expect(pocket.selected, {first.path});
      pocket.remove(pocket.selected);
      expect(pocket.selected, isEmpty);
      expect(pocket.items.single.path, second.path);
      expect(pocket.canUndo, isTrue);
      expect(await first.readAsBytes(), [0, 1, 127, 128, 255]);
      pocket.undo();
      expect(
        pocket.items.map((item) => item.path),
        unorderedEquals([first.path, second.path]),
      );
      expect(pocket.canUndo, isFalse);
      pocket.remove(pocket.items.map((e) => e.path));
      expect(pocket.items, isEmpty);
      await pocket.add([first.path]);
      pocket.undo();
      pocket.undo();
      expect(
        pocket.items.map((item) => item.path),
        unorderedEquals([first.path, second.path]),
      );
      expect(await second.readAsBytes(), [17, 19]);
    });

    test('picker cancellation and a missing source never launch native file operations', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(workspaceChannel, (call) async {
        calls.add(call.method);
        return calls.length == 1 ? null : [first.path, second.path];
      });
      await pocket.pick();
      expect(pocket.items, isEmpty);
      await pocket.pick();
      expect(pocket.items, hasLength(2));
      await pocket.use('reveal', file('missing.txt').path);
      expect(pocket.message, contains('недоступен'));
      expect(calls, ['pickFiles', 'pickFiles']);
    });
  });

  testWidgets(
    'compact pocket lets the user select, remove and restore entries',
    (tester) async {
      await tester.runAsync(() => pocket.add([first.path, second.path]));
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
      expect(find.text('Файлы · 2'), findsOneWidget);
      await tester.tap(find.text('Отчёт.txt'));
      await tester.pumpAndSettle();
      expect(find.text('Выбрано · 1'), findsOneWidget);
      expect(find.text('В ZIP'), findsOneWidget);
      await tester.tap(find.byTooltip('Убрать выбранные'));
      await tester.pumpAndSettle();
      expect(find.text('Отчёт.txt'), findsNothing);
      expect(find.text('отчёт.TXT'), findsOneWidget);
      await tester.tap(find.text('Вернуть'));
      await tester.pumpAndSettle();
      expect(find.text('Отчёт.txt'), findsOneWidget);
      await tester.tap(find.byTooltip('Очистить карман'));
      await tester.pumpAndSettle();
      expect(find.text('Перетащите файлы сюда'), findsOneWidget);
      await tester.tap(find.text('Вернуть'));
      await tester.pumpAndSettle();
      expect(find.text('Файлы · 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
