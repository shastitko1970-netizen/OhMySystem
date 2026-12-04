import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/command_studio.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/ai_actions.dart';
import 'package:island_bot/session_board.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/l10n.dart';

class FakeAI extends OmsAi {
  final sent = <String>[];
  @override
  Future<Map<String, List<String>>> models() async => {
    'example': ['low'],
  };
  @override
  Future<String> run(
    String prompt, {
    String model = '',
    String effort = '',
  }) async {
    sent.add(prompt);
    return 'Draft';
  }
}

void main() {
  test('only accept the matching reply, never the generated task itself', () {
    const r = Recipe('1', 'Review', 'Translate', destination: 'dots');
    final q = r.prompt('Hello', 'a1');
    expect(Recipe.matchReply('[OMS-a1]', q), isNull);
    expect(Recipe.matchReply('[OMS-a1]', '[OMS-a2] answer'), isNull);
    expect(Recipe.matchReply('[OMS-a1]', '[OMS-a1]\nAnswer'), 'Answer');
    expect(
      Recipe.read({
        'recipes': {
          '1': r.json(),
          '2': {'name': 'bad'},
        },
      }).single.destination,
      'dots',
    );
  });
  test('projects pick the newest session per agent', () {
    final j = SessionJournal();
    addTearDown(j.dispose);
    for (final id in ['one', 'claude:2', 'three']) {
      j.record(
        CodexEvent(
          id,
          CodexPhase.started,
          '',
          DateTime.utc(2026, 1, id.length),
          false,
          'OMS',
        ),
      );
    }
    expect(j.projectAgents('oms').map((e) => e.id), ['claude:2', 'three']);
    expect(j.projectAgents('other'), isEmpty);
  });
  testWidgets(
    'save a command, preview before running and create a note only on click',
    (t) async {
      uiLanguage = 'en';
      final dir = await t.runAsync(
        () => Directory.systemTemp.createTemp('oms-recipe'),
      );
      addTearDown(() async {
        await dir!.delete(recursive: true);
      });
      final ai = FakeAI();
      final writes = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: CommandStudio(
            colors: const IslandColors(),
            dir: dir,
            initial: '',
            source: 'Example',
            close: () {},
            search: (_) {},
            client: ai,
            bridge: (op, v) async {
              writes.add(v);
              return 'ok';
            },
          ),
        ),
      );
      Future<void> wait() async {
        for (var i = 0; i < 40; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await t.pump(const Duration(milliseconds: 40));
          if (find.byType(LinearProgressIndicator).evaluate().isEmpty) break;
        }
      }

      await wait();
      await t.enterText(find.byType(TextField).first, 'Extract');
      await t.enterText(find.byType(TextField).last, 'Find tasks');
      await t.tap(find.text('Preview'));
      await t.pumpAndSettle();
      await t.tap(find.text('Create note').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Save'));
      await wait();
      expect(ai.sent, isEmpty);
      expect(
        find.text('Review'),
        findsOneWidget,
        reason: t
            .widgetList<Text>(find.byType(Text))
            .map((t) => t.data)
            .join('|'),
      );
      await t.tap(find.text('Review'));
      await t.pump();
      expect(ai.sent, isEmpty);
      await t.tap(find.text('Send to ChatGPT'));
      await t.pumpAndSettle();
      expect(ai.sent.single, contains('Example'));
      expect(writes, isEmpty);
      await t.tap(find.text('Create note'));
      await t.pumpAndSettle();
      expect(writes, ['Draft']);
      final saved = SearchPrefs(dir);
      await t.runAsync(saved.read);
      expect(Recipe.read(saved.data).single.name, 'Extract');
      expect(saved.data.toString(), isNot(contains('Example')));
    },
  );
}
