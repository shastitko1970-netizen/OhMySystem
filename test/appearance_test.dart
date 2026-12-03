import 'package:island_bot/l10n.dart' show uiLanguage;
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/appearance.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => uiLanguage = 'ru');
  late IslandPreferences prefs;
  late bool previewed, closed;
  late int changes;

  Future<void> open(WidgetTester tester) async {
    prefs = const IslandPreferences(desktopStatus: false);
    closed = previewed = false;
    changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 500,
            height: 490,
            child: StatefulBuilder(
              builder: (_, update) => Appearance(
                preferences: prefs,
                change: (value) => update(() {
                  prefs = value;
                  changes++;
                }),
                preview: () => previewed = true,
                onClose: () => closed = true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
  }

  testWidgets('presets, timeout, preview, reset and close are independent', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Сирень');
    expect(prefs.accent, 'lilac');
    expect(prefs.colors.accent, const Color(0xffc7adff));
    await tap(tester, 'Бумага');
    expect(prefs.colors.background.computeLuminance(), greaterThan(0.8));
    await tap(tester, 'Никогда');
    await tap(tester, 'Показать');
    expect(previewed, isTrue);
    await tap(tester, 'Сбросить цвета');
    expect(prefs.colors.toJson(), const IslandColors().toJson());
    expect(prefs.idleSeconds, 0);
    expect(prefs.desktopStatus, isFalse);
    await tester.tap(find.byTooltip('Закрыть оформление'));
    expect(closed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'edits all color roles and warns about contrast without accepting broken hex',
    (tester) async {
      await open(tester);
      for (final (role, hex) in [
        ('Фон', '#010203'),
        ('Карточка', '102030'),
        ('Акцент', '#aAbBcC'),
        ('Текст', '010203'),
        ('Вторичный', '#223344'),
      ]) {
        await tap(tester, role);
        await tester.enterText(find.byType(TextField), hex);
        await tester.pump();
      }
      expect(prefs.colors.toJson(), {
        'background': 0x010203,
        'panel': 0x102030,
        'accent': 0xaabbcc,
        'text': 0x010203,
        'muted': 0x223344,
      });
      expect(find.textContaining('Низкий контраст'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '#badZZZ');
      await tester.pump();
      expect(changes, 5);
      expect(prefs.colors.muted, const Color(0xff223344));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('dragging previews locally and commits once when released', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(Slider), findsNWidgets(3));
    final slider = find.byType(Slider).first;
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(-60, 0));
    await tester.pump();
    expect(changes, 0);
    await gesture.up();
    await tester.pump();
    expect(changes, 1);
    expect(prefs.colors.accent, const TypeMatcher<Color>());
    expect(prefs.colors.accent.toARGB32() & 0xffff, 0xefcd);
    expect(prefs.colors.accent, isNot(const Color(0xffa7efcd)));
    expect(tester.takeException(), isNull);
  });
}
