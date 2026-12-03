import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/mascot.dart';

void main() {
  testWidgets('render tray and executable icon', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Center(
          child: RepaintBoundary(
            key: key,
            child: Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(
                color: Color(0xff0e0e11),
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const IslandMascot(gazeX: 0, gazeY: 0, excited: false),
            ),
          ),
        ),
      ),
    );
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final sizes = [16, 24, 32, 48, 64, 128, 256];
      final header = ByteData(6 + 16 * sizes.length)
        ..setUint16(2, 1, Endian.little)
        ..setUint16(4, sizes.length, Endian.little);
      final content = BytesBuilder();
      for (var i = 0; i < sizes.length; i++) {
        final size = sizes[i];
        final image = await boundary.toImage(pixelRatio: size / 52);
        final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        image.dispose();
        final pos = 6 + 16 * i;
        header
          ..setUint8(pos, size % 256)
          ..setUint8(pos + 1, size % 256)
          ..setUint16(pos + 4, 1, Endian.little)
          ..setUint16(pos + 6, 32, Endian.little)
          ..setUint32(pos + 8, png.lengthInBytes, Endian.little)
          ..setUint32(
            pos + 12,
            header.lengthInBytes + content.length,
            Endian.little,
          );
        content.add(png.buffer.asUint8List());
      }
      File('windows/runner/resources/app_icon.ico').writeAsBytesSync([
        ...header.buffer.asUint8List(),
        ...content.toBytes(),
      ]);
    });
  });
}
