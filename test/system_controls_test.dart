import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:island_bot/system_events.dart';
import 'package:island_bot/system_controls.dart';

void main() {
  test('telemetry rejects invalid readings and never substitutes examples', () {
    final stats = SystemStats.parse({
      'volume': 0,
      'brightness': -1,
      'ram': 101,
      'cpu': '20',
      'batteryAvailable': false,
    });
    expect(stats.volume, 0);
    expect(stats.brightness, isNull);
    expect(stats.ram, isNull);
    expect(stats.cpu, isNull);
    expect(stats.unsupported, contains(SystemKind.battery));
    expect(SystemStats.parse(null).volume, isNull);
  });
  test('English event names, low battery and mute', () {
    expect(SystemKind.audio.label(true), 'Audio and headphones');
    expect(
      const SystemSignal(
        SystemKind.battery,
        level: 16,
      ).title(const EventPreferences(), english: true),
      'Low battery',
    );
    expect(
      const SystemSignal(
        SystemKind.volume,
        muted: true,
        level: 80,
      ).title(const EventPreferences(), english: true),
      'Muted',
    );
  });
  final calls = <MethodCall>[];
  var stats = <String, Object>{};
  Future<bool> Function(MethodCall)? handle;
  Future<void> display(
    WidgetTester t,
    SystemKind kind, {
    bool english = true,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: SizedBox(
              width: 330,
              child: SystemControls(
                kind: kind,
                prefs: const EventPreferences(),
                accent: Colors.white,
                english: english,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump();
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump();
  }

  setUp(() {
    calls.clear();
    stats = {
      'volume': 22,
      'brightness': 47,
      'battery': 100,
      'ac': true,
      'muted': false,
    };
    handle = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemMonitor.channel, (call) async {
          calls.add(call);
          if (call.method == 'stats') return stats;
          if (call.method == 'observe') return null;
          if (handle != null) return await handle!(call);
          if (call.method == 'setMuted')
            stats['muted'] = call.arguments as bool;
          if (call.method == 'setVolume')
            stats['volume'] = call.arguments as int;
          return true;
        });
  });
  testWidgets(
    'actual volume, mute button, external changes and observer cleanup',
    (t) async {
      await display(t, SystemKind.volume);
      expect(find.text('22%'), findsOneWidget);
      expect(find.text('68%'), findsNothing);
      expect(calls.where((c) => c.method.startsWith('set')), isEmpty);
      await t.tap(find.byTooltip('Mute'));
      await t.pump();
      await t.pump();
      expect(find.text('Muted'), findsOneWidget);
      expect(find.text('22%'), findsOneWidget);
      await t.tap(find.byTooltip('Unmute'));
      await t.pump();
      stats['volume'] = 51;
      await t.pump(const Duration(milliseconds: 700));
      await t.pump();
      expect(find.text('51%'), findsOneWidget);
      await end(t);
      expect(
        calls.where((c) => c.method == 'observe').map((c) => c.arguments),
        [true, false],
      );
    },
  );
  testWidgets('drag coalesces queued requests to latest level', (t) async {
    final pending = Completer<bool>();
    final writes = <int>[];
    handle = (call) async {
      writes.add(call.arguments as int);
      if (writes.length == 1) await pending.future;
      stats['volume'] = writes.last;
      return true;
    };
    await display(t, SystemKind.volume);
    final slider = t.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(22);
    for (final v in [33.0, 48.0, 71.0]) {
      slider.onChanged!(v);
    }
    slider.onChangeEnd!(71);
    await t.pump();
    expect(find.text('71%'), findsOneWidget);
    expect(writes, [33]);
    pending.complete(true);
    await t.pump();
    await t.pump();
    expect(writes, [33, 71]);
    expect(find.text('71%'), findsOneWidget);
    await end(t);
  });
  testWidgets('brightness commits on release and reports driver failure', (
    t,
  ) async {
    handle = (_) async => false;
    await display(t, SystemKind.brightness, english: false);
    expect(find.text('47%'), findsOneWidget);
    final slider = t.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(47);
    slider.onChanged!(51);
    slider.onChanged!(65);
    await t.pump();
    expect(calls.where((c) => c.method == 'setBrightness'), isEmpty);
    slider.onChangeEnd!(65);
    await t.pump();
    await t.pump();
    expect(
      calls.where((c) => c.method == 'setBrightness').single.arguments,
      65,
    );
    expect(find.textContaining('Windows не подтвердила'), findsNothing);
    await t.pump(const Duration(milliseconds: 650));
    await t.pump(const Duration(milliseconds: 650));
    await t.pump();
    expect(find.textContaining('Windows не подтвердила'), findsOneWidget);
    expect(find.text('47%'), findsOneWidget);
    await end(t);
  });
  testWidgets('delayed brightness confirmation wins over missing WMI result', (
    t,
  ) async {
    handle = (_) async => false;
    await display(t, SystemKind.brightness);
    final slider = t.widget<Slider>(find.byType(Slider));
    slider.onChangeStart!(47);
    slider.onChanged!(56);
    slider.onChangeEnd!(56);
    await t.pump();
    stats['brightness'] = 56;
    await t.pump(const Duration(milliseconds: 610));
    await t.pump(const Duration(milliseconds: 700));
    await t.pump();
    expect(find.text('56%'), findsOneWidget);
    expect(find.textContaining('Windows did not confirm'), findsNothing);
    expect(calls.where((c) => c.method == 'setBrightness'), hasLength(1));
    await end(t);
  });
  testWidgets(
    'volume keys require opt-in, volume alerts and successful registration',
    (t) async {
      final monitor = SystemMonitor((_) {});
      final messenger = t.binding.defaultBinaryMessenger;
      var registered = false;
      messenger.setMockMethodCallHandler(SystemMonitor.channel, (call) async {
        calls.add(call);
        if (call.method == 'available') return {'volumeKeys': registered};
        return true;
      });
      final initial = EventPreferences.read({'volumeKeys': 'true'});
      expect(initial.volumeKeys, isFalse);
      final enabled = EventPreferences.read(
        initial.copyWith(volumeKeys: true).toJson(),
      );
      expect(enabled.volumeKeys, isTrue);
      await monitor.configure(initial);
      await monitor.configure(enabled);
      expect(monitor.available.value['volumeKeys'], isFalse);
      registered = true;
      await monitor.configure(enabled);
      expect(monitor.available.value['volumeKeys'], isTrue);
      await monitor.configure(enabled.copyWith(disabled: {SystemKind.volume}));
      expect(
        calls
            .where((c) => c.method == 'configure')
            .map((c) => c.arguments['volumeKeys']),
        [false, true, true, false],
      );
      monitor.dispose();
    },
  );
  testWidgets(
    'unsupported batteries do not get a fake charged status and device samples are labeled',
    (t) async {
      stats = {'batteryAvailable': false};
      await display(t, SystemKind.battery);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.byType(Slider), findsNothing);
      await display(t, SystemKind.audio);
      expect(find.text('Notification preview'), findsOneWidget);
      expect(find.text('Studio Headphones'), findsOneWidget);
      expect(await openSystemTool('../unknown'), isFalse);
      expect(await setSystemVolume(110), isFalse);
      expect(await setSystemBrightness(-2), isFalse);
      expect(
        calls.where(
          (c) => c.method.startsWith('set') || c.method == 'openTool',
        ),
        isEmpty,
      );
      await end(t);
    },
  );
}
