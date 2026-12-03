import 'dart:ffi' as ffi;
import 'dart:io';

final _uuid = RegExp(
  r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$',
  caseSensitive: false,
);

/// Only a Desktop session UUID identifies a chat. Never guess from a path,
/// project name, or the hash of a hook's session + turn.
Uri? codexThreadUri(String? threadId) =>
    threadId != null && _uuid.hasMatch(threadId)
    ? Uri(scheme: 'codex', host: 'threads', path: '/${threadId.toLowerCase()}')
    : null;

typedef _Wide = ffi.Pointer<ffi.Uint16>;

/// ShellExecute reports failure when Windows has no handler for codex://.
/// No shell command, browser redirect, or automatic clipboard fallback.
Future<void> openCodexThread(Uri uri) async {
  if (!Platform.isWindows ||
      uri.pathSegments.length != 1 ||
      codexThreadUri(uri.pathSegments.single) != uri) {
    throw const FormatException();
  }
  final ole = ffi.DynamicLibrary.open('ole32.dll');
  final allocate = ole
      .lookupFunction<
        ffi.Pointer<ffi.Void> Function(ffi.UintPtr),
        ffi.Pointer<ffi.Void> Function(int)
      >('CoTaskMemAlloc');
  final free = ole
      .lookupFunction<
        ffi.Void Function(ffi.Pointer<ffi.Void>),
        void Function(ffi.Pointer<ffi.Void>)
      >('CoTaskMemFree');
  final launch = ffi.DynamicLibrary.open('shell32.dll')
      .lookupFunction<
        ffi.IntPtr Function(ffi.IntPtr, _Wide, _Wide, _Wide, _Wide, ffi.Int32),
        int Function(int, _Wide, _Wide, _Wide, _Wide, int)
      >('ShellExecuteW');
  final units = [...uri.toString().codeUnits, 0];
  final memory = allocate(units.length * 2);
  if (memory == ffi.nullptr) throw StateError('Недостаточно памяти');
  try {
    final address = memory.cast<ffi.Uint16>();
    address.asTypedList(units.length).setAll(0, units);
    if (launch(0, ffi.nullptr, address, ffi.nullptr, ffi.nullptr, 1) <= 32) {
      throw StateError('Не удалось открыть Codex');
    }
  } finally {
    free(memory);
  }
}
