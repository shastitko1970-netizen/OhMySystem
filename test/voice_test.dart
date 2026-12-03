import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/clipboard_history.dart';
import 'package:island_bot/notebook.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/voice.dart';
import 'package:island_bot/voice_editor.dart';
import 'package:island_bot/voice_options.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ClipboardHistory clips;
  late VoiceController voice;
  late Directory dir;
  late NotebookStore store;
  final calls = <MethodCall>[];
  setUp(() async {
    calls.clear();
    dir = await Directory.systemTemp.createTemp('island-voice-');
    store = NotebookStore(directory: dir);
    messenger.setMockMethodCallHandler(VoiceController.channel, (call) async {
      if (call.method == 'configure') return [true, true, true];
      return null;
    });
    messenger.setMockMethodCallHandler(clipboardChannel, (call) async {
      if (call.method == 'enable') return true;
      calls.add(call);
      return 'copied';
    });
    clips = ClipboardHistory(onOpen: () {});
    await clips.start(true);
    voice = VoiceController(clips, notes: store);
  });
  tearDown(() async {
    voice.dispose();
    clips.dispose();
    messenger.setMockMethodCallHandler(clipboardChannel, null);
    messenger.setMockMethodCallHandler(VoiceController.channel, null);
    await dir.delete(recursive: true);
  });
  test('voice preferences survive updates with mixed-language terms', () async {
    const o = VoiceOptions(
      key: 'Mouse4',
      repeat: 'F24',
      hold: true,
      language: 'uk',
      dictionary: 'бот = bot\nайленд бот = IslandBot\nси плюс = C++',
    );
    await const IslandPreferences(voice: o).save(directory: dir);
    final prefs = await IslandPreferences.load(directory: dir);
    expect(prefs.voice.toJson(), o.toJson());
    expect(
      o.apply(' Айленд бот, БОТ и робот. Си плюс! '),
      'IslandBot, bot и робот. C++!',
    );
  });
  test('fallback and repeat preserve the original even when another item is copied', () async {
    await voice.configure(const VoiceOptions(target: VoiceTarget.codex), true);
    await voice.deliver('Тестовая фраза');
    expect(calls.single.method, 'dictate');
    expect(calls.single.arguments['codex'], true);
    expect(voice.phase, 'saved');
    expect(clips.search('TinyASR').single.text, 'Тестовая фраза');
    clips.rememberDictation('Другая запись');
    await voice.deliver('', repeat: true);
    expect(calls.last.arguments['text'], 'Тестовая фраза');
    expect(calls.last.arguments['codex'], false);
    expect(clips.items.length, 2);
    voice.forget();
    await voice.deliver('', repeat: true);
    expect(calls.length, 2);
  });
  test(
    'voice notes preserve existing records and skip automatic paste',
    () async {
      await store.save([
        const NotebookEntry(id: 'old', title: 'old', body: 'previous'),
      ]);
      await voice.configure(
        const VoiceOptions(target: VoiceTarget.note),
        false,
      );
      await voice.deliver('Моя заметка');
      expect(calls.single.method, 'copy');
      expect((await store.load()).map((n) => n.body), [
        'Моя заметка',
        'previous',
      ]);
      expect(voice.phase, 'note');
    },
  );
  test('disabled transcript history and sensitive clipboard filter', () async {
    await voice.configure(
      const VoiceOptions(history: false, target: VoiceTarget.clipboard),
      true,
    );
    await voice.deliver('No history');
    expect(calls.single.method, 'copy');
    expect(clips.items, isEmpty);
    expect(clips.rememberDictation('password: example'), false);
    expect(clips.items, isEmpty);
  });
  testWidgets('can assign side buttons and refuse duplicates', (t) async {
    String? saved;
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: ShortcutEditor(
            value: 'Ctrl+Alt+Space',
            other: 'Mouse5',
            defaultKey: 'Ctrl+Alt+Space',
            accent: Colors.blue,
            onSave: (v) => saved = v,
          ),
        ),
      ),
    );
    await t.tap(find.text('Мышь 5'));
    await t.pump();
    expect(saved, isNull);
    await t.tap(find.text('Мышь 4'));
    await t.pump();
    expect(saved, 'Mouse4');
  });
}
