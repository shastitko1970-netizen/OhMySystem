import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'island_storage.dart';
import 'preferences.dart';

const workspaceChannel = MethodChannel('island/workspace');

String _name(String path) => File(path).uri.pathSegments.last;
String _size(int bytes) {
  if (bytes < 1024) return '$bytes Б';
  if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
  return '${(bytes / 1048576).toStringAsFixed(1)} МБ';
}

// Use a flat ZIP without local directory names. Keep both names when files
// from different folders collide on a case-insensitive filesystem.
Future<void> createPocketZip(List<String> paths, String destination) async {
  if (paths.isEmpty || !destination.toLowerCase().endsWith('.zip')) {
    throw const FormatException('Нужно выбрать файлы и имя .zip');
  }
  final output = File(destination);
  await output.create(exclusive: true);
  try {
    final encoder = ZipFileEncoder()..create(destination);
    try {
      final used = <String>{};
      for (final path in paths) {
        if (FileSystemEntity.typeSync(path, followLinks: false) !=
            FileSystemEntityType.file) {
          throw const FileSystemException('Файл недоступен');
        }
        final file = File(path);
        if (await FileSystemEntity.identical(path, destination))
          throw const FileSystemException('Недопустимый путь');
        final name = _name(path);
        final dot = name.lastIndexOf('.');
        final stem = dot > 0 ? name.substring(0, dot) : name;
        final ext = dot > 0 ? name.substring(dot) : '';
        var candidate = name;
        for (var n = 2; !used.add(candidate.toLowerCase()); n++) {
          candidate = '$stem ($n)$ext';
        }
        await encoder.addFile(file, candidate);
      }
    } finally {
      await encoder.close();
    }
  } catch (_) {
    // Only this operation's new, incomplete output is eligible for cleanup.
    try {
      await output.delete();
    } on FileSystemException {
      /* Already unavailable. */
    }
    rethrow;
  }
}

// Keep notifier state (including the storage write queue) out of the isolate.
Future<void> _archiveInBackground(List<String> files, String target) =>
    Isolate.run(() => createPocketZip(files, target));

class PocketFile {
  const PocketFile(this.path, this.bytes, {this.saved = false});
  final String path;
  final int bytes;
  final bool saved;
  String get name => _name(path);
}

class Pocket extends ChangeNotifier {
  Pocket({IslandStorage? storage})
    : storage = storage ?? IslandStorage.instance;
  final IslandStorage storage;
  final _items = <PocketFile>[];
  List<PocketFile> get items => List.unmodifiable(_items);
  final selected = <String>{};
  bool busy = false, _closed = false;
  bool saving = false;
  String? message;
  String? latestZip;
  List<PocketFile> _undo = [];
  bool get canUndo => _undo.isNotEmpty;
  void _change() {
    if (!_closed) notifyListeners();
  }

  Future<void> flush() => storage.flush();

  Future<void> restore() async {
    if (_closed || busy) return;
    busy = true;
    try {
      final files = await storage.savedFiles();
      final loaded = <PocketFile>[];
      for (final file in files) {
        if (_closed) return;
        final regular =
            await FileSystemEntity.type(file.path, followLinks: false) ==
            FileSystemEntityType.file;
        loaded.add(
          PocketFile(
            file.path,
            regular ? await file.length() : -1,
            saved: true,
          ),
        );
      }
      if (_closed) return;
      final paths = loaded.map((f) => f.path.toLowerCase()).toSet();
      _items.removeWhere(
        (f) => f.saved || paths.contains(f.path.toLowerCase()),
      );
      _items.insertAll(0, loaded);
      if (_items.length > 100) _items.length = 100;
      selected.retainAll(_items.map((f) => f.path));
      if (loaded.any((item) => item.bytes < 0))
        message = 'Часть копий недоступна. Проверьте папку.';
    } catch (_) {
      message = 'Не удалось открыть список сохранённых файлов.';
    } finally {
      busy = false;
      _change();
    }
  }

  List<PocketFile> get toSave => _items
      .where((f) => !f.saved && (selected.isEmpty || selected.contains(f.path)))
      .toList();

  Future<void> save() async {
    if (_closed || busy || transferring) return;
    final pending = toSave;
    if (pending.isEmpty) return;
    busy = saving = true;
    message = null;
    _change();
    try {
      final copies = await storage.saveCopies([
        for (final f in pending) f.path,
      ]);
      if (_closed) return;
      for (var i = 0; i < pending.length; i++) {
        final source = pending[i];
        final index = _items.indexOf(source);
        if (index < 0) continue;
        final path = copies[i].path;
        _items[index] = PocketFile(path, source.bytes, saved: true);
        if (selected.remove(source.path)) selected.add(path);
      }
      message = 'Сохранено копий · ${copies.length}. Оригиналы на месте.';
    } catch (_) {
      message = 'Копии не сохранены. Проверьте файлы и доступ к папке.';
    } finally {
      busy = saving = false;
      _change();
    }
  }

  Future<bool> changeFolder(String parent) async {
    if (_closed || busy || transferring) {
      message = 'Дождитесь завершения работы с файлами.';
      return false;
    }
    busy = true;
    message = null;
    _change();
    try {
      await storage.changeFolder(parent);
      final folder = Directory.fromUri(
        Directory(storage.path).uri.resolve('Files/'),
      );
      for (var i = 0; i < _items.length; i++) {
        final item = _items[i];
        if (!item.saved) continue;
        final path = File.fromUri(
          folder.uri.resolveUri(Uri(pathSegments: [item.name])),
        ).path;
        _items[i] = PocketFile(path, item.bytes, saved: true);
        if (selected.remove(item.path)) selected.add(path);
      }
      _undo = [];
      message = 'Папка выбрана. Прежние файлы на месте.';
      return true;
    } catch (_) {
      message =
          'Не удалось сменить папку. Проверьте доступ и сохранённые файлы.';
      return false;
    } finally {
      busy = false;
      _change();
    }
  }

  Future<void> _rememberList() async {
    try {
      await storage.updateIndex([
        for (final f in _items)
          if (f.saved) f.name,
      ]);
    } catch (_) {
      message = 'Список не сохранён. Проверьте доступ к папке.';
      _change();
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }

  Future<void> add(Iterable<String> paths) async {
    var skipped = 0;
    for (final path in paths.take(100)) {
      if (_closed) return;
      if (_items.length >= 100) {
        skipped++;
        break;
      }
      final file = File(path);
      if (!file.isAbsolute ||
          path.startsWith(r'\\') ||
          path.startsWith('//') ||
          await FileSystemEntity.type(path, followLinks: false) !=
              FileSystemEntityType.file) {
        skipped++;
        continue;
      }
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) {
        skipped++;
        continue;
      }
      if (_items.any((e) => e.path.toLowerCase() == path.toLowerCase()))
        continue;
      _items.insert(0, PocketFile(path, stat.size));
    }
    message = skipped > 0 || paths.length > 100
        ? 'Часть файлов пропущена. До 100 локальных файлов.'
        : null;
    _change();
  }

  void choose(String path) {
    if (!selected.remove(path)) selected.add(path);
    _change();
  }

  void remove(Iterable<String> paths) {
    if (busy) return;
    final ids = paths.toSet();
    _undo = _items.where((f) => ids.contains(f.path)).toList();
    _items.removeWhere((f) => ids.contains(f.path));
    selected.removeAll(ids);
    final saved = _undo.any((f) => f.saved);
    if (saved) unawaited(_rememberList());
    message = saved
        ? 'Убрано из кармана. Копии остались на диске.'
        : 'Убрано из кармана · ${_undo.length}. Оригиналы на месте.';
    _change();
  }

  void undo() {
    if (busy) return;
    for (final item in _undo.reversed) {
      if (_items.length < 100 && !_items.any((i) => i.path == item.path))
        _items.insert(0, item);
    }
    if (_undo.any((f) => f.saved)) unawaited(_rememberList());
    _undo = [];
    message = null;
    _change();
  }

  Future<void> pick() async {
    try {
      final paths = await workspaceChannel.invokeListMethod<String>(
        'pickFiles',
      );
      if (paths != null && paths.isNotEmpty) await add(paths);
    } on PlatformException {
      message = 'Не удалось открыть выбор файлов';
      _change();
    }
  }

  Future<void> use(String method, String path) async {
    try {
      if (method == 'copy') {
        await Clipboard.setData(ClipboardData(text: path));
        message = 'Путь скопирован';
        _change();
        return;
      }
      if (!await File(path).exists()) throw const FileSystemException();
      final ok = await workspaceChannel.invokeMethod<bool>(method, path);
      if (ok != true && method == 'reveal') throw const FileSystemException();
    } on Exception {
      message = 'Файл недоступен. Возможно, его переместили.';
      _change();
    }
  }

  bool transferring = false;
  List<String> get transferSelection => _items
      .where((f) => selected.contains(f.path) || _items.length == 1)
      .map((f) => f.path)
      .toList();

  Future<void> transfer({String? dragPath, bool codex = false}) async {
    if (transferring) return;
    final files = dragPath == null || selected.contains(dragPath)
        ? transferSelection
        : [dragPath];
    if (files.isEmpty) {
      message = 'Выберите файлы для вставки';
      _change();
      return;
    }
    transferring = true;
    message = null;
    _change();
    try {
      if (dragPath != null) {
        final dropped = await workspaceChannel.invokeMethod<bool>(
          'dragFiles',
          files,
        );
        if (dropped != true)
          message = 'Перенос отменён. Можно скопировать файлы.';
      } else if (codex) {
        final result = await workspaceChannel.invokeMethod<String>(
          'pasteToCodex',
          files,
        );
        message = switch (result) {
          'pasted' => 'Проверьте черновик Codex · без отправки',
          'copied' => 'Файлы скопированы. В чате Codex нажмите Ctrl+V',
          _ => 'Не удалось скопировать. Проверьте доступ к файлам.',
        };
      } else {
        final copied = await workspaceChannel.invokeMethod<bool>(
          'copyFiles',
          files,
        );
        message = copied == true
            ? 'Файлы скопированы · вставьте через Ctrl+V'
            : 'Не удалось скопировать. Проверьте доступ к файлам.';
      }
    } on Exception {
      message = 'Не удалось передать файлы. Попробуйте снова.';
    } finally {
      transferring = false;
      _change();
    }
  }

  Future<void> archive() async {
    if (busy || _items.isEmpty) return;
    final files = _items
        .where((f) => selected.isEmpty || selected.contains(f.path))
        .map((f) => f.path)
        .toList();
    busy = true;
    message = null;
    latestZip = null;
    _change();
    try {
      final target = await workspaceChannel.invokeMethod<String>('saveZip');
      if (target == null || target.isEmpty) return;
      if (await FileSystemEntity.type(target, followLinks: false) !=
          FileSystemEntityType.notFound) {
        message = 'Имя занято. Выберите новое имя для ZIP.';
        return;
      }
      await _archiveInBackground(files, target);
      latestZip = target;
      message = 'Готово · ${_name(target)}';
    } on Exception {
      message = 'Не удалось создать ZIP. Проверьте файлы и папку.';
    } finally {
      busy = false;
      _change();
    }
  }
}

class PocketPanel extends StatelessWidget {
  const PocketPanel({super.key, required this.pocket, required this.colors});
  final Pocket pocket;
  final IslandColors colors;
  Widget _action(
    IconData icon,
    String text,
    VoidCallback? tap, {
    bool primary = false,
  }) {
    final fg = primary
        ? (colors.accent.computeLuminance() > .179
              ? Colors.black
              : Colors.white)
        : colors.text;
    return Material(
      color: primary ? colors.accent : colors.panel,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                text,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _icon(String hint, IconData icon, VoidCallback tap) => IconButton(
    tooltip: hint,
    onPressed: tap,
    icon: Icon(icon, size: 18, color: colors.muted),
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints.tightFor(width: 32, height: 36),
  );
  Widget _row(PocketFile f) {
    final selected = pocket.selected.contains(f.path);
    final ext = f.name.contains('.')
        ? f.name.split('.').last.toLowerCase()
        : '';
    final glyph = switch (ext) {
      'png' || 'jpg' || 'jpeg' || 'gif' || 'webp' => Icons.image_outlined,
      'zip' || 'rar' || '7z' => Icons.folder_zip_outlined,
      'mp3' || 'wav' || 'flac' => Icons.audiotrack_rounded,
      'mp4' || 'webm' || 'mov' => Icons.movie_outlined,
      'dart' || 'js' || 'cpp' || 'py' || 'json' => Icons.code_rounded,
      _ => Icons.insert_drive_file_outlined,
    };
    return Material(
      color: selected
          ? Color.alphaBlend(colors.accent.withValues(alpha: .12), colors.panel)
          : colors.panel,
      borderRadius: BorderRadius.circular(14),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => pocket.transfer(dragPath: f.path),
              child: InkWell(
                onTap: () => pocket.choose(f.path),
                borderRadius: BorderRadius.circular(14),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(9, 9, 3, 9),
                  child: Row(
                    children: [
                      Icon(
                        Icons.drag_indicator_rounded,
                        color: colors.muted,
                        size: 15,
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        selected ? Icons.check_circle_rounded : glyph,
                        color: colors.accent,
                        size: 23,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Tooltip(
                          message: f.path,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                f.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.text,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                f.saved
                                    ? f.bytes < 0
                                          ? 'Копия недоступна'
                                          : 'Сохранено  ·  ' + _size(f.bytes)
                                    : '${_size(f.bytes)}  ·  ${File(f.path).parent.uri.pathSegments.where((v) => v.isNotEmpty).lastOrNull ?? 'Диск'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: f.saved ? colors.accent : colors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _icon(
            'Скопировать путь',
            Icons.copy_rounded,
            () => pocket.use('copy', f.path),
          ),
          _icon(
            'Показать в проводнике',
            Icons.folder_open_rounded,
            () => pocket.use('reveal', f.path),
          ),
          _icon(
            'Убрать из кармана',
            Icons.close_rounded,
            () => pocket.remove([f.path]),
          ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pocket,
    builder: (context, _) {
      final files = pocket.items;
      final subset = pocket.selected;
      return Column(
        children: [
          Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    subset.isEmpty
                        ? 'Файлы · ${files.length}'
                        : 'Выбрано · ${subset.length}',
                    style: TextStyle(
                      color: colors.text,
                      fontWeight: FontWeight.w600,
                      fontSize: 17,
                    ),
                  ),
                ),
              ),
              if (files.isNotEmpty) ...[
                _icon(
                  subset.isEmpty ? 'Очистить карман' : 'Убрать выбранные',
                  Icons.remove_circle_outline_rounded,
                  () => pocket.remove(
                    subset.isEmpty ? files.map((e) => e.path) : subset,
                  ),
                ),
                const SizedBox(width: 6),
                _action(
                  Icons.folder_zip_outlined,
                  pocket.busy && !pocket.saving
                      ? 'Сборка…'
                      : subset.isEmpty
                      ? 'Всё в ZIP'
                      : 'В ZIP',
                  pocket.busy ? null : pocket.archive,
                ),
                const SizedBox(width: 7),
              ],
              _action(
                Icons.add_rounded,
                'Добавить',
                pocket.pick,
                primary: files.isEmpty,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: files.isEmpty
                ? Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      color: colors.panel,
                      border: Border.all(
                        color: colors.accent.withValues(alpha: .19),
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(17),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.accent.withValues(alpha: .11),
                          ),
                          child: Icon(
                            Icons.drive_file_move_outline,
                            size: 36,
                            color: colors.accent,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Перетащите файлы сюда',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'Нажмите «Сохранить», чтобы оставить копию,\nили «В Codex», чтобы вставить файл в чат.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: colors.muted,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemBuilder: (_, i) => _row(files[i]),
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemCount: files.length,
                  ),
          ),
          if (files.isNotEmpty) ...[
            const SizedBox(height: 9),
            LayoutBuilder(
              builder: (_, bounds) => Row(
                children: [
                  if (bounds.maxWidth >= 600 || pocket.toSave.isEmpty)
                    SizedBox(
                      width: bounds.maxWidth * .29,
                      child: Text(
                        pocket.transferSelection.isEmpty
                            ? 'Выберите файлы для чата'
                            : 'В черновик · ${pocket.transferSelection.length}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.muted, fontSize: 12),
                      ),
                    ),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (pocket.toSave.isNotEmpty) ...[
                            Tooltip(
                              message: subset.isEmpty
                                  ? 'Сохранить копии всех временных файлов'
                                  : 'Сохранить копии выбранных файлов',
                              child: _action(
                                Icons.save_outlined,
                                pocket.saving ? 'Сохраняю…' : 'Сохранить',
                                pocket.busy || pocket.transferring
                                    ? null
                                    : pocket.save,
                              ),
                            ),
                            const SizedBox(width: 7),
                          ],
                          Tooltip(
                            message: 'Скопировать файлы в буфер обмена',
                            child: _action(
                              Icons.content_copy_rounded,
                              'Копировать',
                              pocket.transferring
                                  ? null
                                  : () => pocket.transfer(),
                            ),
                          ),
                          const SizedBox(width: 7),
                          Tooltip(
                            message: 'Вставить через буфер обмена в открытый чат без отправки',
                            child: _action(
                              Icons.terminal_rounded,
                              'В Codex',
                              pocket.transferring
                                  ? null
                                  : () => pocket.transfer(codex: true),
                              primary: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          SizedBox(
            height: 33,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    pocket.message ??
                        (files.isEmpty
                            ? 'Временные файлы видны до выхода из IslandBot.'
                            : files.every((f) => f.saved)
                            ? 'Копии сохранятся после выхода и обновления.'
                            : 'Без сохранения файлы останутся только до выхода.'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.muted, fontSize: 12),
                  ),
                ),
                if (pocket.canUndo)
                  TextButton(
                    onPressed: pocket.undo,
                    child: Text(
                      'Вернуть',
                      style: TextStyle(color: colors.accent),
                    ),
                  ),
                if (pocket.latestZip != null)
                  _icon(
                    'Показать архив',
                    Icons.folder_open_rounded,
                    () => pocket.use('reveal', pocket.latestZip!),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}
