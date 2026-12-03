import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/l10n.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/system_events.dart';
import 'package:island_bot/uk.dart';
import 'package:island_bot/widget_layout.dart';
import 'package:island_bot/widget_tiles.dart';

void main() {
  tearDown(() => uiLanguage = 'en');

  test(
    'English is the fallback and all three explicit choices survive restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('oms-languages-');
      addTearDown(() => dir.delete(recursive: true));
      expect((await IslandPreferences.load(directory: dir)).language, 'en');
      uiLanguage = 'unsupported';
      expect(tr('Настройки', 'Settings'), 'Settings');
      for (final code in ['uk', 'ru', 'en']) {
        await IslandPreferences(language: code).save(directory: dir);
        final saved = await IslandPreferences.load(directory: dir);
        expect(saved.language, code);
        uiLanguage = saved.language;
        expect(
          tr('Настройки', 'Settings'),
          {'en': 'Settings', 'uk': 'Налаштування', 'ru': 'Настройки'}[code],
        );
      }
    },
  );

  test('Ukrainian dates, widgets, dynamic messages and device events', () {
    uiLanguage = 'uk';
    expect(months[11], 'грудня');
    expect(days.last, 'Неділя');
    expect(tileLabels[TileKind.clock]!.$1, 'Годинник');
    expect(SystemKind.brightness.label(english), 'Яскравість');
    expect(
      const SystemSignal(
        SystemKind.battery,
        level: 3,
      ).title(const EventPreferences(), english: english),
      'Низький заряд',
    );
    expect(
      const SystemSignal(
        SystemKind.audio,
        name: 'My USB mic',
      ).title(const EventPreferences(), english: english),
      'My USB mic',
    );
    expect(tr('Чат', 'Chat', 'Розмова'), 'Розмова');
  });

  test('every two-literal UI translation has a Ukrainian label', () {
    // Dynamic messages must carry an inline third argument. Ordinary pairs
    // are keyed by the English literal, including any intentional whitespace.
    final pair = RegExp(
      r"""\b(?:tr|t)\(\s*r?'(?:[^'\\]|\\.)*'\s*,\s*(r?)'((?:[^'\\]|\\.)*)'\s*,?\s*\)""",
    );
    final missing = <String>{};
    var checked = 0;
    for (final file in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      if (!file.path.endsWith('.dart')) continue;
      for (final match in pair.allMatches(file.readAsStringSync())) {
        final literal = match[2]!;
        final key = match[1] == 'r'
            ? literal
            : literal.replaceAll(r'\n', '\n').replaceAll(r"\'", "'");
        if ((ukrainianLabels[key] ?? '').trim().isEmpty) {
          missing.add(file.path + ' → ' + key);
        }
        checked++;
      }
    }
    expect(checked, greaterThan(500));
    expect(missing, isEmpty);
  });
}
