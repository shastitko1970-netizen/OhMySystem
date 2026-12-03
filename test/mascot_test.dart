import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/mascot.dart';

void main() {
  Future<void> show(
    WidgetTester tester, {
    MascotSignal? signal,
    bool expanded = false,
    bool playing = false,
    bool working = false,
    bool fresh = false,
    bool reduced = false,
    double gaze = 0,
  }) async {
    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Center(
          child: IslandMascot(
            expanded: expanded,
            excited: fresh || working,
            gazeX: gaze,
            gazeY: 0,
            working: working,
            fresh: fresh,
            seed: 53,
            signal: signal,
            playing: playing,
          ),
        ),
      ),
    );
  }

  List<Offset> hands(WidgetTester tester) {
    final paint = tester.widget<CustomPaint>(find.byType(CustomPaint));
    final canvas = TestRecordingCanvas();
    paint.painter!.paint(canvas, paint.size);
    return [
      for (final call in canvas.invocations.map((e) => e.invocation))
        if (call.memberName == #drawCircle && call.positionalArguments[1] > 5)
          call.positionalArguments.first as Offset,
    ];
  }

  testWidgets('taps animate independent hands, then settle without a ticker', (
    tester,
  ) async {
    await show(tester);
    expect(tester.getSize(find.byType(IslandMascot)), const Size(48, 40));
    final rest = hands(tester);
    expect(rest, hasLength(2));
    await tester.tap(find.byType(IslandMascot));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    final wave = hands(tester);
    expect(wave.where((hand) => hand.dy < 22), hasLength(1));
    expect(wave.where(rest.contains), hasLength(1));

    await tester.tap(find.byType(IslandMascot));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(hands(tester).every((hand) => hand.dy < 32), isTrue);
    await tester.pump(const Duration(milliseconds: 820));
    expect(hands(tester), rest);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'expanding presents the controls but never interrupts an active high five',
    (t) async {
      await show(t);
      await show(t, expanded: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 610));
      expect(hands(t).last.dy, lessThan(24));
      expect(hands(t).first.dy, greaterThan(30));
      await show(t, expanded: false);
      final left = t.getTopLeft(find.byType(IslandMascot)) + hands(t).first;
      await t.tapAt(left);
      await show(t, expanded: true);
      await t.pump(const Duration(milliseconds: 390));
      expect(hands(t).first.dy, lessThan(22));
      expect(hands(t).last.dy, greaterThan(30));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('an upward flick tosses a token from one palm to the other', (
    tester,
  ) async {
    await show(tester, expanded: true);
    final start = tester.getCenter(find.byType(IslandMascot));
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(0, -14));
    await finger.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    final first = hands(tester);
    expect(first.first.dy, lessThan(first.last.dy));
    await tester.pump(const Duration(milliseconds: 795));
    final second = hands(tester);
    expect(second.first.dy, greaterThan(second.last.dy));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the answer interrupts typing and raises both hands', (
    tester,
  ) async {
    await show(tester, working: true);
    await tester.pump(const Duration(milliseconds: 360));
    final typing = hands(tester);
    expect((typing[0].dy - typing[1].dy).abs(), greaterThan(2));
    await show(tester, fresh: true);
    await tester.pump(const Duration(milliseconds: 430));
    expect(hands(tester).every((hand) => hand.dy < 25), isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion cancels movement and future idle ticks', (
    tester,
  ) async {
    await show(tester);
    final rest = hands(tester);
    await show(tester, gaze: 1);
    await tester.tap(find.byType(IslandMascot));
    await tester.pump(const Duration(milliseconds: 80));
    await show(tester, reduced: true, working: true, gaze: -1);
    await tester.pump(const Duration(seconds: 12));
    expect(hands(tester), rest);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('each palm has its own high five and tracks a held drag', (
    tester,
  ) async {
    await show(tester);
    final origin = tester.getTopLeft(find.byType(IslandMascot));
    for (final side in [0, 1]) {
      final start = origin + hands(tester)[side];
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(Offset(side == 0 ? 7 : -7, -17));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(hands(tester)[side].dy, lessThan(18));
      expect(hands(tester)[1 - side].dy, greaterThan(31));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(hands(tester)[side].dy, lessThan(18));
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'hold and stroke protect contact, then play a queued completion',
    (tester) async {
      await show(tester);
      final center = tester.getCenter(find.byType(IslandMascot));
      final gesture = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 460));
      expect(hands(tester).every((h) => h.dy < 28), isTrue);
      final signal = MascotSignal(MascotEvent.completed);
      await show(tester, signal: signal);
      await gesture.moveBy(const Offset(16, 0));
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 640));
      expect(hands(tester).every((h) => h.dy > 21 && h.dy < 29), isTrue);
      await tester.pump(const Duration(milliseconds: 1250));
      await tester.pump(const Duration(milliseconds: 400));
      expect(hands(tester).every((h) => h.dy < 21), isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('rapid taps produce a dizzy sway instead of repeated waves', (
    tester,
  ) async {
    await show(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byType(IslandMascot));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 140));
    }
    await tester.pump(const Duration(milliseconds: 500));
    final pose = hands(tester);
    expect(pose.every((h) => h.dy < 28), isTrue);
    expect(pose.last.dx - pose.first.dx, greaterThan(27));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'new event identities react once, all palms stay inside the viewport',
    (tester) async {
      for (final event in MascotEvent.values) {
        final signal = MascotSignal(event);
        await show(tester, signal: signal);
        for (int step = 0; step < 25; step++) {
          await show(tester, signal: signal);
          await tester.pump(const Duration(milliseconds: 100));
          for (final h in hands(tester)) {
            expect(h.dx, inInclusiveRange(6.3, 41.7));
            expect(h.dy, inInclusiveRange(6.3, 33.7));
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('ambient gestures release vsync and yield to a tap', (
    tester,
  ) async {
    await show(tester);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.tap(find.byType(IslandMascot));
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 450));
    expect(hands(tester).any((p) => p.dy < 22), isTrue);
    await show(tester, reduced: true);
    await tester.pump(const Duration(seconds: 4));
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('ambient clock is shared and stops after its last listener', (
    tester,
  ) async {
    var frames = 0;
    void count() => frames++;
    islandAmbientFrames.addListener(count);
    await show(tester);
    await tester.pump(const Duration(milliseconds: 1600));
    expect(frames, 50);
    islandAmbientFrames.removeListener(count);
    await tester.pump(const Duration(milliseconds: 64));
    expect(islandAmbientFrames.milliseconds, 1664);
    await show(tester, reduced: true);
    await tester.pump(const Duration(milliseconds: 64));
    expect(islandAmbientFrames.milliseconds, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'ambient clock pauses hidden and resumes inactive without focus',
    (tester) async {
      final binding = tester.binding;
      final original = binding.lifecycleState;
      var frames = 0;
      void count() => frames++;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      islandAmbientFrames.addListener(count);
      try {
        await tester.pump(const Duration(milliseconds: 96));
        expect(frames, 3);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        await tester.pump(const Duration(seconds: 10));
        expect(frames, 3);
        expect(islandAmbientFrames.milliseconds, 96);
        binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump(const Duration(milliseconds: 64));
        expect(frames, 5);
        expect(islandAmbientFrames.milliseconds, 160);
      } finally {
        islandAmbientFrames.removeListener(count);
        binding.handleAppLifecycleStateChanged(
          original ?? AppLifecycleState.resumed,
        );
      }
      expect(islandAmbientFrames.milliseconds, 0);
    },
  );

  testWidgets('autonomous routine changes even with no input', (tester) async {
    await show(tester);
    final poses = <Offset>{};
    for (var i = 0; i < 80; i++) {
      await tester.pump(const Duration(milliseconds: 120));
      poses.add(hands(tester).first);
    }
    expect(poses.length, greaterThan(10));
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
  });
}
