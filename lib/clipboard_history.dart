import 'l10n.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;
import 'package:html/dom.dart' as dom;

import 'history_store.dart';

const clipboardChannel = MethodChannel('island/clipboard');

enum ClipKind { text, code, link, color, files, image }

/// Only opted-in snapshots go to the vault. Never serialize clipboard
/// contents to settings, print payloads or fetch link previews.
class ClipItem {
  ClipItem._({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.source,
    required this.at,
    required this.text,
    this.bytes,
    this.width = 0,
    this.height = 0,
    this.paths = const [],
    this.language,
    this.argb,
    this.pinned = false,
    int? order,
  }) : _order = order ?? int.parse(id);

  final String id, title, subtitle, source, text;
  final int _order;
  final ClipKind kind;
  final DateTime at;
  final Uint8List? bytes;
  final int width, height;
  final List<String> paths;
  final String? language;
  final int? argb;
  final bool pinned;

  int get _size =>
      (bytes?.length ?? 0) +
      2 * (text.length + title.length + subtitle.length + source.length);

  ClipItem _with({String? id, bool? pinned}) => ClipItem._(
    id: id ?? this.id,
    order: _order,
    kind: kind,
    title: title,
    subtitle: subtitle,
    source: source,
    at: at,
    text: text,
    bytes: bytes,
    width: width,
    height: height,
    paths: paths,
    language: language,
    argb: argb,
    pinned: pinned ?? this.pinned,
  );

  bool _same(ClipItem other) =>
      kind == other.kind &&
      text == other.text &&
      width == other.width &&
      height == other.height &&
      listEquals(bytes, other.bytes);

  Map<String, Object> _payload() => switch (kind) {
    ClipKind.files => {'kind': 'files', 'paths': paths},
    ClipKind.image => {
      'kind': 'image',
      'bytes': bytes!,
      'width': width,
      'height': height,
    },
    _ => {'kind': 'text', 'text': text},
  };

  bool _matches(List<String> words) {
    if (words.isEmpty) return true;
    final header = '$title $subtitle $source ' + kind.name;
    final lower = header.toLowerCase();
    String? body;
    return words.every(
      (word) =>
          lower.contains(word) || (body ??= text.toLowerCase()).contains(word),
    );
  }
}

// Defense in depth after Windows' exclusion formats and source-app filter.
// This is deliberately a heuristic. Unlabelled secrets cannot be identified
// reliably. Users should pause capture before handling private material.
final _privateSource = RegExp(
  r'^(?:1password|bitwarden|keepass(?:xc)?|dashlane|enpass|protonpass|lastpass|nordpass)(?:\.exe)?$',
  caseSensitive: false,
);
final _sensitive = RegExp(
  r'-----BEGIN (?:[A-Z0-9 ]{1,32} )?PRIVATE KEY-----'
  r'''|(?:^|[^a-z0-9])(?:password|passwd|passphrase|пароль|api[_-]?key|secret|client[_-]?secret|authorization|access[_-]?token|refresh[_-]?token|token|otp|код подтверждения|код підтвердження)["']?\s{0,8}[:=]\s{0,8}\S'''
  r'|\b(?:Bearer|Basic)\s+[a-z0-9+/_.-]{12,}'
  r'|\b(?:ntn_|secret_|gh[pousr]_|github_pat_|sk-|xox[baprs]-)[a-z0-9_-]{15,}'
  r'|\beyJ[a-z0-9_-]{8,}\.eyJ[a-z0-9_-]{8,}\.[a-z0-9_-]{8,}'
  r'|https?://[^\s/@]{1,512}@[^\s/]+'
  r'|(?:otpauth|otpauth-migration)://',
  caseSensitive: false,
);
final _web = RegExp(r'^https?://[^\s<>\\"]+$', caseSensitive: false);
final _hex = RegExp(
  r'^#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$',
  caseSensitive: false,
);
final _rgb = RegExp(
  r'^rgb(a?)\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*(0|1|0?\.\d{1,6}|1\.0{1,6}))?\s*\)$',
  caseSensitive: false,
);
int? _color(String s) {
  if (s.length > 72) return null;
  final hex = _hex.firstMatch(s);
  if (hex != null) {
    var value = hex[1]!;
    if (value.length <= 4) value = value.split('').map((x) => x + x).join();
    // CSS uses trailing alpha, unlike Dart's 0xAARRGGBB.
    if (value.length == 8) value = value.substring(6) + value.substring(0, 6);
    return int.parse(value, radix: 16) | (value.length == 6 ? 0xff000000 : 0);
  }
  if (RegExp(r'^0x[0-9a-fA-F]{8}$').hasMatch(s)) return int.parse(s);
  final rgb = _rgb.firstMatch(s);
  if (rgb == null || (rgb[1]!.isNotEmpty) != (rgb[5] != null)) return null;
  final channels = [for (var i = 2; i <= 4; i++) int.parse(rgb[i]!)];
  if (channels.any((v) => v > 255)) return null;
  final alpha = (double.parse(rgb[5] ?? '1') * 255).round();
  return (alpha << 24) | (channels[0] << 16) | (channels[1] << 8) | channels[2];
}

final _languages = <String, RegExp>{
  'Dart': RegExp(
    r'''(?:^|\n)\s*(?:import ['"](?:dart:|package:)|(?:final|const|late|void)\s+\w+.*\b(?:Widget|BuildContext)\b|class \w+ extends (?:StatelessWidget|StatefulWidget))''',
  ),
  'Python': RegExp(
    r'(?:^|\n)\s*(?:(?:async )?def [\p{L}_][\p{L}\p{N}_]*\s*\(.*\)\s*(?:->.+)?:|from [\w.]+ import |print\s*\(|if __name__|import [\w.]+(?: as \w+)?\s*(?:\n|$))',
    unicode: true,
  ),
  'SQL': RegExp(
    r'^(?:SELECT\b[\s\S]+\bFROM\b|INSERT\s+INTO\b|UPDATE\s+\S+\s+SET\b|DELETE\s+FROM\b|CREATE\s+(?:TABLE|INDEX|VIEW)\b)',
    caseSensitive: false,
  ),
  'JSON': RegExp(r'^(?:\{\s*"[^"\n]+"\s*:|\[\s*(?:\{|["\d-]))'),
  'HTML': RegExp(
    r'^<(?:!doctype|[a-z][a-z0-9-]*(?:\s|/?>))',
    caseSensitive: false,
  ),
  'CSS': RegExp(r'^[.#]?\w[\w-]*\s*\{\s*[\w-]+\s*:'),
  'PowerShell': RegExp(
    r'^(?:\$\w+\s*=|(?:Get|Set|New|Test|Invoke|Write|Remove|Add|Import)-[A-Z]\w+)',
  ),
  'Shell': RegExp(
    r'^(?:#!\s*/(?:usr/)?(?:bin/)?(?:env )?(?:bash|sh|zsh)|(?:git|npm|pnpm|flutter|docker|curl|sudo|pip|cargo)\s+\S+)',
  ),
  'Rust': RegExp(r'(?:^|\n)\s*(?:pub )?(?:fn \w+\(|use \w+::|let mut \w+)'),
  'C++': RegExp(r'(?:^|\n)\s*(?:#include\s*[<"]|std::|int main\s*\()'),
  'JavaScript': RegExp(
    r'(?:^|\n)\s*(?:(?:export |async )?function\s+[\p{L}\p{N}_$]+\s*\(|(?:const|let|var)\s+[\p{L}\p{N}_$]+\s*=|console\.\w+\(|(?:import|export)\s+\{)',
    unicode: true,
  ),
  tr('Код', 'Code'): RegExp(
    r'(?:^|\n)\s*(?:(?:public |private |static |async )*(?:class|interface|enum|struct|void|final)\s+\w+[^\n]*[;{=(]|(?:for|if|while)\s*\(.+\)\s*\{)|=>\s*[^;\n]+;',
  ),
};

String? _language(String s) {
  final sample = s.substring(0, s.length.clamp(0, 4096));
  if (sample.startsWith('~~~') || sample.startsWith('\x60\x60\x60')) {
    final tag = RegExp(r'^[\x60~]{3}([a-zA-Z0-9+#-]{1,24})').firstMatch(sample);
    return tag?[1] ?? tr('Код', 'Code');
  }
  for (final entry in _languages.entries) {
    if (entry.value.hasMatch(sample)) return entry.key;
  }
  return null;
}

String _short(String s, int max) {
  if (s.length <= max) return s;
  return String.fromCharCodes(s.runes.take(max - 1)) + '…';
}

// Parse only the fragment advertised for pasting. No browser or networking.
String _plainFragment(String value) {
  const start = '<!--StartFragment-->', end = '<!--EndFragment-->';
  final a = value.indexOf(start), b = value.lastIndexOf(end);
  final offset = value.indexOf('<');
  if (offset < 0) return '';
  final fragment = html.parseFragment(
    a >= 0 && b > a
        ? value.substring(a + start.length, b)
        : value.substring(offset),
  );
  for (final node in fragment.querySelectorAll(
    'script,style,template,noscript,head,title',
  )) {
    node.remove();
  }
  for (final node in fragment.querySelectorAll(
    'br,p,div,li,tr,h1,h2,h3,pre,blockquote',
  )) {
    node.append(dom.Text('\n'));
  }
  return fragment.text?.trim() ?? '';
}

ClipItem? _parse(Map data, String id, [DateTime? restoredAt]) {
  final source = data['source'] is String
      ? _short((data['source'] as String).trim(), 120)
      : '';
  if (_privateSource.hasMatch(source)) return null;
  final at = restoredAt ?? DateTime.now();
  switch (data['kind']) {
    case 'image':
      final bytes = data['bytes'],
          width = data['width'],
          height = data['height'];
      if (bytes is! Uint8List ||
          bytes.length < 24 ||
          bytes.length > 16 * 1024 * 1024 ||
          width is! int ||
          height is! int ||
          width <= 0 ||
          height <= 0 ||
          width > 16384 ||
          height > 16384 ||
          width * height > 16 * 1024 * 1024)
        return null;
      final header = ByteData.sublistView(bytes, 0, 24);
      if (header.getUint32(0) != 0x89504e47 ||
          header.getUint32(4) != 0x0d0a1a0a ||
          header.getUint32(12) != 0x49484452 ||
          header.getUint32(16) != width ||
          header.getUint32(20) != height)
        return null;
      return ClipItem._(
        id: id,
        kind: ClipKind.image,
        title: tr('Изображение', 'Image'),
        text: '',
        source: source,
        at: at,
        // The codec may return a view into the entire decrypted snapshot.
        // Keeping one pinned image must not keep unrelated entries alive.
        bytes:
            (bytes.buffer.lengthInBytes == bytes.length
                    ? bytes
                    : Uint8List.fromList(bytes))
                .asUnmodifiableView(),
        width: width,
        height: height,
        subtitle: 'PNG · $width × $height',
      );
    case 'files':
      final paths = data['paths'];
      if (paths is! List ||
          paths.isEmpty ||
          paths.length > 100 ||
          paths.any(
            (path) =>
                path is! String ||
                path.isEmpty ||
                path.length > 32767 ||
                path.contains('\x00') ||
                path.contains('\n') ||
                path.contains('\r'),
          ))
        return null;
      final names = List<String>.unmodifiable(paths);
      final text = names.join('\n');
      if (text.length > 1024 * 1024) return null;
      final first = names.first.split(RegExp(r'[/\\]')).last;
      final count = names.length;
      return ClipItem._(
        id: id,
        kind: ClipKind.files,
        source: source,
        at: at,
        text: text,
        paths: names,
        title: _short(
          count == 1 ? first : '$first +' + (count - 1).toString(),
          96,
        ),
        subtitle: tr('Файлы · $count', 'Files · $count', 'Файли · $count'),
      );
    case 'html':
    case 'text':
      final raw = data['text'];
      if (raw is! String ||
          raw.length > 4 * 1024 * 1024 ||
          raw.contains('\x00'))
        return null;
      final text = data['kind'] == 'html' ? _plainFragment(raw) : raw;
      final s = text.trim();
      if (s.isEmpty || _sensitive.hasMatch(s)) return null;
      final argb = _color(s);
      final uri = s.length <= 8192 && _web.hasMatch(s) ? Uri.tryParse(s) : null;
      final link = uri != null && uri.host.isNotEmpty && uri.userInfo.isEmpty;
      final language = argb == null && !link ? _language(s) : null;
      final kind = argb != null
          ? ClipKind.color
          : link
          ? ClipKind.link
          : language != null
          ? ClipKind.code
          : ClipKind.text;
      final first = _short(s, 96).split(RegExp(r'[\r\n]')).first;
      final subtitle = switch (kind) {
        ClipKind.link => _short(uri!.host, 96),
        ClipKind.color => tr('Цвет', 'Color'),
        ClipKind.code =>
          '$language · ' +
              ('\n'.allMatches(text).length + 1).toString() +
              tr(' стр.', ' lines'),
        _ =>
          tr('Текст · ', 'Text · ') +
              text.length.toString() +
              tr(' симв.', ' chars'),
      };
      return ClipItem._(
        id: id,
        kind: kind,
        text: text,
        source: source,
        at: at,
        title: first,
        subtitle: subtitle,
        argb: argb,
        language: language,
      );
    default:
      return null;
  }
}

ClipItem? _parseLarge((Map, String) data) => _parse(data.$1, data.$2);

List<ClipItem> _restoreItems(Object rows) {
  if (rows is! List || rows.length > ClipboardHistory.maxItems) {
    throw const FormatException('Invalid clipboard snapshot');
  }
  final items = <ClipItem>[];
  var bytes = 0, pins = 0;
  for (final row in rows) {
    if (row is! Map || row['at'] is! int || row['pinned'] is! bool) continue;
    final stamp = row['at'] as int;
    if (stamp < 0 || stamp > 8640000000000000000) continue;
    // Re-apply current privacy and payload checks, including after updates.
    final item = _parse(
      row,
      (rows.length - items.length).toString(),
      DateTime.fromMicrosecondsSinceEpoch(stamp),
    );
    if (item == null ||
        bytes + item._size > ClipboardHistory.maxBytes ||
        items.any((old) => old._same(item)))
      continue;
    final pinned = row['pinned'] == true && pins < ClipboardHistory.maxPins;
    if (pinned) pins++;
    bytes += item._size;
    items.add(item._with(pinned: pinned));
  }
  return items;
}

class ClipboardHistory extends ChangeNotifier {
  int _generation = 0;
  ClipboardHistory({
    required this.onOpen,
    this.onEnabled,
    this.store,
    this.onPersistent,
  });

  final VoidCallback onOpen;
  final ValueChanged<bool>? onEnabled;
  final HistoryStore? store;
  final ValueChanged<bool>? onPersistent;
  bool _persistent = false;
  bool get persistent => _persistent;
  Future<void>? _saving;
  final _parsing = <Future<void>>{};
  List<ClipItem>? _pending;
  bool _purgeOnFailure = false;
  static const maxItems = 150, maxPins = 20, maxBytes = 32 * 1024 * 1024;
  final _items = <ClipItem>[];
  ClipItem? _undo;
  int _nextId = 0;
  bool _disposed = false, _started = false, _capturing = false;
  bool _enabled = false, _paused = false, _busy = false;
  bool get enabled => _enabled;
  bool get paused => _paused;
  bool get busy => _busy;
  bool get canUndo => _undo != null;
  String? _message;
  String? get message => _message;

  List<ClipItem> get items => List.unmodifiable(_items);

  // The island rebuilds while timers and media are active. Avoid rescanning
  // megabytes of text on each frame for an unchanged search.
  (String, ClipKind?, bool)? _query;
  List<ClipItem>? _results;
  void _invalidate() {
    _query = null;
    _results = null;
  }

  List<ClipItem> search(
    String query, {
    ClipKind? kind,
    bool pinnedOnly = false,
  }) {
    final key = (query, kind, pinnedOnly);
    if (_query == key) return _results!;
    final words = query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final pinned = <ClipItem>[], others = <ClipItem>[];
    for (final item in _items) {
      if (kind != null && kind != item.kind ||
          pinnedOnly && !item.pinned ||
          !item._matches(words))
        continue;
      (item.pinned ? pinned : others).add(item);
    }
    _query = key;
    return _results = List.unmodifiable([...pinned, ...others]);
  }

  Future<void> start(bool enabled, {bool persistent = false}) async {
    if (_disposed || _started) return;
    _started = true;
    clipboardChannel.setMethodCallHandler((call) async {
      if (_disposed) return;
      if (call.method == 'openClipboard') onOpen();
      if (call.method == 'skipped' && _capturing) {
        _message = tr(
          'Копия недоступна или защищена',
          'Unavailable or protected',
        );
        notifyListeners();
      }
      if (call.method == 'item' && _capturing && call.arguments is Map) {
        final data = call.arguments as Map;
        final id = (++_nextId).toString();
        final generation = _generation;
        final value = data['text'];
        ClipItem? next;
        try {
          if (value is String &&
              (value.length > 32768 || data['kind'] == 'html')) {
            final parsed = Completer<void>();
            _parsing.add(parsed.future);
            try {
              next = await compute(_parseLarge, (data, id));
            } finally {
              _parsing.remove(parsed.future);
              parsed.complete();
            }
          } else {
            next = _parse(data, id);
          }
        } catch (_) {
          next = null;
        }
        if (_disposed || generation != _generation || !_capturing) return;
        if (next == null) {
          _message = tr('Копия пропущена фильтром', 'Skipped by filter');
          notifyListeners();
        } else {
          _message = null;
          _insert(next);
        }
      }
    });
    if (!enabled) return;
    var damaged = false;
    if (persistent && store != null) {
      _busy = true;
      _persistent = true;
      try {
        final rows = await store!.read();
        if (rows != null) {
          final restored = await compute(_restoreItems, rows);
          if (_disposed) return;
          _items.addAll(restored);
          _nextId = ClipboardHistory.maxItems;
          _invalidate();
        }
      } catch (_) {
        damaged = true;
      }
      if (_disposed) return;
      _busy = false;
      // Existing entries stay accessible even if Windows cannot subscribe.
      _enabled = true;
    }
    await _listen(true, false, save: false);
    if (damaged && !_disposed) {
      _message = tr(
        'Не удалось открыть сохранённую историю.',
        'Could not read saved history.',
      );
      notifyListeners();
    }
  }

  // Coalesce bursts while encryption is in flight. The pending snapshot
  // keeps immutable entry references, not a second copy of the PNG bytes.
  void _save({bool purgeOnFailure = false}) {
    if (!_persistent || _disposed) return;
    _pending = List.of(_items);
    _purgeOnFailure |= purgeOnFailure;
    _saving ??= _drain();
  }

  Future<void> _drain() async {
    while (_pending != null) {
      final snapshot = _pending!;
      final purge = _purgeOnFailure;
      _pending = null;
      _purgeOnFailure = false;
      try {
        if (snapshot.isEmpty) {
          await store!.clear();
        } else {
          await store!.write([
            for (final item in snapshot)
              {
                ...item._payload(),
                'source': item.source,
                'at': item.at.microsecondsSinceEpoch,
                'pinned': item.pinned,
              },
          ]);
        }
      } catch (_) {
        // A failed replacement must not bring a deleted entry back at launch.
        if (purge) await _eraseDisk();
        if (!_disposed) {
          _message ??= tr(
            'Не удалось сохранить историю на диске.',
            'Could not save history.',
          );
          notifyListeners();
        }
      }
    }
    _saving = null;
  }

  Future<void> flush() async {
    // A clipboard event can already be accepted but still be parsing in a
    // worker when a normal application shutdown or an update starts.
    if (_parsing.isNotEmpty) await Future.wait(_parsing.toList());
    while (_saving != null) {
      await _saving;
    }
  }

  Future<void> _eraseDisk() async {
    try {
      await store?.clear();
    } catch (_) {
      if (!_disposed)
        _message = tr(
          'Не удалось удалить историю с диска.',
          'Could not remove saved history.',
        );
    }
  }

  Future<void> setPersistent(bool value) async {
    if (!_enabled || _disposed || _busy || value == _persistent) return;
    if (store == null) {
      _message = tr('Хранилище недоступно.', 'Storage unavailable.');
      notifyListeners();
      return;
    }
    _busy = true;
    _message = null;
    _persistent = value;
    notifyListeners();
    if (value) _save(purgeOnFailure: true);
    await flush();
    if (!value) await _eraseDisk();
    if (_disposed) return;
    _busy = false;
    onPersistent?.call(value);
    notifyListeners();
  }

  Future<void> setEnabled(bool value) => _listen(value, false, save: true);
  Future<void> setPaused(bool value) async {
    if (_enabled && value != _paused) await _listen(true, value, save: false);
  }

  Future<void> _listen(bool enabled, bool paused, {required bool save}) async {
    if (_disposed || _busy) return;
    _busy = true;
    _capturing = false;
    _generation++;
    _message = null;
    if (!enabled) {
      _invalidate();
      _items.clear();
      _undo = null;
      if (_persistent) {
        _persistent = false;
        await flush();
        await _eraseDisk();
        if (_disposed) return;
        onPersistent?.call(false);
      }
    }
    notifyListeners();
    final capture = enabled && !paused;
    bool ok = false;
    try {
      ok = await clipboardChannel.invokeMethod<bool>('enable', capture) == true;
    } on Exception {
      ok = false;
    }
    if (_disposed) return;
    _busy = false;
    _capturing = capture && ok;
    _enabled = enabled && (ok || _enabled);
    _paused = _enabled && !_capturing;
    if (!ok)
      _message = tr(
        'Не удалось изменить режим буфера. Запись остановлена.',
        'Clipboard mode change failed. Recording stopped.',
      );
    if (save && (!enabled || ok)) onEnabled?.call(_enabled);
    if (!_disposed) notifyListeners();
  }

  // Our own clipboard writes are ignored by the Windows listener.
  bool rememberDictation(String text) {
    if (_disposed || !_capturing) return false;
    final item = _parse({
      'kind': 'text',
      'text': text,
      'source': 'TinyASR',
    }, (++_nextId).toString());
    if (item == null) return false;
    _insert(item);
    return true;
  }

  void _insert(ClipItem item) {
    _invalidate();
    final order = item._order;
    final duplicate = _items.indexWhere((old) => old._same(item));
    if (duplicate >= 0) {
      if (_items[duplicate]._order > order) return;
      final old = _items.removeAt(duplicate);
      item = item._with(id: old.id, pinned: old.pinned);
    }
    if (_undo?._same(item) == true) _undo = null;
    final position = _items.indexWhere((entry) => entry._order < order);
    _items.insert(position < 0 ? _items.length : position, item);
    var size = _items.fold<int>(0, (sum, e) => sum + e._size);
    while (_items.length > maxItems || size > maxBytes) {
      final index = _items.lastIndexWhere((e) => !e.pinned);
      if (index < 0) break;
      size -= _items.removeAt(index)._size;
    }
    if (size + (_undo?._size ?? 0) > maxBytes) _undo = null;
    if (!_items.contains(item))
      _message = tr(
        'Освободите место в закреплённых записях.',
        'Free up space in pinned items.',
      );
    _save();
    notifyListeners();
  }

  int _index(ClipItem item) =>
      _items.indexWhere((other) => other.id == item.id);

  void togglePin(ClipItem item) {
    final i = _index(item);
    if (i < 0) return;
    if (!_items[i].pinned && _items.where((e) => e.pinned).length >= maxPins) {
      _message = tr(
        'Можно закрепить до $maxPins записей.',
        'Pin up to $maxPins items.',
        'Можна закріпити до $maxPins записів.',
      );
    } else {
      _invalidate();
      _items[i] = _items[i]._with(pinned: !_items[i].pinned);
      _message = null;
      _save();
    }
    notifyListeners();
  }

  void remove(ClipItem item) {
    final i = _index(item);
    if (i < 0) return;
    _invalidate();
    _undo = _items.removeAt(i);
    _message = null;
    _save(purgeOnFailure: true);
    notifyListeners();
  }

  void undo() {
    final item = _undo;
    if (item == null) return;
    _undo = null;
    final pin = item.pinned && _items.where((e) => e.pinned).length < maxPins;
    _insert(item._with(pinned: pin));
  }

  void clear({bool includePinned = false}) {
    _generation++;
    _invalidate();
    _undo = null;
    _message = null;
    _items.removeWhere((entry) => includePinned || !entry.pinned);
    _save(purgeOnFailure: true);
    notifyListeners();
  }

  void dismissMessage() {
    if (_message == null) return;
    _message = null;
    notifyListeners();
  }

  Future<String> copy(ClipItem item) => _transfer(item, false);
  Future<String> paste(ClipItem item) => _transfer(item, true);

  Future<String> _transfer(ClipItem item, bool paste) async {
    if (_disposed || _busy || _index(item) < 0) return 'failed';
    _busy = true;
    _message = null;
    notifyListeners();
    String result = 'failed';
    try {
      final answer = await clipboardChannel.invokeMethod<String>(
        paste ? 'paste' : 'copy',
        item._payload(),
      );
      if (answer == 'copied' || answer == 'pasted') result = answer!;
    } on Exception {
      // Never surface native errors containing clipboard contents.
    }
    if (_disposed) return result;
    _busy = false;
    _message = switch (result) {
      'pasted' => tr(
        'Вставлено в предыдущее окно',
        'Pasted into previous window',
      ),
      'copied' =>
        paste
            ? tr(
                'Скопировано. Вставьте через Ctrl+V',
                'Copied. Press Ctrl+V to paste',
              )
            : tr('Скопировано', 'Copied'),
      _ => tr(
        'Не удалось передать запись. Попробуйте ещё раз.',
        'Transfer failed. Try again.',
      ),
    };
    notifyListeners();
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    if (_started) clipboardChannel.setMethodCallHandler(null);
    if (_capturing || _busy) unawaited(_stop());
    _capturing = false;
    _invalidate();
    _items.clear();
    _undo = null;
    super.dispose();
  }

  Future<void> _stop() async {
    try {
      await clipboardChannel.invokeMethod<bool>('enable', false);
    } on Exception {
      /* already disconnected */
    }
  }
}
