import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/mascot.dart';

const base = Color(0xff0D1117);
const text = Color(0xfff5f3fa);
const accent = Color(0xffccb3ff);
const scene = Size(472, 318);
const dpr = 2.0;
const page = ValueKey('scene');
const labels = [
  'Wave',
  'High five',
  'Triple tap',
  'Hug',
  'Head rub',
  'Wake up',
  'Music',
  'Time’s up',
  'Working',
  'Reply ready',
  'Interrupted',
  'New file',
];
const events = [
  null,
  null,
  null,
  null,
  null,
  MascotEvent.wake,
  MascotEvent.track,
  MascotEvent.focusDone,
  MascotEvent.progress,
  MascotEvent.completed,
  MascotEvent.interrupted,
  MascotEvent.file,
];

Future<void> loadLocalFont(String name, String file) async {
  final f = FontLoader(name)
    ..addFont(
      Future.value(
        ByteData.sublistView(
          File('C:/Windows/Fonts/$file.ttf').readAsBytesSync(),
        ),
      ),
    );
  await f.load();
}

Widget caption(String text, double size, Color color, {bool bold = false}) =>
    Text(
      text,
      style: TextStyle(
        fontFamily: bold ? 'SegoeBold' : 'Segoe',
        color: color,
        height: 1.2,
        fontSize: size,
        letterSpacing: 0,
      ),
    );

Offset origin(int i) => Offset(16 + (i % 4) * 112, 54 + (i ~/ 4) * 84);
Widget board(ValueNotifier<bool> active) => MediaQuery(
  data: const MediaQueryData(size: scene, devicePixelRatio: dpr),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: RepaintBoundary(
      key: page,
      child: ColoredBox(
        color: base,
        child: Stack(
          children: [
            Positioned(
              left: 21,
              top: 16,
              child: caption('Little One', 19, text, bold: true),
            ),
            Positioned(
              right: 22,
              top: 23,
              child: caption('Oh My System', 11, accent, bold: true),
            ),
            for (int i = 0; i < labels.length; i++)
              Positioned(
                left: origin(i).dx,
                top: origin(i).dy,
                width: 104,
                height: 76,
                child: RepaintBoundary(
                  key: ValueKey('cell$i'),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xff171C24),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 48,
                          height: 40,
                          child: ValueListenableBuilder<bool>(
                            valueListenable: active,
                            builder: (context, live, _) => IslandMascot(
                              key: ValueKey('pet$i'),
                              gazeX: 0,
                              gazeY: 0,
                              excited: live && (i == 8 || i == 9),
                              working: live && i == 8,
                              fresh: live && i == 9,
                              playing: live && i == 6,
                              seed: 53,
                              signal: live && events[i] != null
                                  ? MascotSignal(events[i]!)
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        caption(labels[i], 10.5, text),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('Render the Little One gallery with live gestures', (
    tester,
  ) async {
    final out = Directory('.tools/little-one')..createSync(recursive: true);
    await tester.runAsync(() async {
      await loadLocalFont('Segoe', 'segoeui');
      await loadLocalFont('SegoeBold', 'segoeuib');
    });
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = scene * dpr;
    final active = ValueNotifier(false);
    await tester.pumpWidget(board(active));
    Offset point(int i, double x, double y) =>
        tester.getTopLeft(find.byKey(ValueKey('pet$i'))) + Offset(x, y);
    Future<void> tap(int i, double x, double y) => tester.tapAt(point(i, x, y));
    Future<ui.Image> snap(Key key) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      return (await tester.runAsync(() => boundary.toImage(pixelRatio: dpr)))!;
    }

    Future<void> save(ui.Image image, String filename) async {
      await tester.runAsync(() async {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        File(filename).writeAsBytesSync(data!.buffer.asUint8List());
      });
      image.dispose();
    }

    late TestGesture hold, stroke;
    for (int frame = 0; frame < 56; frame++) {
      final ms = frame * 50 - 200;
      if (ms == 0) {
        active.value = true;
        await tap(0, 24, 18);
        await tap(1, 11, 32);
        await tap(2, 24, 18);
        hold = await tester.startGesture(point(3, 24, 18));
        stroke = await tester.startGesture(point(4, 12, 11));
      }
      if (ms >= 50 && ms <= 450) {
        final x = ms <= 200 ? 12.0 + ms * .12 : 36.0 - (ms - 200) * .096;
        await stroke.moveTo(point(4, x, 11));
      }
      if (ms == 500) await stroke.up();
      if (ms == 1000) await hold.up();
      await tester.pump();

      await save(
        await snap(page),
        '${out.path}/frame${frame.toString().padLeft(3, "0")}.png',
      );
      if (ms == 100 || ms == 250) {
        await tester.pump(Duration(milliseconds: ms == 100 ? 40 : 30));
        await tap(2, 24, 18);
        await tester.pump(Duration(milliseconds: ms == 100 ? 10 : 20));
      } else {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.pumpWidget(const SizedBox.shrink());
    active.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
