import 'package:island_bot/l10n.dart' show uiLanguage;
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/activity_card.dart';
import 'package:island_bot/codex_events.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

final _start = DateTime.utc(2026, 12, 3, 10);
CodexEvent _step(int n, {String id = 'a', String? message}) => CodexEvent(
  id,
  CodexPhase.progress,
  '',
  _start.add(Duration(seconds: n)),
  true,
  'Проект $id',
  message ?? 'Шаг $id$n',
  'Действие $n',
);

Future<void> _mount(
  WidgetTester tester,
  Map<String, List<CodexEvent>> history, {
  bool reduced = false,
}) => tester.pumpWidget(
  MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Material(
        child: Center(
          child: SizedBox(
            width: 322,
            height: 111,
            child: ActivityCard(
              active: {for (final id in history.keys) id: _start},
              details: {
                for (final e in history.entries)
                  if (e.value.isNotEmpty) e.key: e.value.last,
              },
              history: history,
              now: _start.add(const Duration(seconds: 42)),
              colors: const IslandColors(text: Color(0xffbaddec)),
              accent: const Color(0xff55cc88),
              source: const SizedBox(
                width: 90,
                height: 25,
                child: Text('Источник'),
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => uiLanguage = 'ru');
  testWidgets(
    'history follows the latest unless the user selected an earlier step',
    (tester) async {
      final steps = [_step(1), _step(2), _step(3)];
      final history = {'a': steps};
      await _mount(tester, history);
      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('Шаг a3'), findsOneWidget);
      expect(find.text('00:42'), findsOneWidget);
      expect(find.text('Источник'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('Шаг a3')).style!.color,
        const Color(0xffbaddec),
      );
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Шаг a3'), findsOneWidget);
      expect(find.text('Шаг a2'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('Шаг a3'), findsNothing);
      expect(find.text('40 с назад'), findsOneWidget);
      steps.add(_step(4));
      await _mount(tester, history);
      expect(find.text('2/4'), findsOneWidget);
      expect(find.text('Шаг a2'), findsOneWidget);
      steps.removeAt(0);
      await _mount(tester, history);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('Шаг a2'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.arrow_forward_rounded));
      await tester.pumpAndSettle();
      expect(find.text('Шаг a3'), findsOneWidget);
      await tester.tap(find.text('2/3'));
      await tester.pumpAndSettle();
      expect(find.text('Шаг a4'), findsOneWidget);
      steps.add(_step(5));
      await _mount(tester, history);
      await tester.pumpAndSettle();
      expect(find.text('Шаг a5'), findsOneWidget);
      expect(find.text('4/4'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'independent task cursors and immediate switching with reduced motion',
    (tester) async {
      final history = {
        'a': [_step(1), _step(2), _step(3)],
        'b': [_step(1, id: 'b')],
      };
      await _mount(tester, history, reduced: true);
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pump();
      expect(find.text('Шаг a2'), findsOneWidget);
      expect(find.text('Шаг a3'), findsNothing);
      await tester.tap(find.text('1/2'));
      await tester.pump();
      expect(find.text('Проект b'), findsOneWidget);
      expect(find.text('Шаг b1'), findsOneWidget);
      expect(find.text('Активных запросов: 2'), findsOneWidget);
      history['a']!.add(_step(4));
      await _mount(tester, history, reduced: true);
      await tester.tap(find.text('2/2'));
      await tester.pump();
      expect(find.text('2/4'), findsOneWidget);
      expect(find.text('Шаг a2'), findsOneWidget);
      history.remove('a');
      await _mount(tester, history, reduced: true);
      expect(find.text('Шаг b1'), findsOneWidget);
      expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'long progress scrolls within its section and resets on a different step',
    (tester) async {
      final long = 'Процесс проверки файлов. ' * 7;
      await _mount(tester, {
        'a': [_step(1), _step(2, message: long)],
      });
      final view = find.byType(SingleChildScrollView);
      await tester.drag(view, const Offset(0, -70));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        greaterThan(0),
      );
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        0,
      );
      expect(find.text('Шаг a1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
