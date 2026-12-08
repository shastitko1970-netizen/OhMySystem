import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/launcher.dart';
import 'package:island_bot/main.dart';
import 'package:island_bot/l10n.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/voice_options.dart';
import 'package:island_bot/desktop.dart';
import 'package:island_bot/system_events.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('power actions use fixed ids and bounded multilingual timers', () {
    final all = commands('Codex', false);
    for (final q in ['shutdown', 'shutdawn', 'выключить ноут', 'вимкнути']) {
      expect(rankCommands(all, q, []).first.id, 'power:off', reason: q);
    }
    for (final q in [
      'shutdown 30m',
      'выключить через 30 минут',
      'вимкнути через 30 хв',
    ]) {
      expect(rankCommands(all, q, []).first.id, 'power:timer:30');
    }
    expect(shutdownMinutes('shutdown 2h'), 120);
    for (final q in [
      'shutdown 0',
      'shutdown 1441',
      'shutdown -3',
      'shutdown 1m /f',
    ]) {
      expect(shutdownMinutes(q), isNull);
    }
    expect(rankCommands(all, 'cancel shutdown', []).first.id, 'power:cancel');
  });
  setUp(() {
    uiLanguage = 'en';
  });
  test('fresh install uses English, optional keys off, Ukrainian choices survive updates', () async {
    final dir = await Directory.systemTemp.createTemp('oms-');
    addTearDown(() => dir.delete(recursive: true));
    final clean = await IslandPreferences.load(directory: dir);
    expect(clean.language, 'en');
    expect(clean.launcherWin, false);
    expect(clean.launcherReady, false);
    expect(clean.copilotApp, '');
    final p = clean.copyWith(
      language: 'uk',
      launcherWin: true,
      launcherReady: true,
      copilotApp: 'app:example',
      voice: const VoiceOptions(language: 'uk-en'),
    );
    await p.copyWith(dropInfo: false).save(directory: dir);
    final q = await IslandPreferences.load(directory: dir);
    expect(q.language, 'uk');
    expect(q.launcherWin, true);
    expect(q.launcherReady, true);
    expect(q.copilotApp, 'app:example');
    expect(q.voice.language, 'uk-en');
    expect(
      q.voice.apply('Відкрий гітхаб і спотіфай'),
      'Відкрий GitHub і Spotify',
    );
    expect(q.copyWith(language: 'ru').voice.language, 'uk-en');
  });
  test('multilingual search includes aliases, prioritizes exact names and recent actions', () {
    final all = [
      ...commands('Codex', true),
      LauncherEntry('app:1', 'Spotify', Icons.apps, CommandGroup.app),
    ];
    expect(rankCommands(all, 'spotify', ['spotify']).first.id, 'app:1');
    expect(rankCommands(all, '', ['notes']).first.id, 'notes');
    expect(rankCommands(all, 'нотатки', []).first.id, 'notes');
    expect(rankCommands(all, 'звук', []).first.id, 'sound');
    expect(rankCommands(all, 'ызщешан', []).first.id, 'app:1');
    expect(rankCommands(all, 'ізщешан', []).first.id, 'app:1');
    expect(rankCommands(all, 'pder', []).first.id, 'sound');
    expect(rankCommands(all, 'проектxyz', []), isEmpty);
    expect(rankCommands(all, 'focus 25', []).first.id, 'timer25');
  });
  test(
    'rank preserves catalog ties and recent order within each match type',
    () {
      LauncherEntry app(String id, String title, [String alias = '']) =>
          LauncherEntry(id, title, Icons.apps, CommandGroup.app, alias);
      final catalog = [
        app('alias', 'Editor', 'studio'),
        app('a', 'Studio Beta'),
        app('b', 'Studio Pro'),
        app('c', 'Studio Canary'),
        app('middle', 'OMS Studio'),
        app('exact', 'Studio'),
      ];
      const recents = ['alias', 'middle', 'c', 'alias'];
      Iterable<String> ids(String q) =>
          rankCommands(catalog, q, recents).map((e) => e.id);
      expect(ids('  STUDIO '), ['exact', 'c', 'a', 'b', 'middle', 'alias']);
      expect(ids(''), ['alias', 'middle', 'c', 'a', 'b', 'exact']);
      expect(ids('beta  studio'), ['a']);
      expect(ids('studio\teditor'), ['alias']);
      expect(ids('ыегвшщ'), ids('studio'));
      expect(rankCommands(catalog, '', [])..clear(), isEmpty);
      expect(catalog, hasLength(6));
    },
  );
  for (final language in ['en', 'uk', 'ru']) {
    testWidgets(
      'Launcher hotkey, navigation, app picker and settings • $language',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(500, 500);
        final m = t.binding.defaultBinaryMessenger;
        final calls = <MethodCall>[];
        final prefs = IslandPreferences(language: language);
        for (final c in [
          Desktop.channel,
          SystemMonitor.channel,
          const MethodChannel('island/media'),
          LauncherController.channel,
        ]) {
          m.setMockMethodCallHandler(c, (call) async {
            if (c == LauncherController.channel) {
              calls.add(call);
              return switch (call.method) {
                'apps' => [
                  {'id': 'app:1', 'name': 'ChatGPT'},
                  {'id': 'app:2', 'name': 'ChatGPT Beta'},
                ],
                'configure' => [true, true, true],
                'powerConfirm' => call.arguments.toString().contains('30'),
                'launch' => true,
                _ => null,
              };
            }
            return null;
          });
        }
        Future<void> settle() async {
          await t.pump();
          await t.pump(const Duration(milliseconds: 600));
          await t.pump(const Duration(milliseconds: 520));
        }

        Future<void> open() async {
          unawaited(
            m.handlePlatformMessage(
              LauncherController.channel.name,
              const StandardMethodCodec().encodeMethodCall(
                const MethodCall('open'),
              ),
              (_) {},
            ),
          );
          await settle();
        }

        await t.pumpWidget(
          IslandApp(events: const Stream.empty(), preferences: prefs),
        );
        await settle();
        await open();
        expect(find.byType(LauncherPanel), findsOneWidget);
        expect(
          t
              .widget<TextField>(find.byType(TextField))
              .focusNode!
              .hasPrimaryFocus,
          isTrue,
        );
        for (final q in ['shutdown', 'shutdown 30m']) {
          await t.enterText(find.byType(TextField), q);
          await t.pump();
          await t.testTextInput.receiveAction(TextInputAction.done);
          await settle();
          expect(
            calls
                .lastWhere((c) => c.method == 'powerConfirm')
                .arguments
                .toString()
                .contains('30'),
            q.endsWith('30m'),
          );
          if (q.endsWith('30m')) {
            await t.pump(const Duration(seconds: 2));
            expect(find.textContaining('29:'), findsOneWidget);
            await t.tap(
              find.byTooltip(
                tr(
                  'Отменить выключение',
                  'Cancel shutdown',
                  'Скасувати вимкнення',
                ),
              ),
            );
            await settle();
            expect(find.textContaining('29:'), findsNothing);
          }
          await open();
        }
        t.testTextInput.enterText('chatgpt');
        await t.pump();
        await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await t.pump();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await settle();
        expect(calls.lastWhere((c) => c.method == 'launch').arguments, 'app:2');
        await open();
        await t.enterText(find.byType(TextField), 'shortcuts');
        await t.pump();
        await t.testTextInput.receiveAction(TextInputAction.done);
        await settle();
        expect(find.text('Ctrl+Alt+L'), findsOneWidget);
        await t.tap(
          find.text(
            tr('Выбрать приложение', 'Choose an app', 'Вибрати програму'),
          ),
        );
        await settle();
        await t.tap(find.text('ChatGPT'));
        await settle();
        expect(calls.lastWhere((c) => c.method == 'configure').arguments, [
          false,
          'app:1',
          true,
        ]);
        expect(calls.where((c) => c.method == 'apps').length, 1);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump();
      },
    );
  }
}
