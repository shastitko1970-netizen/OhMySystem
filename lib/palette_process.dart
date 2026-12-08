import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'desktop.dart';
import 'launcher.dart';

// Both ends use inherited, anonymous process pipes. No server, open port,
// shared files, or user queries on the command line.
const _codec = StandardMessageCodec();
String encodePaletteFrame(List<Object?> body) =>
    base64Encode(Uint8List.sublistView(_codec.encodeMessage(body)!));
List? decodePaletteFrame(String line) {
  try {
    return _codec.decodeMessage(ByteData.sublistView(base64Decode(line)))
        as List?;
  } catch (_) {
    return null;
  }
}

Stream<List> _read(Stream<List<int>> stream) => stream
    .transform(utf8.decoder)
    .transform(const LineSplitter())
    .map(decodePaletteFrame)
    .where((m) => m != null)
    .cast<List>();

class PaletteProcess {
  PaletteProcess(this.handle);
  final Future<dynamic> Function(MethodCall) handle;
  Process? _host;
  bool _closed = false;
  bool get warm => _host != null && !_closed;
  Timer? _unload, _preload;
  bool _keepReady = false, _visible = false;
  void keepReady(bool enabled) {
    if (_closed || enabled == _keepReady) return;
    _keepReady = enabled;
    _preload?.cancel();
    if (!enabled) {
      if (!_visible && _host != null) _scheduleUnload(_host!);
      return;
    }
    _unload?.cancel();
    // Give the island's first frame priority over the optional second engine.
    _preload = Timer(const Duration(milliseconds: 900), () {
      _queue = _queue.catchError((Object _) {}).then((_) async {
        if (_closed || !_keepReady || _host != null) return;
        try {
          await _start();
        } on Exception {
          // The next explicit invocation can retry or use the embedded view.
        }
      });
    });
  }

  void _scheduleUnload(Process child) {
    _unload?.cancel();
    if (_keepReady || _closed) return;
    _unload = Timer(const Duration(seconds: 15), () {
      if (_host != child || _visible || _keepReady) return;
      _host = null;
      child.stdin.close();
    });
  }

  List<String> _recent = const [];
  Future<void> _queue = Future.value();
  Future<void> toggle(List<Object?> context, {bool rememberTarget = false}) {
    _queue = _queue
        .catchError((Object _) {})
        .then((_) => _open(context, rememberTarget));
    return _queue;
  }

  void close() => _signal(-1, null);

  void offsetForVoice(int height) => _signal(-2, height);

  void _signal(int code, Object? value) {
    final child = _host;
    if (_closed || child == null || !_visible) return;
    try {
      child.stdin.writeln(encodePaletteFrame([code, value]));
    } on StateError {
      // The process may exit as the signal is sent.
    }
  }

  Future<void> _start() async {
    if (_host == null) {
      final child = await Process.start(Platform.resolvedExecutable, [
        '--oms-palette',
      ], runInShell: false);
      if (_closed) {
        child.stdin.close();
        return;
      }
      _host = child;
      _visible = false;
      if (!_keepReady) _scheduleUnload(child);
      child.stderr.drain<void>();
      child.stdin.done.catchError((Object _) {});
      child.exitCode.then((_) {
        if (_host == child) {
          _host = null;
          _visible = false;
          unawaited(handle(const MethodCall("dismissed")));
          unawaited(handle(const MethodCall("cancelQuery")));
        }
      });
      _read(child.stdout).listen(
        (msg) async {
          if (_closed ||
              _host != child ||
              msg.length != 3 ||
              msg[0] is! int ||
              msg[1] is! String)
            return;
          if (msg[1] == 'dismissed') {
            _recent = (msg[2] as List).whereType<String>().take(12).toList();
            _visible = false;
            unawaited(handle(const MethodCall("cancelQuery")));
            _scheduleUnload(child);
          } else if (msg[1] == 'presented') {
            _visible = true;
            _unload?.cancel();
          }
          Object? result;
          try {
            result = msg[1] == 'activate'
                ? await Desktop.channel.invokeMethod<bool>(
                    'activatePalette',
                    child.pid,
                  )
                : await handle(MethodCall(msg[1], msg[2]));
          } on Exception {
            result = null;
          }
          if (_host == child && !_closed) {
            try {
              child.stdin.writeln(encodePaletteFrame([msg[0], result]));
            } on StateError {
              return;
            }
          }
        },
        onError: (Object _) {
          child.kill();
        },
      );
    }
  }

  Future<void> _open(List<Object?> context, bool rememberTarget) async {
    if (_closed) return;
    _unload?.cancel();
    if (_host == null) await _start();
    final child = _host;
    if (child == null || _closed) return;
    final allowed = await Desktop.channel.invokeMethod<bool>(
      rememberTarget ? 'preparePalette' : 'palette',
      child.pid,
    );
    if (allowed != true) throw PlatformException(code: 'launcher');
    if (_host == child && !_closed)
      child.stdin.writeln(
        encodePaletteFrame([
          0,
          [...context, _recent],
        ]),
      );
  }

  void dispose() {
    _closed = true;
    _preload?.cancel();
    _unload?.cancel();
    _host?.stdin.close();
    _host = null;
  }
}

class _ParentChannel extends MethodChannel {
  _ParentChannel() : super('oms/parent');
  int next = 0;
  final pending = <int, Completer<Object?>>{};
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    final id = ++next;
    final completer = Completer<Object?>();
    pending[id] = completer;
    try {
      stdout.writeln(encodePaletteFrame([id, method, arguments]));
      return await completer.future.timeout(
        Duration(
          seconds: switch (method) {
            'voiceQuery' => 600,
            'aiLogin' => 225,
            'aiRun' => 105,
            'aiModels' => 45,
            _ => 15,
          },
        ),
      ) as T?;
    } finally {
      pending.remove(id);
    }
  }
}

void connectPalette(MethodChannel window) {
  final parent = _ParentChannel();
  LauncherController.channel = parent;
  unawaited(window.invokeMethod<void>('ready'));
  _read(stdin).listen(
    (msg) {
      if (msg.length != 2) return;
      if (msg[0] == 0) {
        unawaited(window.invokeMethod<void>('toggle', msg[1]));
      } else if (msg[0] == -1) {
        unawaited(window.invokeMethod<void>('hide'));
      } else if (msg[0] == -2) {
        unawaited(window.invokeMethod<void>('voiceOffset', msg[1]));
      } else {
        parent.pending.remove(msg[0])?.complete(msg[1]);
      }
    },
    onDone: () => exit(0),
    onError: (Object _) => exit(1),
  );
}
