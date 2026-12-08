import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/focus_timer.dart';
import 'package:island_bot/l10n.dart';
import 'package:island_bot/media_panel.dart';
import 'package:island_bot/system_events.dart';
import 'package:island_bot/widget_layout.dart';
import 'package:island_bot/widget_tiles.dart';

class _Player extends MediaController {
  @override
  Map<String, Object?>? get track => {
    'title': 'Lights',
    'artist': 'Night Radio',
    'subtitle': 'Evening show',
    'playing': true,
  };
}

void main() {
  late TileData data;
  final opened = <TileKind>[];
  setUp(() {
    english = true;
    opened.clear();
    data = TileData(
      now: DateTime(2026, 12, 3),
      timer: FocusTimer(),
      player: _Player(),
      toggleTimer: () {},
      open: opened.add,
      agentName: 'Claude',
      project: 'Sandbox',
      task: 'Running',
      tasks: 1,
      pocket: 0,
      lastFile: '',
      copies: 0,
      recording: false,
      voicePhase: 'retry',
      voiceRecent: true,
      projectsCount: 2,
    );
  });
  tearDown(() {
    english = false;
    data.player.dispose();
  });
  Future<void> row(
    WidgetTester t,
    double width,
    List<TileKind> pins, {
    bool subtitle = true,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: pinnedSideWidth(pins.length, width),
              height: 200,
              child: SidePins(
                pins: pins,
                tiles: [
                  TileSpec(
                    TileKind.music,
                    fill: TileFill.artwork,
                    showSubtitle: subtitle,
                  ),
                ],
                data: data,
                note: '',
                open: opened.add,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
  }

  test(
    'portrait and artwork survive migration and reject inapplicable artwork',
    () {
      const spec = TileSpec(
        TileKind.music,
        fill: TileFill.artwork,
        size: TileSize.tall,
        showSubtitle: false,
      );
      final restored = TileSpec.parse(spec.toJson())!;
      expect(restored.toJson(), spec.toJson());
      expect((restored.w, restored.h), (1, 2));
      expect(
        TileSpec.parse({...spec.toJson(), 'kind': 'clock'})!.fill,
        TileFill.landscape,
      );
      expect(pinnedSideWidth(3, 816), 436);
      expect(pinnedSideWidth(0, 816), 0);
      expect(pinnedSideWidth(2, 500), 120);
    },
  );
  testWidgets('dictation and projects tiles can be pinned and opened', (
    t,
  ) async {
    for (final kind in [TileKind.dictation, TileKind.projects]) {
      expect(TileSpec.parse(tileDefaults[kind]!.toJson())?.kind, kind);
    }
    await row(t, 816, [TileKind.dictation, TileKind.projects]);
    expect(find.text('Recover text'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    await t.tap(find.text('Recover text'));
    await t.tap(find.text('Open projects'));
    expect(opened, [TileKind.dictation, TileKind.projects]);
  });
  testWidgets(
    'english side pins stay horizontal and preserve the selected agent and metadata',
    (t) async {
      const pins = [TileKind.music, TileKind.calendar, TileKind.codex];
      await row(t, 816, pins);
      expect(find.text('Claude'), findsOneWidget);
      expect(find.text('Evening show'), findsOneWidget);
      expect(find.text('3 December'), findsOneWidget);
      expect(find.byType(MediaArtwork), findsNothing);
      expect(
        t.getTopLeft(find.byKey(const ValueKey(TileKind.music))).dy,
        t.getTopLeft(find.byKey(const ValueKey(TileKind.codex))).dy,
      );
      await row(t, 816, pins, subtitle: false);
      expect(find.text('Evening show'), findsNothing);
      await row(t, 500, pins);
      for (var i = 0; i < 2; i++) {
        await t.tap(find.byTooltip('Next widget'));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('Sandbox'));
      await t.pump();
      expect(opened, [TileKind.codex]);
    },
  );
  testWidgets(
    'system tiles use native readings, commit volume once, and open allowlisted tools',
    (t) async {
      final calls = <MethodCall>[];
      final m = t.binding.defaultBinaryMessenger;
      m.setMockMethodCallHandler(SystemMonitor.channel, (call) async {
        calls.add(call);
        if (call.method == 'stats')
          return {
            'cpu': 17,
            'ram': 49,
            'volume': 22,
            'battery': 57,
            'charging': true,
          };
        return true;
      });
      addTearDown(
        () => m.setMockMethodCallHandler(SystemMonitor.channel, null),
      );
      await row(t, 816, [TileKind.system, TileKind.battery, TileKind.volume]);
      await t.pump();
      for (final level in ['17%', '49%', '57%', '22%']) {
        expect(find.text(level), findsOneWidget);
      }
      await t.tap(find.byTooltip('Mute'));
      await t.pump();
      expect(calls.where((c) => c.method == 'setMuted').single.arguments, true);
      await t.drag(find.byType(Slider), const Offset(28, 0));
      await t.pump();
      expect(
        calls.where((c) => c.method == 'setVolume').single.arguments,
        greaterThan(22),
      );
      await row(t, 816, [TileKind.calculator]);
      await t.tap(find.byTooltip('Calculator'));
      await t.pump();
      expect(
        calls.where((c) => c.method == 'openTool').single.arguments,
        'calculator',
      );
      expect(opened, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
}
