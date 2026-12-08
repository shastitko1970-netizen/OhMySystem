import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/widget_layout.dart';

void main() {
  late Directory root;
  late Directory directory;
  late File file;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('islandbot-prefs-');
    directory = Directory.fromUri(root.uri.resolve('profile'));
    file = File.fromUri(directory.uri.resolve('preferences.json'));
  });

  tearDown(() => root.delete(recursive: true));

  test(
    'edge size, island shortcut and reordered left pins round trip',
    () async {
      final prefs = const IslandPreferences(
        launcherSize: 0,
        launcherEdgeSize: 3,
        islandHotkey: false,
        pinsOnLeft: true,
        pins: [TileKind.codex, TileKind.dictation],
      ).movePin(TileKind.dictation, -1);
      await prefs.save(directory: directory);
      final saved = await IslandPreferences.load(directory: directory);
      expect(saved.launcherSize, 0);
      expect(saved.launcherEdgeSize, 3);
      expect(saved.islandHotkey, false);
      expect(saved.pinsOnLeft, true);
      expect(saved.pins, [TileKind.dictation, TileKind.codex]);
    },
  );

  Future<void> expectDefaults() async {
    final prefs = await IslandPreferences.load(directory: directory);
    expect(prefs.accent, 'mint');
    expect(prefs.idleSeconds, 60);
    expect(prefs.startWithoutRepeat, isTrue);
  }

  test('a missing profile uses defaults without creating files', () async {
    await expectDefaults();
    expect(await directory.exists(), isFalse);
  });

  test('creates and replaces settings with every supported timeout', () async {
    for (final seconds in [0, 15, 60, 180]) {
      await IslandPreferences(
        accent: 'apricot',
        idleSeconds: seconds,
      ).save(directory: directory);
      final prefs = await IslandPreferences.load(directory: directory);
      expect(prefs.accent, 'apricot');
      expect(prefs.idleSeconds, seconds);
      expect(await directory.list().map((f) => f.path).toList(), [file.path]);
    }
  });

  test('rejects malformed, unsupported and invalid data', () async {
    await directory.create();
    for (final value in [
      '{',
      'null',
      '[]',
      '{"version":2,"accent":"rose","idleSeconds":15}',
      '{"accent":"rose","idleSeconds":16}',
      '{"accent":"rose","idleSeconds":"15"}',
      '{"accent":"RED","idleSeconds":0}',
      '{"accent":"","idleSeconds":0}',
      '{"accent":123,"idleSeconds":0}',
      '{"accent":"${'a' * 100}","idleSeconds":0}',
    ]) {
      await file.writeAsString(value);
      await expectDefaults();
    }
    await file.writeAsBytes([0xff]);
    await expectDefaults();
  });

  test('invalid choices leave saved preferences intact', () async {
    await const IslandPreferences(accent: 'pink').save(directory: directory);
    await const IslandPreferences(idleSeconds: -1).save(directory: directory);
    final prefs = await IslandPreferences.load(directory: directory);
    expect(prefs.accent, 'pink');
  });

  test('legacy profiles retain their accent on black', () async {
    await directory.create();
    await file.writeAsString(
      '{"version":1,"accent":"honey","idleSeconds":180,"desktopStatus":false}',
    );
    final prefs = await IslandPreferences.load(directory: directory);
    expect(prefs.colors.accent, const Color(0xffffd776));
    expect(prefs.colors.background, const Color(0xff000000));
    expect(prefs.colors.panel, const Color(0xff202126));
    expect(prefs.idleSeconds, 180);
    expect(prefs.desktopStatus, isFalse);
    expect(prefs.startWithoutRepeat, isTrue);
  });

  test(
    'new Spotify lists default to no repeat and preserve an explicit override',
    () async {
      await directory.create();
      await file.writeAsString(
        '{"accent":"rose","idleSeconds":15,"startWithoutRepeat":"true"}',
      );
      final prefs = await IslandPreferences.load(directory: directory);
      expect(prefs.startWithoutRepeat, isTrue);
      await prefs
          .copyWith(startWithoutRepeat: true)
          .copyWith(language: 'uk')
          .save(directory: directory);
      final enabled = await IslandPreferences.load(directory: directory);
      expect(enabled.startWithoutRepeat, isTrue);
      expect(enabled.accent, 'rose');
      await enabled
          .copyWith(startWithoutRepeat: false)
          .save(directory: directory);
      final disabled = await IslandPreferences.load(directory: directory);
      expect(disabled.startWithoutRepeat, isFalse);
      expect(disabled.language, 'uk');
    },
  );

  test(
    'all five custom colors persist when editing unrelated settings',
    () async {
      const colors = IslandColors(
        background: Color(0xff000000),
        panel: Color(0xffffffff),
        accent: Color(0xff010203),
        text: Color(0xffa9bbcd),
        muted: Color(0xff9900ee),
      );
      final prefs = const IslandPreferences()
          .copyWith(colors: colors)
          .copyWith(idleSeconds: 0)
          .copyWith(desktopStatus: false);
      await prefs.save(directory: directory);
      final loaded = await IslandPreferences.load(directory: directory);
      expect(loaded.colors.toJson(), colors.toJson());
      expect(loaded.idleSeconds, 0);
      expect(loaded.desktopStatus, isFalse);
      final reset = loaded.copyWith(resetColors: true);
      expect(reset.colors.toJson(), const IslandColors().toJson());
      expect(reset.idleSeconds, 0);
      expect(reset.desktopStatus, isFalse);
    },
  );

  test(
    'invalid optional palette falls back without losing other settings',
    () async {
      await directory.create();
      await file.writeAsString(
        '{"accent":"sky","idleSeconds":15,"colors":{"panel":30000000,"text":"wrong"}}',
      );
      final prefs = await IslandPreferences.load(directory: directory);
      expect(prefs.colors.accent, const Color(0xff95ceff));
      expect(prefs.idleSeconds, 15);
      expect(prefs.customColors, isNull);
    },
  );

  test('an inaccessible settings directory is nonfatal', () async {
    await File(directory.path).writeAsString('occupied');
    await const IslandPreferences().save(directory: directory);
    await expectDefaults();
  });
}
