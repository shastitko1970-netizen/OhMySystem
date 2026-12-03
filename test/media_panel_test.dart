import 'package:island_bot/l10n.dart' show uiLanguage;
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
  setUp(() => uiLanguage = 'ru');
  testWidgets('transport bypasses a stalled read and ignores its late reply', (
    tester,
  ) async {
    final feed = MediaController();
    addTearDown(feed.dispose);
    final calls = <String>[];
    final pending = Completer<Object?>();
    final command = Completer<Object?>();
    final initial = {..._song, 'sessionId': 1};
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call.method);
      if (call.method == 'toggle') {
        expect(call.arguments, {'sessionId': 1, 'playing': true});
        return command.future;
      }
      if (calls.length == 1) return initial;
      if (calls.length == 2) return pending.future;
      return {...initial, 'sessionId': 2, 'title': 'Новый плеер'};
    });
    feed.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    unawaited(feed.request('toggle'));
    await feed.request('toggle');
    await tester.pump(const Duration(milliseconds: 16));
    expect(calls, ['current', 'current', 'toggle']);
    expect(feed.track?['playing'], false);
    command.complete({'accepted': true});
    await tester.pump(const Duration(milliseconds: 500));
    expect(feed.busy, false);
    expect(pending.isCompleted, false);
    pending.complete(initial);
    await tester.pump();
    expect(feed.track?['playing'], false);
    await tester.pump(const Duration(milliseconds: 160));
    expect(feed.track?['title'], 'Новый плеер');
    expect(calls, ['current', 'current', 'toggle', 'current']);
    feed.stop();
  });

  testWidgets('rejected transport restores the original state without retry', (
    tester,
  ) async {
    final feed = MediaController();
    addTearDown(feed.dispose);
    final calls = <String>[];
    final command = Completer<Object?>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      calls.add(call.method);
      if (call.method == 'toggle') return command.future;
      return {..._song, 'sessionId': 3};
    });
    feed.start();
    await tester.pump();
    unawaited(feed.request('toggle'));
    await tester.pump();
    expect(feed.track?['playing'], false);
    command.completeError(PlatformException(code: 'media_command_failed'));
    await tester.pump();
    expect(feed.track?['playing'], true);
    expect(feed.error, true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, ['current', 'toggle', 'current']);
    expect(feed.error, false);
    feed.stop();
  });

  testWidgets(
    'one media feed shares cover bytes and drops them on track change',
    (tester) async {
      const accent = Color(0xffa7efcd);
      final reads = <Object?>[];
      final feed = MediaController();
      addTearDown(feed.dispose);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        reads.add(call.arguments);
        if (reads.length == 1) {
          return {
            ..._song,
            'artworkId': 7,
            'artwork': Uint8List.fromList([1, 2, 3]),
          };
        }
        if (reads.length == 2) return {..._song, 'artworkId': 7};
        return {..._song, 'title': 'Новая песня'};
      });
      feed.start();
      feed.start();
      await tester.pump();
      final bytes = feed.track?['artwork'];
      expect(bytes, isA<Uint8List>());
      await tester.pump(const Duration(seconds: 1));
      expect(reads, [null, 7], reason: feed.track.toString());
      expect(feed.track?['artwork'], same(bytes));
      await tester.pump(const Duration(seconds: 1));
      expect(feed.track?['artwork'], isNull);
      await tester.pumpWidget(
        MaterialApp(
          home: Column(
            children: [
              for (var i = 0; i < 2; i++)
                SizedBox(
                  width: 322,
                  height: 111,
                  child: MediaPanel(controller: feed, accent: accent),
                ),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Новая песня'), findsNWidgets(2));
      expect(find.byType(MediaArtwork), findsNWidgets(2));
      expect(reads, [null, 7, 7]);
      feed.stop();
      await tester.pump(const Duration(seconds: 4));
      expect(reads.length, 3);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('oversized artwork falls back to a music note before decoding', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: MediaArtwork(
            accent: const Color(0xffa7efcd),
            size: 24,
            track: {'artwork': Uint8List(2 * 1024 * 1024 + 1)},
          ),
        ),
      ),
    );
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
    expect(tester.getSize(find.byType(MediaArtwork)), const Size.square(24));
  });

  testWidgets('pending media reply is ignored after disposal', (tester) async {
    final pending = Completer<Object?>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      _channel,
      (call) => pending.future,
    );
    final feed = MediaController()..start();
    feed.dispose();
    pending.complete(_song);
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    expect(feed.track, isNull);
    expect(tester.takeException(), isNull);
  });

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
