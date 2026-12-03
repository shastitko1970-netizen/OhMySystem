import 'l10n.dart';

import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'notebook.dart' show notebookWebUri;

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
  _launch(uri);
}

Future<void> openCodexWebLink(Uri uri) async {
  if (!Platform.isWindows || notebookWebUri(uri.toString()) != uri) {
    throw const FormatException();
  }
  _launch(uri);
}

void _launch(Uri uri) {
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
  if (memory == ffi.nullptr)
    throw StateError(tr('Недостаточно памяти', 'Out of memory'));
  try {
    final address = memory.cast<ffi.Uint16>();
    address.asTypedList(units.length).setAll(0, units);
    if (launch(0, ffi.nullptr, address, ffi.nullptr, ffi.nullptr, 1) <= 32) {
      throw StateError(tr('Не удалось открыть ссылку', 'Could not open link'));
    }
  } finally {
    free(memory);
  }
}

/// For the compact header. A failed launch never overwrites the clipboard.
class CodexThreadButton extends StatefulWidget {
  const CodexThreadButton({
    super.key,
    required this.threadId,
    required this.color,
    this.openThread = openCodexThread,
  });
  final String threadId;
  final Color color;
  final Future<void> Function(Uri) openThread;
  @override
  State<CodexThreadButton> createState() => _CodexThreadButtonState();
}

class _CodexThreadButtonState extends State<CodexThreadButton> {
  Uri? failed, copied;
  bool pending = false;

  Future<void> tap(Uri uri) async {
    if (pending) return;
    pending = true;
    try {
      if (failed == uri) {
        await Clipboard.setData(ClipboardData(text: uri.toString()));
        if (mounted)
          setState(() {
            copied = uri;
            failed = null;
          });
      } else {
        await widget.openThread(uri);
      }
    } catch (_) {
      if (mounted) setState(() => failed = uri);
    } finally {
      pending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final uri = codexThreadUri(widget.threadId);
    if (uri == null) return const SizedBox.shrink();
    return Tooltip(
      message: failed == uri
          ? tr(
              'Не удалось открыть чат. Скопировать ссылку',
              'Could not open chat. Copy link',
            )
          : tr('Открыть чат в Codex', 'Open chat in Codex'),
      child: InkWell(
        onTap: () => tap(uri),
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 28,
          height: 24,
          child: Icon(
            failed == uri
                ? Icons.copy_rounded
                : copied == uri
                ? Icons.done_rounded
                : Icons.open_in_new_rounded,
            size: 16,
            color: widget.color,
          ),
        ),
      ),
    );
  }
}
