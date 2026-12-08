import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/launcher.dart';
import 'package:island_bot/launcher_layout.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/window_switcher.dart';

void main() {
  test('generic settings queries prefer Windows home over specific pages', () {
    for (final q in ['настройки', 'параметры', 'налаштування', 'settings']) {
      expect(
        rankCommands(commands('Codex', false), q, [
          'display',
          'voice',
        ]).first.id,
        'settings',
        reason: q,
      );
    }
  });
  test('user layout and pin order survive restart', () async {
    final temp = await Directory.systemTemp.createTemp('oms611');
    addTearDown(() => temp.delete(recursive: true));
    await const IslandPreferences()
        .copyWith(
          dropStyle: 2,
          dropMinWidth: 240,
          dropClock: true,
          dropBattery: true,
          dropMedia: false,
          dropTelegram: false,
          agentPeek: false,
          telegramPeek: false,
          dropHover: false,
          gameDrop: true,
          autoGameDrop: true,
          launcherLayout: const LauncherLayout(
            order: [
              LauncherSection.apps,
              LauncherSection.recent,
              LauncherSection.pinned,
              LauncherSection.quick,
            ],
            hidden: {LauncherSection.recent},
            services: false,
          ),
          launcherSize: 0,
          phoneCard: true,
          favorites: ['taskManager', 'settings'],
        )
        .save(directory: temp);
    final p = await IslandPreferences.load(directory: temp);
    expect(p.launcherLayout.order.first, LauncherSection.apps);
    expect(p.launcherLayout.hidden, {LauncherSection.recent});
    expect(p.launcherLayout.services, isFalse);
    expect(p.dropMinWidth, 240);
    expect(
      [p.dropClock, p.dropBattery, p.dropHover, p.gameDrop],
      [true, true, false, true],
    );
    expect([
      p.dropMedia,
      p.dropTelegram,
      p.agentPeek,
      p.telegramPeek,
    ], everyElement(isFalse));
    expect(p.autoGameDrop, isTrue);
    expect(
      [p.dropStyle, p.launcherSize, p.phoneCard, ...p.favorites],
      [2, 0, true, 'taskManager', 'settings'],
    );
  });
  testWidgets('filter windows and confirm before requesting close', (t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    final actions = <dynamic>[];
    messenger.setMockMethodCallHandler(LauncherController.channel, (
      call,
    ) async {
      if (call.method == 'running')
        return [
          {'key': 'a', 'title': 'Alpha'},
          {'key': 'b', 'title': 'Beta'},
        ];
      if (call.method == 'windowAction') actions.add(call.arguments);
      return true;
    });
    addTearDown(
      () =>
          messenger.setMockMethodCallHandler(LauncherController.channel, null),
    );
    await t.pumpWidget(
      MaterialApp(home: WindowSwitcher(const IslandColors(), () {})),
    );
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'bet');
    await t.pump();
    expect(find.text('Alpha'), findsNothing);
    await t.tap(find.byIcon(Icons.close_rounded));
    await t.pumpAndSettle();
    expect(actions, isEmpty);
    await t.tap(find.byType(TextButton).at(1));
    await t.pumpAndSettle();
    expect(actions, [
      ['b', 'close'],
    ]);
  });
}
