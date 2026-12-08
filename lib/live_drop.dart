import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:material_ui/material_ui.dart';

import 'mascot.dart';

final _notificationState = Platform.isWindows
    ? DynamicLibrary.open('shell32.dll').lookupFunction<
        Int32 Function(Pointer<Int32>),
        int Function(Pointer<Int32>)
      >('SHQueryUserNotificationState')
    : null;

final _user32 = Platform.isWindows ? DynamicLibrary.open('user32.dll') : null;
final _foreground = _user32?.lookupFunction<IntPtr Function(), int Function()>(
  'GetForegroundWindow',
);
final _zoomed = _user32
    ?.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsZoomed');
final _shell = _user32?.lookupFunction<IntPtr Function(), int Function()>(
  'GetShellWindow',
);
final _windowBounds = _user32
    ?.lookupFunction<
      Int32 Function(IntPtr, Pointer<_WinRect>),
      int Function(int, Pointer<_WinRect>)
    >('GetWindowRect');
final _windowMonitor = _user32
    ?.lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>(
      'MonitorFromWindow',
    );
final _monitorInfo = _user32
    ?.lookupFunction<
      Int32 Function(IntPtr, Pointer<_MonitorInfo>),
      int Function(int, Pointer<_MonitorInfo>)
    >('GetMonitorInfoW');

final class _WinRect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class _MonitorInfo extends Struct {
  @Uint32()
  external int size;
  external _WinRect monitor;
  external _WinRect work;
  @Uint32()
  external int flags;
}

bool gameInForeground() {
  final query = _notificationState;
  if (query == null) return false;
  final state = calloc<Int32>();
  try {
    if (query(state) != 0) return false;
    if (state.value == 3) return true; // Exclusive Direct3D.
    if (state.value != 2) return false;
    // With an auto-hidden taskbar, the shell also reports BUSY for some
    // maximized desktop windows that fill the display's work area.
    final window = _foreground!();
    if (window == 0 || window == _shell!() || _zoomed!(window) != 0)
      return false;
    final monitor = _windowMonitor!(window, 0);
    if (monitor == 0) return false;
    final bounds = calloc<_WinRect>();
    final info = calloc<_MonitorInfo>()..ref.size = sizeOf<_MonitorInfo>();
    try {
      if (_windowBounds!(window, bounds) == 0 ||
          _monitorInfo!(monitor, info) == 0)
        return false;
      final area = bounds.ref;
      final screen = info.ref.monitor;
      const tolerance = 2;
      return (area.left - screen.left).abs() <= tolerance &&
          (area.top - screen.top).abs() <= tolerance &&
          (area.right - screen.right).abs() <= tolerance &&
          (area.bottom - screen.bottom).abs() <= tolerance;
    } finally {
      calloc.free(bounds);
      calloc.free(info);
    }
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
