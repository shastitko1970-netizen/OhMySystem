import 'package:island_bot/l10n.dart' show uiLanguage;
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/desktop.dart';
import 'package:island_bot/focus_timer.dart';
import 'package:island_bot/media_panel.dart';
import 'package:island_bot/preferences.dart';
import 'package:island_bot/widget_board.dart';
import 'package:island_bot/widget_layout.dart';
import 'package:island_bot/widget_tiles.dart';
import 'package:material_ui/material_ui.dart';

class _Player extends MediaController {
  final commands = <String>[];
  @override
  Map<String, Object?> get track => {
    'title': 'Paper Stars',
    'artist': 'Test artist',
    'position': 34,
    'duration': 100,
    'playing': true,
    'canPrevious': true,
    'canNext': true,
    'canToggle': true,
  };

  @override
  Future<void> request([String method = 'current']) async {
    commands.add(method);
  }
}

class _Board {
  _Board(this.tiles);
  List<TileSpec> tiles;
  final player = _Player();
  final timer = FocusTimer();
  final opened = <TileKind>[];
  final now = DateTime(2026, 12, 3, 8, 7);
  Iterable<TileKind> get order => tiles.map((t) => t.kind);

  Future<void> show(
    WidgetTester tester, {
    double width = 750,
    double height = 445,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: width,
              height: height,
              child: StatefulBuilder(
                builder: (context, setState) => WidgetBoard(
                  colors: const IslandColors(),
                  // Keep disk-backed notes isolated from the host's real notebook.
                  active: false,
                  tiles: tiles,
                  change: (items) => setState(() => tiles = items),
                  data: TileData(
                    now: now,
                    player: player,
                    timer: timer,
                    toggleTimer: () => setState(() => timer.toggle(now)),
                    open: opened.add,
                    project: 'IslandBot',
                    task: 'Проверяю интерфейс',
                    tasks: 1,
                    pocket: 2,
                    lastFile: 'readme.md',
                    copies: 17,
                    recording: true,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Finder _card(TileKind kind) => find.byKey(ValueKey(kind));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => uiLanguage = 'ru');
  test('packs mixed sizes in two to four columns, reusing gaps', () {
    const items = [
      TileSpec(TileKind.music, size: TileSize.large),
      TileSpec(TileKind.codex, size: TileSize.wide),
      TileSpec(TileKind.clock),
      TileSpec(TileKind.calendar),
    ];
    for (final count in [2, 3, 4]) {
      final cells = tileCells(items, count);
      for (var i = 0; i < items.length; i++) {
        final rect = cells[i];
        expect(rect.width, items[i].w);
        expect(rect.height, items[i].h);
        expect(rect.right, lessThanOrEqualTo(count));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(cells.take(i).any(rect.overlaps), isFalse);
      }
    }
    expect(tileCells(items, 3).skip(2), const [
      Rect.fromLTWH(2, 0, 1, 1),
      Rect.fromLTWH(2, 1, 1, 1),
    ]);
    final moved = moveTile(items, TileKind.calendar, TileKind.music);
    expect(moved.first.kind, TileKind.calendar);
    expect(items.first.kind, TileKind.music);
    expect(moveTile(items, TileKind.files, TileKind.music), items);
  });

  test(
    'filters damaged layouts without replacing intentionally empty boards',
    () {
      expect(readTiles([]), isEmpty);
      expect(readTiles(null), starterTiles);
      expect(
        readTiles([
          null,
          {'kind': 'retired'},
        ]),
        starterTiles,
      );
      expect(readTiles(List.filled(33, {'kind': 'clock'})), starterTiles);
      final parsed = readTiles([
        {
          'kind': 'clock',
          'size': 'unknown',
          'base': -1,
          'accent': 0x1000000,
          'photo': 'https://example.invalid/cover.png',
        },
        {'kind': 'clock', 'size': 'large'},
        {'kind': 'files', 'fill': 'solid'},
      ]);
      expect(parsed.map((t) => t.kind), [TileKind.clock, TileKind.files]);
      expect(parsed.first.toJson(), tileDefaults[TileKind.clock]!.toJson());
      expect(parsed.last.fill, TileFill.solid);
    },
  );

  test(
    'preferences round-trip reordered tiles, photo and empty layout',
    () async {
      final folder = await Directory.systemTemp.createTemp('island-tiles-');
      addTearDown(() => folder.delete(recursive: true));
      const tiles = [
        TileSpec(
          TileKind.notes,
          size: TileSize.large,
          fill: TileFill.photo,
          base: 0x012345,
          accent: 0xfedcba,
          photo: r'C:\Pictures\Мой фон.webp',
        ),
        TileSpec(TileKind.music, size: TileSize.wide, fill: TileFill.landscape),
      ];
      await const IslandPreferences(tiles: tiles)
          .copyWith(idleSeconds: 180)
          .save(directory: folder);
      final loaded = await IslandPreferences.load(directory: folder);
      expect(loaded.tiles.map((t) => t.toJson()), tiles.map((t) => t.toJson()));
      expect(loaded.tiles.first.background, const Color(0xff012345));
      expect(loaded.tiles.first.tint, const Color(0xfffedcba));
      await loaded.copyWith(tiles: []).save(directory: folder);
      expect((await IslandPreferences.load(directory: folder)).tiles, isEmpty);
    },
  );

  testWidgets('board adapts columns and contains all widget sizes', (
    tester,
  ) async {
    final board = _Board([for (final kind in TileKind.values) TileSpec(kind)]);
    addTearDown(board.player.dispose);
    for (final (width, cols) in [
      (468.0, 2),
      (505.0, 3),
      (683.0, 3),
      (684.0, 4),
      (768.0, 4),
    ]) {
      await board.show(tester, width: width, height: 380);
      final top = tester.getTopLeft(_card(TileKind.music)).dy;
      final row = TileKind.values.where(
        (k) => tester.getTopLeft(_card(k)).dy == top,
      );
      expect(row.length, cols);
      expect(tester.takeException(), isNull);
    }
    for (final size in TileSize.values) {
      board.tiles = [for (final k in TileKind.values) TileSpec(k, size: size)];
      await board.show(tester, width: 468, height: 360);
      expect(find.byType(LiveTile), findsNWidgets(TileKind.values.length));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('editor handles drag, arrow reorder, undo and default reset', (
    tester,
  ) async {
    final board = _Board(const [
      TileSpec(TileKind.clock),
      TileSpec(TileKind.focus),
      TileSpec(TileKind.files),
    ]);
    addTearDown(board.player.dispose);
    await board.show(tester);
    await _tap(tester, find.text('Настроить'));
    final first = _card(TileKind.clock);
    await tester.drag(
      first,
      tester.getCenter(_card(TileKind.files)) - tester.getCenter(first),
    );
    await tester.pumpAndSettle();
    expect(board.order, [TileKind.focus, TileKind.files, TileKind.clock]);
    await _tap(tester, find.byTooltip('Отменить изменение'));
    expect(board.order, [TileKind.clock, TileKind.focus, TileKind.files]);
    await _tap(
      tester,
      find.descendant(of: first, matching: find.byTooltip('Сдвинуть вперёд')),
    );
    expect(board.order, [TileKind.focus, TileKind.clock, TileKind.files]);
    await _tap(tester, find.byTooltip('Вернуть исходный набор'));
    expect(board.tiles, starterTiles);
    expect(board.opened, isEmpty);
  });

  testWidgets(
    'gallery adds once, edits sizes and colors, removes and restores',
    (tester) async {
      final board = _Board([]);
      addTearDown(board.player.dispose);
      await board.show(tester);
      await _tap(tester, find.text('Выбрать виджеты'));
      expect(find.text('Все виджеты'), findsOneWidget);
      await _tap(tester, find.text('Часы'));
      expect(board.order, [TileKind.clock]);
      for (final (title, size) in [
        ('2 × 1', TileSize.wide),
        ('2 × 2', TileSize.large),
        ('1 × 1', TileSize.small),
      ]) {
        await _tap(tester, find.text(title));
        expect(board.tiles.single.size, size);
      }
      for (final (title, fill) in [
        ('Цвет', TileFill.solid),
        ('Сияние', TileFill.glow),
        ('Пейзаж', TileFill.landscape),
      ]) {
        await _tap(tester, find.text(title));
        expect(board.tiles.single.fill, fill);
      }
      await tester.enterText(find.byType(TextFormField).first, '#012345');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, 'AB34EF');
      await tester.pumpAndSettle();
      expect(board.tiles.single.base, 0x012345);
      expect(board.tiles.single.accent, 0xab34ef);
      final messenger = tester.binding.defaultBinaryMessenger;
      var picks = 0;
      messenger.setMockMethodCallHandler(Desktop.channel, (call) async {
        expect(call.method, 'pickWidgetPhoto');
        picks++;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(Desktop.channel, null),
      );
      await _tap(tester, find.text('Фото'));
      expect(picks, 1);
      expect(board.tiles.single.fill, TileFill.landscape);
      await _tap(tester, find.text('Готово'));
      await _tap(tester, find.byTooltip('Добавить'));
      await _tap(tester, find.text('Часы'));
      expect(board.tiles.length, 1);
      await _tap(tester, find.text('Убрать'));
      expect(board.tiles, isEmpty);
      await _tap(tester, find.text('Настроить'));
      await _tap(tester, find.byTooltip('Отменить изменение'));
      expect(board.tiles.single.accent, 0xab34ef);
    },
  );

  testWidgets(
    'narrow editor scrolls to controls without activating the live tile',
    (tester) async {
      final board = _Board([tileDefaults[TileKind.focus]!]);
      addTearDown(board.player.dispose);
      await board.show(tester, width: 468, height: 365);
      await _tap(tester, find.text('Настроить'));
      await _tap(tester, _card(TileKind.focus));
      await _tap(tester, find.text('2 × 2'));
      await _tap(tester, find.text('Сияние'));
      expect(board.tiles.single.size, TileSize.large);
      expect(board.timer.running, isFalse);
      expect(board.opened, isEmpty);
      await _tap(tester, find.byTooltip('Назад'));
      await _tap(tester, find.text('Готово'));
      expect(find.text('Мой остров'), findsOneWidget);
    },
  );

  testWidgets('live transport and focus controls do not trigger navigation', (
    tester,
  ) async {
    final board = _Board([for (final kind in TileKind.values) TileSpec(kind)]);
    addTearDown(board.player.dispose);
    await board.show(tester);
    for (final t in [
      '08:07',
      '3 декабря',
      'Paper Stars',
      'Проверяю интерфейс',
      'readme.md',
      '17 в истории',
    ]) {
      expect(find.text(t), findsWidgets);
    }
    for (final label in ['Предыдущий', 'Пауза', 'Следующий']) {
      await _tap(tester, find.byTooltip(label));
    }
    expect(board.player.commands, ['previous', 'toggle', 'next']);
    await _tap(tester, find.byTooltip('Начать фокус'));
    expect(board.timer.running, isTrue);
    expect(find.text('Таймер запущен'), findsOneWidget);
    await _tap(tester, find.byTooltip('Приостановить фокус'));
    expect(board.timer.running, isFalse);
    expect(board.opened, isEmpty);
    for (final kind in [
      TileKind.codex,
      TileKind.files,
      TileKind.clipboard,
      TileKind.notes,
    ]) {
      await _tap(tester, _card(kind));
    }
    expect(board.opened, [
      TileKind.codex,
      TileKind.files,
      TileKind.clipboard,
      TileKind.notes,
    ]);
  });
}
