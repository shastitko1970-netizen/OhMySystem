import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _vault = MethodChannel('island/vault');
const _mib = 1024 * 1024;

// Keep encoding large text and PNG snapshots off the animation isolate.
// StandardMessageCodec stores binary images without base64 expansion.
Uint8List _encode((String, Object) input) {
  final data = const StandardMessageCodec().encodeMessage([
    input.$1,
    1,
    input.$2,
  ])!;
  return Uint8List.sublistView(data);
}

Object _decode((String, Uint8List) input) {
  final value = const StandardMessageCodec().decodeMessage(
    ByteData.sublistView(input.$2),
  );
  if (value case [String name, 1, Object payload] when name == input.$1) {
    return payload;
  }
  throw const FormatException('Invalid history format');
}

/// A single encrypted snapshot per feature. Only ciphertext reaches the
/// filesystem. A temporary file is never read as a backup because an older
/// snapshot could contain entries the user has since deleted.
class HistoryStore {
  HistoryStore(this.name, {this.directory, this.maxBytes = 52 * _mib}) {
    if (!RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(name)) {
      throw ArgumentError.value(name, 'name');
    }
    if (maxBytes <= 0 || maxBytes > 64 * _mib) {
      throw RangeError.range(maxBytes, 1, 64 * _mib, 'maxBytes');
    }
  }

  final String name;
  final Directory? directory;
  final int maxBytes;
  static final _pending = <String, Future<void>>{};

  File get _file {
    final local = Platform.environment['LOCALAPPDATA'];
    if (directory == null && (local == null || local.isEmpty)) {
      throw const FileSystemException('Local history folder unavailable');
    }
    final root = directory ?? Directory('$local/IslandBot');
    return File.fromUri(root.absolute.uri.resolve('$name.vault'));
  }

  // Serialize across instances too, e.g. on a controller restart. Errors go
  // to the caller of the failed operation and do not poison subsequent saves.
  Future<T> _serial<T>(Future<T> Function(File, File) operation) async {
    final file = _file;
    final key = file.path.toLowerCase();
    final previous = _pending[key];
    final done = Completer<void>();
    _pending[key] = done.future;
    try {
      if (previous != null) await previous;
      return await operation(file, File(file.path + '.tmp'));
    } finally {
      done.complete();
      if (_pending[key] == done.future) _pending.remove(key);
    }
  }

  Future<void> flush() async {
    await _pending[_file.path.toLowerCase()];
  }

  Future<Object?> read() => _serial((file, temp) async {
    if (await temp.exists()) await temp.delete();
    if (!await file.exists()) return null;
    final length = await file.length();
    if (length <= 0 || length > maxBytes + _mib) {
      throw const FormatException('Invalid vault size');
    }
    final sealed = await file.readAsBytes();
    if (sealed.length != length)
      throw const FormatException('Incomplete vault');
    final data = await _vault.invokeMethod<Uint8List>('unprotect', sealed);
    if (data == null || data.isEmpty || data.length > maxBytes) {
      throw const FormatException('Invalid history size');
    }
    return compute(_decode, (name, data));
  });

  /// Pass a snapshot that remains immutable until the future completes.
  Future<void> write(Object value) => _serial((file, temp) async {
    final plain = await compute(_encode, (name, value));
    if (plain.length > maxBytes)
      throw const FormatException('History too large');
    final sealed = await _vault.invokeMethod<Uint8List>('protect', plain);
    if (sealed == null || sealed.isEmpty || sealed.length > maxBytes + _mib) {
      throw const FormatException('Encryption failed');
    }
    await file.parent.create(recursive: true);
    try {
      await temp.writeAsBytes(sealed, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
  });

  Future<void> clear() => _serial((file, temp) async {
    if (await file.exists()) await file.delete();
    if (await temp.exists()) await temp.delete();
  });
}
