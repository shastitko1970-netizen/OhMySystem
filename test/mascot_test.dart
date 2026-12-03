import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/mascot.dart';

void main() {
  Future<void> show(
    WidgetTester tester, {
    int poke = 0,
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
            excited: fresh || working,
            gazeX: gaze,
            gazeY: 0,
            working: working,
            fresh: fresh,
            poke: poke,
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
    await show(tester, poke: 1);
    await tester.pump(const Duration(milliseconds: 450));
    final wave = hands(tester);
    expect(wave.where((hand) => hand.dy < 22), hasLength(1));
    expect(wave.where(rest.contains), hasLength(1));

    await show(tester, poke: 2);
    await tester.pump(const Duration(milliseconds: 400));
    expect(hands(tester).every((hand) => hand.dy < 32), isTrue);
    await tester.pump(const Duration(milliseconds: 600));
    expect(hands(tester), rest);
    expect(tester.binding.transientCallbackCount, 0);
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
    await show(tester, poke: 1, gaze: 1);
    await tester.pump(const Duration(milliseconds: 80));
    await show(tester, reduced: true, working: true, poke: 2, gaze: -1);
    await tester.pump(const Duration(seconds: 12));
    expect(hands(tester), rest);
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });
}
