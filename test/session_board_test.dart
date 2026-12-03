import 'package:island_bot/l10n.dart' show uiLanguage;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/session_board.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  late SessionJournal journal;
  final now = DateTime(2026, 12, 3, 11, 43, 10);
  final start = CodexEvent(
    'a',
    CodexPhase.started,
    '',
    now,
    true,
    'Лаборатория',
  );
  final step = CodexEvent(
    'a',
    CodexPhase.progress,
    '',
    now.add(const Duration(seconds: 3)),
    true,
    'Лаборатория',
    'Проверяю результат',
    null,
    true,
  );

  setUp(() => journal = SessionJournal());
  tearDown(() => journal.dispose());

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 468,
            height: 385,
            child: SessionBoard(journal: journal, colors: const IslandColors()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  test('one task per turn, expiry, memory cap and reset', () {
    journal
      ..record(start)
      ..record(start)
      ..record(step);
    expect(journal.length, 1);
    expect(journal.activeCount, 1);
    journal.expire('a');
    expect(journal.activeCount, 0);
    journal.record(start);
    expect(journal.activeCount, 0);
    for (var i = 0; i < 90; i++) {
      journal.record(CodexEvent('done-$i', CodexPhase.completed, 'Ответ $i'));
    }
    expect(journal.length, 64);
    journal.clear();
    expect(journal.length, 0);
  });

  testWidgets('preserves trace and hook answer regardless of delivery order', (
    tester,
  ) async {
    journal
      ..record(start)
      ..record(step)
      ..record(step)
      ..record(
        CodexEvent(
          'a',
          CodexPhase.progress,
          '',
          now.add(const Duration(seconds: 5)),
          true,
          'Лаборатория',
          'Выполнена команда',
          'Выполнена команда',
        ),
      )
      ..record(
        const CodexEvent('a', CodexPhase.completed, 'Строка 1\nСтрока 2'),
      )
      ..record(
        CodexEvent(
          'a',
          CodexPhase.completed,
          'Резервный ответ',
          now.add(const Duration(seconds: 10)),
          true,
          'Лаборатория',
        ),
      )
      ..record(const CodexEvent('a', CodexPhase.completed));
    expect(journal.activeCount, 0);
    expect(journal.length, 1);
    await show(tester);
    await tap(tester, find.textContaining('Лаборатория'));
    expect(find.byType(SelectableText), findsOneWidget);
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      'Строка 1\nСтрока 2',
    );
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tap(tester, find.byTooltip('Скопировать ответ'));
    expect(copied, 'Строка 1\nСтрока 2');
    await tap(tester, find.text('Ход работы · 2'));
    expect(find.text('Проверяю результат'), findsOneWidget);
    expect(find.text('Выполнена команда'), findsOneWidget);
    expect(find.text('11:43:13'), findsOneWidget);
    await tap(tester, find.byTooltip('К списку задач'));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'filter, search, pin and clear preserve active and pinned tasks',
    (tester) async {
      journal
        ..record(start)
        ..record(step)
        ..record(const CodexEvent('b', CodexPhase.completed, 'Нужное решение'))
        ..record(const CodexEvent('c', CodexPhase.interrupted));
      await show(tester);
      await tap(tester, find.text('История'));
      expect(find.text('Проверяю результат'), findsNothing);
      await tester.enterText(find.byType(TextField), 'РЕШЕНИЕ');
      await tester.pumpAndSettle();
      expect(find.text('Нужное решение'), findsOneWidget);
      await tap(tester, find.byTooltip('Закрепить задачу'));
      await tap(tester, find.byTooltip('Очистить поиск'));
      await tap(tester, find.text('Закреплено'));
      expect(find.text('Нужное решение'), findsOneWidget);
      expect(find.text('Работа остановлена'), findsNothing);
      await tap(tester, find.byTooltip('Очистить историю'));
      await tap(tester, find.text('Удалить'));
      expect(journal.length, 2);
      expect(journal.activeCount, 1);
      journal.record(
        const CodexEvent('c', CodexPhase.completed, 'Запоздавший ответ'),
      );
      expect(journal.length, 2);
      await tap(tester, find.text('Все · 2'));
      expect(find.text('Нужное решение'), findsOneWidget);
      expect(find.text('Проверяю результат'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'empty hook cannot erase an available public final, only the latest steps are kept',
    (tester) async {
      journal.record(start);
      for (var i = 0; i < 110; i++) {
        journal.record(
          CodexEvent(
            'a',
            CodexPhase.progress,
            '',
            now.add(Duration(seconds: i)),
            true,
            'Лаборатория',
            'Этап $i',
            null,
            true,
          ),
        );
      }
      journal
        ..record(
          CodexEvent(
            'a',
            CodexPhase.completed,
            'Финал',
            now.add(const Duration(seconds: 111)),
            true,
            'Лаборатория',
          ),
        )
        ..record(const CodexEvent('a', CodexPhase.completed));
      await show(tester);
      expect(find.text('Финал'), findsOneWidget);
      await tap(tester, find.text('Финал'));
      await tap(tester, find.text('Ход работы · 96'));
      expect(find.text('Показаны последние 96 шагов'), findsOneWidget);
      expect(find.text('Этап 14'), findsOneWidget);
      expect(find.text('Этап 13'), findsNothing);
      journal.clear();
      await tester.pumpAndSettle();
      expect(find.text('Здесь появятся задачи агентов'), findsOneWidget);
    },
  );
}
