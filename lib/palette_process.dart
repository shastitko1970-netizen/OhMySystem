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
  Timer? _unload;
  List<String> _recent = const [];
  Future<void> _queue = Future.value();
  Future<void> toggle(List<Object?> context) {
    _queue = _queue.catchError((Object _) {}).then((_) => _open(context));
    return _queue;
  }

  Future<void> _open(List<Object?> context) async {
    if (_closed) return;
    _unload?.cancel();
    if (_host == null) {
      final child = await Process.start(Platform.resolvedExecutable, [
        '--oms-palette',
      ], runInShell: false);
      if (_closed) {
        child.stdin.close();
        return;
      }
      _host = child;
      child.stderr.drain<void>();
      child.stdin.done.catchError((Object _) {});
      child.exitCode.then((_) {
        if (_host == child) _host = null;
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
            _unload?.cancel();
            // Close the input pipe before unloading. An outstanding stdin
            // read can otherwise outlive the window and strand the engine.
            _unload = Timer(const Duration(seconds: 15), () {
              if (_host != child) return;
              _host = null;
              child.stdin.close();
            });
          } else if (msg[1] == 'presented') {
            _unload?.cancel();
          }
          Object? result;
          try {
            result = await handle(MethodCall(msg[1], msg[2]));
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
    final child = _host;
    if (child == null || _closed) return;
    await Desktop.channel.invokeMethod<bool>('palette', child.pid);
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
      return await completer.future.timeout(const Duration(seconds: 15)) as T?;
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
      } else {
        parent.pending.remove(msg[0])?.complete(msg[1]);
      }
    },
    onDone: () => exit(0),
    onError: (Object _) => exit(1),
  );
}
