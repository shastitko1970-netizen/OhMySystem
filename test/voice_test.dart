import 'package:island_bot/l10n.dart' show uiLanguage;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/clipboard_history.dart';
import 'package:island_bot/notebook.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/voice.dart';
import 'package:island_bot/voice_editor.dart';
import 'package:island_bot/voice_strip.dart';
import 'package:island_bot/voice_options.dart';
import 'package:island_bot/ai_actions.dart';

class Proofreader extends OmsAi {
  final answer = Completer<String>();
  (String, String, String)? request;
  @override
  Future<String> run(String prompt, {String model = '', String effort = ''}) {
    request = (prompt, model, effort);
    return answer.future;
  }
}

void main() {
  setUp(() => uiLanguage = 'ru');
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
      if (call.method == 'query') return true;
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

  test('proofreading sends only transcript and retains the original', () async {
    final ai = Proofreader();
    voice.dispose();
    voice = VoiceController(clips, notes: store, createAi: () => ai);
    voice.start(const VoiceOptions(aiPolish: true), true);
    final done = voice.deliver('смотри github');
    expect(voice.phase, 'polishing');
    expect(ai.request?.$1, 'смотри github');
    expect(ai.request?.$2, 'gpt-6-luna');
    expect(ai.request?.$3, 'low');
    ai.answer.complete('Смотри GitHub.');
    await done;
    expect(voice.original, 'смотри github');
    expect(voice.last, 'Смотри GitHub.');
    expect(
      calls.singleWhere((c) => c.method == 'dictate').arguments['text'],
      'Смотри GitHub.',
    );
  });

  test('skipping the cloud request delivers local text once', () async {
    final ai = Proofreader();
    voice.dispose();
    voice = VoiceController(clips, notes: store, createAi: () => ai);
    voice.start(const VoiceOptions(aiPolish: true), true);
    final done = voice.deliver('Итоги');
    voice.skipPolish();
    await done;
    ai.answer.complete('Late answer');
    expect(voice.last, 'Итоги');
    expect(voice.polishFallback, true);
    expect(voice.formatLog.single.result, VoiceFormatResult.skipped);
    expect(voice.formatLog.single.characters, 5);
    expect(ai.stopped, true);
    expect(calls.where((c) => c.method == 'dictate'), hasLength(1));
  });

  test('formatting limits migrate to auto and retain a manual selection', () {
    final old = VoiceOptions.read({'aiPolish': true});
    expect(old.aiPolish, true);
    expect(old.aiPolishSeconds, 0);
    expect(old.polishTimeout('Привет').inSeconds, 22);
    expect(old.polishTimeout('а' * 3200).inSeconds, 100);
    expect(old.polishTimeout('а' * 8500).inSeconds, 120);
    final manual = old.copyWith(aiPolishSeconds: 90);
    expect(VoiceOptions.read(manual.toJson()).aiPolishSeconds, 90);
    expect(manual.polishTimeout('Привет').inSeconds, 90);
    expect(VoiceOptions.read({'aiPolishSeconds': 999}).aiPolishSeconds, 0);
  });

  testWidgets('a long dictation can finish after the old transport limit', (
    t,
  ) async {
    final ai = Proofreader();
    voice.dispose();
    voice = VoiceController(clips, notes: store, createAi: () => ai);
    voice.start(const VoiceOptions(aiPolish: true, aiPolishSeconds: 120), true);
    final input =
        'Сохрани 12.5% по проекту и список задач эм проверить код собрать отчёт';
    final output =
        'Сохрани 12.5% по проекту и список задач:\n\n• Проверить код.\n• Собрать отчёт.';
    final done = voice.deliver(input);
    expect(voice.polishSecondsLeft, 120);
    await t.pump(const Duration(seconds: 105));
    expect(voice.phase, 'polishing');
    expect(calls.where((c) => c.method == 'dictate'), isEmpty);
    ai.answer.complete(output);
    await t.pump();
    await done;
    expect(voice.original, input);
    expect(voice.last, output);
    expect(voice.polishSecondsLeft, isNull);
    expect(
      calls.singleWhere((c) => c.method == 'dictate').arguments['text'],
      output,
    );
  });

  testWidgets('at the manual deadline insert the local transcript once', (
    t,
  ) async {
    final ai = Proofreader();
    voice.dispose();
    voice = VoiceController(clips, notes: store, createAi: () => ai);
    voice.start(const VoiceOptions(aiPolish: true, aiPolishSeconds: 30), true);
    final done = voice.deliver('Проверь отчёт');
    await t.pump(const Duration(seconds: 29));
    expect(voice.phase, 'polishing');
    await t.pump(const Duration(seconds: 1));
    await done;
    ai.answer.complete('Проверь отчёт.');
    await t.pump();
    expect(voice.last, 'Проверь отчёт');
    expect(ai.stopped, true);
    expect(calls.where((c) => c.method == 'dictate'), hasLength(1));
  });

  test(
    'rejects formatted output that drops words or changes quantities',
    () async {
      const text = 'Проверь 12.5% за май и 3 пункта за июнь';
      for (final output in [
        'Проверь 12.5% за май.',
        'Проверь 125% за май и 3 пункта за июнь.',
        'Проверь 12.5% за май и 8 пунктов за июнь.',
      ]) {
        final ai = Proofreader();
        voice.dispose();
        voice = VoiceController(clips, notes: store, createAi: () => ai);
        voice.start(const VoiceOptions(aiPolish: true), true);
        final done = voice.deliver(text);
        ai.answer.complete(output);
        await done;
        expect(voice.last, text);
        expect(voice.polishFallback, true);
      }
    },
  );
  test(
    'search recognition never delivers to the cursor or clipboard',
    () async {
      voice.start(const VoiceOptions(), true);
      await Future<void>.delayed(Duration.zero);
      for (final cancel in [false, true]) {
        final result = voice.search();
        await Future<void>.delayed(Duration.zero);
        expect(voice.searching, isTrue);
        if (cancel) voice.cancelSearch();
        await messenger.handlePlatformMessage(
          VoiceController.channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('event', ['result', 'settings']),
          ),
          null,
        );
        expect(await result, cancel ? '' : 'settings');
        expect(voice.last, isEmpty);
        expect(
          calls.where((c) => ['copy', 'dictate'].contains(c.method)),
          isEmpty,
        );
      }
    },
  );

  test('silence scrolls past speech even with repeated or missing frames', () {
    final trace = VoiceTrace();
    addTearDown(trace.dispose);
    void tick(int n) => trace.advance(n, voice.frame, voice.level);
    for (var i = 1; i <= 3; i++) {
      voice.level = .8;
      tick(i);
    }
    expect(trace.samples.skip(27), [.8, .8, .8]);
    voice.level = 0;
    tick(4);
    tick(5);
    expect(trace.samples.skip(25), [.8, .8, .8, 0, 0]);
    tick(33);
    expect(trace.samples, everyElement(0));
    voice.level = .7;
    tick(34);
    tick(36);
    expect(trace.samples.last, 0);
    tick(200);
    expect(trace.samples, everyElement(0));
  });

  testWidgets('top strip fits capture, processing and recovery', (t) async {
    for (final phase in ['recording', 'processing', 'retry', 'review']) {
      voice.phase = phase;
      voice.last = 'test';
      voice.original = 'original';
      final review = phase == 'review';
      await t.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topCenter,
            child: VoiceStrip(
              key: ValueKey(phase),
              voice: voice,
              review: review,
              onReview: () {},
              onClose: () {},
            ),
          ),
        ),
      );
      voice.level = .85;
      await t.pump();
      expect(t.takeException(), isNull);
      if (review) {
        expect(find.text('test'), findsOneWidget);
        await t.tap(find.text('Оригинал'));
        await t.pump();
        expect(find.text('original'), findsOneWidget);
      }
    }
    await t.pumpWidget(const SizedBox());
  });

  test('voice preferences survive updates with mixed-language terms', () async {
    const o = VoiceOptions(
      key: 'Mouse4',
      microphone: 'endpoint-1',
      copy: false,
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
  test(
    'failed insertion preserves both texts without copying or storing history',
    () async {
      messenger.setMockMethodCallHandler(clipboardChannel, (call) async {
        expect(call.method, 'dictate');
        expect(call.arguments['copy'], false);
        throw PlatformException(code: 'targetGone');
      });
      await voice.configure(
        const VoiceOptions(
          copy: false,
          history: false,
          dictionary: 'клоуд = Cloud',
        ),
        false,
      );
      await voice.deliver('клоуд');
      expect(voice.needsRecovery, isTrue);
      expect(voice.original, 'клоуд');
      expect(voice.last, 'Cloud');
      expect(clips.items, isEmpty);
    },
  );
  test(
    'auto detection and automatic insertion are independent of backup',
    () async {
      final original = VoiceOptions.read({'key': 'Mouse5'});
      expect(original.language, '');
      expect(
        VoiceOptions.read(original.copyWith(language: 'ru-en').toJson())
            .language,
        'ru-en',
      );
      expect(original.target, VoiceTarget.cursor);
      expect(original.copy, isTrue);
      await voice.configure(original.copyWith(copy: false), true);
      await voice.deliver('Диктую в Codex');
      expect(calls.single.method, 'dictate');
      expect(calls.single.arguments['copy'], false);
      expect(clips.search('TinyASR').single.text, 'Диктую в Codex');
      await voice.deliver('', repeat: true);
      expect(calls.last.arguments['copy'], false);
      expect(calls.last.method, 'dictate');
    },
  );
  test(
    'voice notes without Windows clipboard backup use only local storage',
    () async {
      await voice.configure(
        const VoiceOptions(target: VoiceTarget.note, copy: false),
        false,
      );
      await voice.deliver('Private note');
      expect(calls, isEmpty);
      expect((await store.load()).single.body, 'Private note');
    },
  );
  test(
    'device list keeps the Windows default and ignores malformed rows',
    () async {
      messenger.setMockMethodCallHandler(VoiceController.channel, (call) async {
        expect(call.method, 'devices');
        return [
          ['id', 'Internal Mic', true],
          ['id2', 'USB audio', false],
          ['bad'],
        ];
      });
      await voice.refreshDevices();
      expect(voice.devices.length, 2);
      expect(voice.devices.singleWhere((d) => d.primary).name, 'Internal Mic');
    },
  );
  test(
    'bilingual product names respect personal terms and word boundaries',
    () {
      const o = VoiceOptions(language: 'ru-en');
      expect(
        o.apply('Проверь проект на гитхаб. Запусти Спотифай.'),
        'Проверь проект на GitHub. Запусти Spotify.',
      );
      expect(o.apply('Ras, кодекс, гитхабовский'), 'Ras, кодекс, гитхабовский');
      expect(o.copyWith(dictionary: 'гитхаб = GH').apply('гитхаб'), 'GH');
      expect(o.copyWith(productNames: false).apply('гитхаб'), 'гитхаб');
      expect(o.copyWith(language: '').apply('гитхаб'), 'гитхаб');
    },
  );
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
