import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:material_ui/material_ui.dart';

import 'mascot.dart';

typedef _QueryGame = int Function(Pointer<Int32>);

_QueryGame? _loadGameQuery() {
  if (!Platform.isWindows) return null;
  try {
    return DynamicLibrary.open('shell32.dll')
        .lookupFunction<Int32 Function(Pointer<Int32>), _QueryGame>(
          'SHQueryUserNotificationState',
        );
  } catch (_) {
    return null;
  }
}

final _queryGame = _loadGameQuery();

bool gameInForeground() {
  final query = _queryGame;
  if (query == null) return false;
  final state = calloc<Int32>();
  try {
    return query(state) == 0 && state.value == 3;
  } finally {
    calloc.free(state);
  }
}

class DropRhythm extends StatelessWidget {
  const DropRhythm(this.color, {super.key});
  final Color color;
  @override
  Widget build(BuildContext context) {
    final motion =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    return RepaintBoundary(
      child: CustomPaint(
        size: const Size(21, 13),
        painter: _Bars(color, motion),
      ),
    );
  }
}

class _Bars extends CustomPainter {
  _Bars(this.color, this.motion)
    : super(repaint: motion ? islandAmbientFrames : null);
  final Color color;
  final bool motion;
  @override
  void paint(Canvas canvas, Size size) {
    final t = motion
        ? islandAmbientFrames.milliseconds % 4000 * math.pi / 2000
        : 0;
    for (var i = 0; i < 5; i++) {
      final h = 3 + 8 * (.5 + .5 * math.sin(i * 1.7 + t * (3 + i % 3)));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(2 + 4.1 * i, 6.5),
            width: 2.5,
            height: h,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_Bars old) => old.color != color || old.motion != motion;
}
