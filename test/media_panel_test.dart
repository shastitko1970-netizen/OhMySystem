import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/media_panel.dart';
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('island/media');
const _song = <String, Object>{
  'title': 'Тёплый свет',
  'artist': 'Море',
  'canPrevious': true,
  'canToggle': true,
  'canNext': true,
  'playing': true,
  'position': 65.0,
  'duration': 260.0,
};

Widget _panel({bool visible = true}) => MaterialApp(
  home: Material(
    child: Center(
      child: TickerMode(
        enabled: visible,
        child: const SizedBox(
          width: 322,
          height: 111,
          child: MediaPanel(accent: Color(0xffa7efcd)),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('only explicit taps drive transport, guarded while pending', (
    tester,
  ) async {
    final calls = <String>[];
    final pending = Completer<Object?>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call.method);
      if (call.method == 'toggle') return pending.future;
      return _song;
    });
    await tester.pumpWidget(_panel());
    await tester.pump();
    expect(calls, ['current']);
    expect(find.text('Тёплый свет'), findsOneWidget);
    expect(find.text('Море'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
    expect(find.text('4:20'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0.25,
    );
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.tap(find.byIcon(Icons.pause_rounded));
    await tester.pump(const Duration(seconds: 2));
    expect(calls, ['current', 'toggle']);
    pending.complete({..._song, 'playing': false});
    await tester.pump();
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.skip_next_rounded));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.skip_previous_rounded));
    await tester.pump();
    expect(calls, ['current', 'toggle', 'next', 'previous']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'recovers from missing sessions and errors, pauses while hidden',
    (tester) async {
      var reads = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        expect(call.method, 'current');
        reads++;
        if (reads == 1) return null;
        if (reads == 2) throw PlatformException(code: 'unavailable');
        return _song;
      });
      await tester.pumpWidget(_panel());
      await tester.pump();
      expect(find.text('Нет активного плеера'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('Плеер недоступен'), findsOneWidget);
      await tester.pumpWidget(_panel(visible: false));
      await tester.pump(const Duration(seconds: 10));
      expect(reads, 2);
      await tester.pumpWidget(_panel());
      await tester.pump();
      expect(find.text('Море'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      expect(reads, 3);
    },
  );

  testWidgets('long metadata fits, disabled controls do nothing', (
    tester,
  ) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call.method);
      return {
        ..._song,
        'title': 'Музыка ' * 80,
        'artist': 'Автор ' * 80,
        'canToggle': false,
        'canPrevious': false,
        'canNext': false,
        'position': -5.0,
        'duration': 0.0,
      };
    });
    await tester.pumpWidget(_panel());
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('–:––'), findsOneWidget);
    for (final icon in [
      Icons.skip_previous_rounded,
      Icons.pause_rounded,
      Icons.skip_next_rounded,
    ]) {
      await tester.tap(find.byIcon(icon));
    }
    expect(calls, ['current']);
    await tester.pumpWidget(const SizedBox());
  });
}
