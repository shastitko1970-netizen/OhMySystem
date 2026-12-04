import 'dart:async';

import 'package:flutter/services.dart';

/// The Windows runner owns screen placement, tray and hit testing.
class Desktop {
  static const channel = MethodChannel('island/desktop');
  static void shape(
    double width,
    double height, {
    double drop = 0,
    int style = 0,
  }) {
    unawaited(
      channel.invokeMethod<void>('shape', [
        width,
        height,
        if (drop > 0) drop,
        if (drop > 0 && style != 0) style,
      ]),
    );
  }

  static void menu() => channel.invokeMethod<void>('menu');

  /// Allow keyboard focus only while the user has an input panel open.
  static Future<void> interactive(bool enabled) =>
      channel.invokeMethod<void>('interactive', enabled);
}
