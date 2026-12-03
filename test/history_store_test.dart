import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/clipboard_history.dart';
import 'package:island_bot/history_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('island/vault');
  late Directory dir;
  late File file;
  late HistoryStore store;
  late ClipboardHistory history;
  late List<bool> choices;
  late int protects;
  late bool fail;
  Completer<void>? started, resume;

  ClipboardHistory create() =>
      ClipboardHistory(onOpen: () {}, store: store, onPersistent: choices.add);

  Future<void> restart() async {
    await history.flush();
    history.dispose();
    history = create();
    await history.start(true, persistent: true);
  }

  Future<void> emit(Map<String, Object> data) async {
    await messenger.handlePlatformMessage(
      clipboardChannel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall('item', data)),
      (_) {},
    );
  }

  Future<void> text(String s) =>
      emit({'kind': 'text', 'text': s, 'source': 'Test.exe'});

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('island_test_');
    file = File.fromUri(dir.uri.resolve('clipboard.vault'));
    store = HistoryStore('clipboard', directory: dir);
    choices = [];
    history = create();
    protects = 0;
    fail = false;
    started = resume = null;
    messenger.setMockMethodCallHandler(clipboardChannel, (call) async => true);
    // Synthetic binary transport. No live clipboard or Windows account needed.
    messenger.setMockMethodCallHandler(channel, (call) async {
      final bytes = call.arguments as Uint8List;
      if (call.method == 'protect') {
        protects++;
        if (started != null && !started!.isCompleted) started!.complete();
        await resume?.future;
        if (fail) throw PlatformException(code: 'vault_failure');
        return Uint8List.fromList([0x42, ...bytes.reversed]);
      }
      if (call.method != 'unprotect' || bytes.first != 0x42) {
        throw PlatformException(code: 'invalid_data');
      }
      return Uint8List.fromList(bytes.sublist(1).reversed.toList());
    });
  });

  tearDown(() async {
    if (resume != null && !resume!.isCompleted) resume!.complete();
    await history.flush();
    history.dispose();
    messenger.setMockMethodCallHandler(clipboardChannel, null);
    messenger.setMockMethodCallHandler(channel, null);
    await dir.delete(recursive: true);
  });

  test(
    'shutdown waits for an accepted background parse, clear cancels it',
    () async {
      await history.start(true, persistent: true);
      final long = 'длинная строка с пробелами\n' * 1800;
      final event = text(long);
      await history.flush();
      expect(await file.exists(), isTrue);
      await event;
      await restart();
      expect(history.items.single.text, long);
      final pending = text(long + 'more');
      history.clear(includePinned: true);
      await pending;
      await restart();
      expect(history.items, isEmpty);
    },
  );

  test('memory-only mode makes no writes, opt-in restores image, files, code and pin metadata', () async {
    await history.start(true);
    const snippet = 'def hello():\n    return "testing"';
    await text(snippet);
    final first = history.items.single;
    history.togglePin(first);
    const paths = [r'C:\Temp\первый.txt', r'C:\Temp\second.jpg'];
    await emit({'kind': 'files', 'paths': paths});
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await emit({'kind': 'image', 'width': 1, 'height': 1, 'bytes': bytes});
    await history.flush();
    expect(protects, 0);
    expect(await dir.list().isEmpty, isTrue);
    await history.setPersistent(true);
    expect(choices, [true]);
    expect(await dir.list().length, 1);
    final onDisk = await file.readAsBytes();
    expect(onDisk.first, 0x42);
    expect(latin1.decode(onDisk), isNot(contains(snippet)));
    await restart();
    expect(history.items.map((e) => e.kind), [
      ClipKind.image,
      ClipKind.files,
      ClipKind.code,
    ]);
    expect(history.items.first.bytes, bytes);
    expect(history.items[1].paths, paths);
    final restored = history.search('', pinnedOnly: true).single;
    expect(restored.at, first.at);
    expect(restored.text, snippet);
    expect(restored.source, 'Test.exe');
    await text(snippet);
    expect(history.items.length, 3);
    expect(history.items.first.pinned, isTrue);
    expect(history.items.first.id, restored.id);
  });

  test(
    'deletion survives restart, undo only persists when explicitly used',
    () async {
      await history.start(true, persistent: true);
      await text('keep');
      history.togglePin(history.items.single);
      await text('discard');
      history.remove(history.items.last);
      history.undo();
      await restart();
      expect(history.items.last.pinned, isTrue);
      history.remove(history.items.first);
      await restart();
      expect(history.canUndo, isFalse);
      expect(history.items.single.text, 'keep');
      await text('another');
      history.clear();
      await restart();
      expect(history.items.single.text, 'keep');
      history.clear(includePinned: true);
      await restart();
      expect(history.items, isEmpty);
      expect(await file.exists(), isFalse);
    },
  );

  test(
    'clearing during a slow save never resurrects a stale snapshot',
    () async {
      await history.start(true, persistent: true);
      started = Completer<void>();
      resume = Completer<void>();
      await text('old');
      await started!.future;
      await text('pending');
      history.clear(includePinned: true);
      await text('after');
      resume!.complete();
      await restart();
      expect(protects, 2);
      expect(history.items.single.text, 'after');
    },
  );

  test('disk opt-out waits for writers, preserves RAM and fully disabling removes everything', () async {
    await history.start(true, persistent: true);
    started = Completer<void>();
    resume = Completer<void>();
    await text('hello');
    await started!.future;
    final stop = history.setPersistent(false);
    resume!.complete();
    await stop;
    expect(history.items.single.text, 'hello');
    expect(await dir.list().isEmpty, isTrue);
    expect(history.persistent, isFalse);
    await history.setPersistent(true);
    await history.setEnabled(false);
    expect(choices, [false, true, false]);
    expect(await dir.list().isEmpty, isTrue);
    await restart();
    expect(history.items, isEmpty);
  });

  test(
    'corrupt vault ignores stale temporary data and recovers on next save',
    () async {
      await store.write(['old']);
      await file.rename(file.path + '.tmp');
      await file.writeAsBytes([1, 2, 3]);
      await history.start(true, persistent: true);
      expect(history.items, isEmpty);
      expect(history.message, isNotNull);
      await text('recovered');
      await restart();
      expect(history.items.single.text, 'recovered');
      expect(await dir.list().length, 1);
    },
  );

  test('failed replacement after delete purges stale vault instead of saving plaintext', () async {
    await history.start(true, persistent: true);
    await text('new');
    await text('remove');
    await history.flush();
    fail = true;
    history.remove(history.items.first);
    await history.flush();
    expect(history.message, isNotNull);
    expect(await dir.list().isEmpty, isTrue);
    fail = false;
    await text('ok');
    await restart();
    expect(history.items.map((e) => e.text), ['ok', 'new']);
  });

  test('store serializes across controllers and guards against damaged or swapped payloads', () async {
    final other = HistoryStore('clipboard', directory: dir);
    await Future.wait([store.write('old'), other.write('last')]);
    await other.flush();
    expect(await store.read(), 'last');
    fail = true;
    await expectLater(store.write('bad'), throwsA(isA<PlatformException>()));
    expect(await store.read(), 'last');
    fail = false;
    await file.copy(dir.uri.resolve('codex.vault').toFilePath());
    await expectLater(
      HistoryStore('codex', directory: dir).read(),
      throwsFormatException,
    );
    await expectLater(
      HistoryStore('clipboard', directory: dir, maxBytes: 8).write('too long'),
      throwsFormatException,
    );
    expect(await store.read(), 'last');
    await Future.wait([other.write('final'), store.clear()]);
    expect(await other.read(), isNull);
  });

  test(
    'restore rechecks sensitive content, timestamps, duplicates and pin limits',
    () async {
      Map<String, Object> row(String value) => {
        'kind': 'text',
        'text': value,
        'pinned': true,
        'at': 1234,
      };
      await store.write([
        row('password: mock'),
        row('ok'),
        row('ok'),
        {'at': -1},
        for (var i = 0; i < 25; i++) row('entry $i'),
      ]);
      await history.start(true, persistent: true);
      expect(history.items.length, 26);
      expect(history.items.first.text, 'ok');
      expect(
        history.search('', pinnedOnly: true).length,
        ClipboardHistory.maxPins,
      );
      expect(history.items.map((e) => e.id).toSet().length, 26);
    },
  );
}
