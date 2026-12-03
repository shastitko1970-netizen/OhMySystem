import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/clipboard_history.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ClipboardHistory history;
  late List<MethodCall> calls;
  late List<bool> saved;
  late int opened;
  late Future<Object?> Function(MethodCall) respond;

  Future<void> emit(String method, [Object? value]) async {
    await messenger.handlePlatformMessage(
      clipboardChannel.name,
      const StandardMethodCodec().encodeMethodCall(MethodCall(method, value)),
      (_) {},
    );
  }

  Future<void> text(String value, {String source = 'Editor.exe'}) =>
      emit('item', {'kind': 'text', 'text': value, 'source': source});

  setUp(() {
    calls = [];
    saved = [];
    opened = 0;
    history = ClipboardHistory(onOpen: () => opened++, onEnabled: saved.add);
    respond = (call) async => switch (call.method) {
      'enable' => true,
      'copy' => 'copied',
      'paste' => 'pasted',
      _ => null,
    };
    messenger.setMockMethodCallHandler(clipboardChannel, (call) async {
      calls.add(call);
      return respond(call);
    });
  });
  tearDown(() {
    history.dispose();
    messenger.setMockMethodCallHandler(clipboardChannel, null);
  });

  test(
    'capture requires opt-in, pausing keeps entries and disabling forgets them',
    () async {
      await history.start(false);
      await emit('openClipboard');
      await text('before');
      expect(opened, 1);
      expect(calls, isEmpty);
      expect(history.items, isEmpty);
      await history.setEnabled(true);
      await text('visible');
      final item = history.items.single;
      history.togglePin(item);
      await history.setPaused(true);
      await text('private');
      expect(history.paused, isTrue);
      expect(history.items.single.text, 'visible');
      await history.setPaused(false);
      await text('more');
      history.remove(history.items.first);
      await history.setEnabled(false);
      await text('off');
      expect(history.items, isEmpty);
      expect(history.canUndo, isFalse);
      expect(await history.paste(item), 'failed');
      expect(saved, [true, false]);
      expect(calls.map((e) => e.arguments), [true, false, true, false]);
    },
  );

  test(
    'search combines case-insensitive body, source, category and pins',
    () async {
      await history.start(true);
      await text('Заголовок\nСтрока с СЕКРЕТАРЁМ', source: 'Writer.exe');
      final old = history.items.single;
      history.togglePin(old);
      await text('  def привет():\n    return 42\n');
      await text('https://example.org/docs?q=42');
      await text('#89ABCD');
      expect(history.search('').first.id, old.id);
      expect(history.search('секретарём  WRITER').single.id, old.id);
      expect(
        history.search('python 42', kind: ClipKind.code).single.language,
        'Python',
      );
      expect(
        history.search('42', kind: ClipKind.link).single.subtitle,
        'example.org',
      );
      expect(history.search('', pinnedOnly: true).single.id, old.id);
      expect(history.search('42', pinnedOnly: true), isEmpty);
      expect(saved, isEmpty);
    },
  );

  test('deduplicates without dropping the pin, supports undo and separate clearing', () async {
    await history.start(true);
    await text('a');
    final old = history.items.single;
    history.togglePin(old);
    await text('b');
    await text('a', source: 'New.exe');
    expect(history.items.length, 2);
    expect(history.items.first.id, old.id);
    expect(history.items.first.source, 'New.exe');
    expect(history.items.first.pinned, isTrue);
    history.remove(old);
    history.undo();
    expect(history.items.first.pinned, isTrue);
    history.remove(history.items.last);
    await text('b');
    expect(history.canUndo, isFalse);
    history.clear();
    expect(history.items.single.id, old.id);
    history.clear(includePinned: true);
    expect(history.items, isEmpty);
    expect(history.canUndo, isFalse);
  });

  test(
    'limits evict old unpinned entries and prevent unbounded pins',
    () async {
      await history.start(true);
      for (var i = 0; i < ClipboardHistory.maxItems + 3; i++) {
        await text('Item $i');
        if (i <= ClipboardHistory.maxPins)
          history.togglePin(history.items.first);
      }
      expect(history.items.length, ClipboardHistory.maxItems);
      expect(
        history.search('', pinnedOnly: true).length,
        ClipboardHistory.maxPins,
      );
      expect(history.items.any((e) => e.text == 'Item 0'), isTrue);
      expect(history.items.any((e) => e.text == 'Item 20'), isFalse);
      expect(history.items.first.text, 'Item 152');
    },
  );

  test(
    'colors, web links, code and ordinary prose preserve original bytes',
    () async {
      await history.start(true);
      const colors = {
        '#abc': 0xffaabbcc,
        '#abcd': 0xddaabbcc,
        '#00ff0055': 0x5500ff00,
        '0xff990077': 0xff990077,
        'rgba(1,2,3, .5)': 0x80010203,
        'rgb(2, 3, 4)': 0xff020304,
      };
      for (final pair in colors.entries) {
        await text(pair.key);
        expect(history.items.first.argb, pair.value);
        expect(history.items.first.kind, ClipKind.color);
      }
      for (final value in [
        'rgb(300,1,1)',
        '123456',
        'Привет, мир',
        'https://site/ and more',
        'file:///example',
      ]) {
        await text(value);
        expect(history.items.first.kind, ClipKind.text, reason: value);
      }
      for (final value in [
        'SELECT * FROM users',
        '{"name":"example"}',
        'const x = 1;',
        "import 'package:flutter/widgets.dart';",
        'void main() {}',
      ]) {
        await text(value);
        expect(history.items.first.kind, ClipKind.code, reason: value);
      }
      const input = '  https://example.org/новости   \r\n';
      await text(input);
      expect(await history.copy(history.items.first), 'copied');
      expect(calls.last.arguments, {'kind': 'text', 'text': input});
    },
  );

  test(
    'images and file groups round-trip as native binary and paths',
    () async {
      await history.start(true);
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      final image = {'kind': 'image', 'width': 1, 'height': 1, 'bytes': bytes};
      await emit('item', image);
      await emit('item', image);
      expect(history.items.single.kind, ClipKind.image);
      expect(history.items.single.bytes, bytes);
      expect(await history.paste(history.items.single), 'pasted');
      expect(calls.last.arguments, image);
      final files = {
        'kind': 'files',
        'paths': [r'C:\Docs\foo.md', r'D:\Проект\Картинка.png'],
      };
      await emit('item', files);
      expect(history.search('картинка').single.kind, ClipKind.files);
      expect(await history.copy(history.items.first), 'copied');
      expect(calls.last.arguments, files);
      expect(() => history.items.first.paths.clear(), throwsUnsupportedError);
    },
  );

  test(
    'Telegram style HTML and a long Unicode message survive the round trip',
    () async {
      await history.start(true);
      await emit('item', {
        'kind': 'html',
        'source': 'Telegram.exe',
        'text': 'Version:1.0\\r\\n<!--StartFragment--><p>Привет &amp; привет</p><script>hidden()</script><b>мир</b><!--EndFragment-->',
      });
      expect(history.items.single.text, 'Привет & привет\nмир');
      final big = 'Длинный текст 🏝\n' * 75000 + 'конец сообщения';
      await text(big, source: 'Telegram.exe');
      expect(history.search('конец telegram').single.text, big);
      expect(await history.paste(history.items.first), 'pasted');
      expect((calls.last.arguments as Map)['text'], big);
    },
  );
  test(
    'skips excluded apps, malformed payloads and sensitive-looking values',
    () async {
      await history.start(true);
      await text('not kept', source: 'KeePassXC.exe');
      for (final value in [
        '',
        '  ',
        'пароль: example',
        'API_KEY=test',
        'https://example.org/?token=example',
        'https://test:example@example.org/',
        'x' * (4 * 1024 * 1024 + 1),
      ]) {
        await text(value);
      }
      for (final value in [
        null,
        {
          'kind': 'files',
          'paths': [null],
        },
        {'kind': 'files', 'paths': []},
        {'kind': 'image', 'width': 1, 'height': 1, 'bytes': Uint8List(24)},
        {'kind': 'text', 'text': 7},
      ]) {
        await emit('item', value);
      }
      expect(history.items, isEmpty);
      expect(history.message, 'Копия пропущена фильтром');
      await text('обычная запись');
      expect(history.message, isNull);
    },
  );

  test(
    'listener failure does not turn on recording or persist consent',
    () async {
      respond = (_) async => false;
      await history.start(false);
      await history.setEnabled(true);
      expect(history.enabled, isFalse);
      await text('not captured');
      expect(history.items, isEmpty);
      expect(saved, isEmpty);
      expect(history.busy, isFalse);
      expect(history.message, isNotNull);
    },
  );

  test('cannot double-paste during a pending request and fallback never claims insertion', () async {
    await history.start(true);
    await text('first');
    final item = history.items.single;
    final reply = Completer<String>();
    respond = (c) async => c.method == 'paste' ? reply.future : true;
    final first = history.paste(item);
    expect(await history.paste(item), 'failed');
    reply.complete('copied');
    expect(await first, 'copied');
    expect(history.message, contains('Ctrl+V'));
    expect(calls.where((e) => e.method == 'paste'), hasLength(1));
    respond = (_) async =>
        throw PlatformException(code: 'error', message: 'private details');
    expect(await history.copy(item), 'failed');
    expect(history.message, isNot(contains('private details')));
    expect(history.busy, isFalse);
  });
}
