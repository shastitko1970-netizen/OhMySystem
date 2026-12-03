import 'package:island_bot/l10n.dart' show uiLanguage;
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/island_tabs.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  final highlight = find.byKey(const ValueKey('island-tab-highlight'));
  final taps = <int>[];
  Widget strip(
    int selected, {
    bool reduced = false,
    bool busy = false,
    bool unread = false,
  }) => MaterialApp(
    home: Center(
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: IslandTabs(
          selected: selected,
          onSelect: taps.add,
          colors: const IslandColors(),
          busy: busy,
          unread: unread,
        ),
      ),
    ),
  );

  testWidgets(
    'fixed-size strip keeps one highlight and moves it between targets',
    (tester) async {
      await tester.pumpWidget(strip(0));
      expect(tester.getSize(find.byType(IslandTabs)), const Size(188, 36));
      final start = tester.getCenter(highlight).dx;
      await tester.tap(find.text('Фокус'));
      await tester.tap(find.text('Codex'));
      await tester.tap(find.byIcon(Icons.music_note_rounded));
      expect(taps, [0, 1, 2]);
      await tester.pumpWidget(strip(2));
      await tester.pump(const Duration(milliseconds: 100));
      final middle = tester.getCenter(highlight).dx;
      await tester.pumpAndSettle();
      final end = tester.getCenter(highlight).dx;
      expect(start, lessThan(middle));
      expect(middle, lessThan(end));
      expect(end, tester.getCenter(find.byIcon(Icons.music_note_rounded)).dx);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion snaps and activity does not change the label', (
    tester,
  ) async {
    await tester.pumpWidget(strip(0, reduced: true));
    await tester.pumpWidget(strip(1, reduced: true, busy: true, unread: true));
    expect(find.text('Codex'), findsOneWidget);
    expect(find.text('Фокус'), findsOneWidget);
    expect(
      tester.getCenter(highlight).dx,
      closeTo(tester.getCenter(find.text('Codex')).dx, 0.1),
    );
    expect(find.byType(AnimatedPositioned), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
