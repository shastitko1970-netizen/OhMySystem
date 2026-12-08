import 'l10n.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

File _file(Directory root, String name) =>
    File.fromUri(root.uri.resolveUri(Uri(pathSegments: [name])));
Directory _folder(Directory root, String name) =>
    Directory.fromUri(root.uri.resolveUri(Uri(pathSegments: [name])));

Future<FileSystemEntityType> _type(FileSystemEntity item) =>
    FileSystemEntity.type(item.path, followLinks: false);

bool _local(String path) =>
    Directory(path).isAbsolute &&
    !path.startsWith(r'\\') &&
    !path.startsWith('//');

Future<void> _writeJson(File file, Object value) async {
  await file.parent.create(recursive: true);
  final temp = File(
    file.path +
        '.$pid.' +
        DateTime.now().microsecondsSinceEpoch.toString() +
        '.tmp',
  );
  await temp.create(exclusive: true);
  try {
    await temp.writeAsString(jsonEncode(value), flush: true);
    await temp.rename(file.path);
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

// Only paths created by this transaction can be removed on rollback.
// Non-recursive cleanup leaves unrelated external changes untouched.
class _Copies {
  final created = <FileSystemEntity>[];

  Future<void> rollback() async {
    for (final item in created.reversed) {
      try {
        await item.delete();
      } on FileSystemException {
        // Another process may have moved a new file or populated a folder.
      }
    }
  }

  Future<Directory> newFolder(Directory parent) async {
    for (var i = 1; i <= 1000; i++) {
      final candidate = _folder(
        parent,
        i == 1 ? 'IslandBot' : 'IslandBot ($i)',
      );
      if (await _type(candidate) != FileSystemEntityType.notFound) continue;
      await candidate.create();
      created.add(candidate);
      return candidate;
    }
    throw const FileSystemException('Folder names exhausted');
  }

  Future<File> copy(
    File source,
    Directory target, {
    bool allowSuffix = false,
  }) async {
    if (await _type(source) != FileSystemEntityType.file) {
      throw const FileSystemException('File unavailable');
    }
    final size = await source.length();
    final name = source.uri.pathSegments.last;
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    for (var i = 1; i <= 1000; i++) {
      final file = _file(target, i == 1 ? name : '$stem ($i)$ext');
      try {
        await file.create(exclusive: true);
      } on PathExistsException {
        if (allowSuffix) continue;
        rethrow;
      }
      created.add(file);
      await source.copy(file.path);
      if (await file.length() != size || await source.length() != size) {
        throw const FileSystemException('Source changed during copy');
      }
      return file;
    }
    throw const FileSystemException('File names exhausted');
  }
}

/// Only the notebook and explicit Pocket copies are portable. Preferences,
/// the folder pointer and account-bound DPAPI vaults stay in the local profile.
class IslandStorage extends ChangeNotifier {
  IslandStorage({Directory? local}) : _localRoot = local;
  static final instance = IslandStorage();
  final Directory? _localRoot;
  Directory get _base {
    if (_localRoot != null) return _localRoot;
    final path = Platform.environment['LOCALAPPDATA'];
    if (path == null || path.isEmpty)
      throw const FileSystemException('No profile');
    return _folder(Directory(path), 'IslandBot');
  }

  Directory? _custom;
  String get path => (_custom ?? _base).path;
  File get _pointer => _file(_base, 'storage.json');
  Future<void>? _startup;
  String? error;

  Future<void> initialize() => _startup ??= _init();
  Future<void> _init() async {
    try {
      final pointer = _pointer;
      if (await _type(pointer) == FileSystemEntityType.notFound) return;
      if (await _type(pointer) != FileSystemEntityType.file ||
          await pointer.length() > 256 * 1024)
        throw const FormatException();
      final raw = jsonDecode(await pointer.readAsString());
      if (raw is! Map ||
          raw['version'] != 1 ||
          raw['path'] is! String ||
          !_local(raw['path']))
        throw const FormatException();
      _custom = Directory(raw['path']);
    } catch (_) {
      // Never fall back to an older notebook when the chosen folder is offline.
      error = tr(
        'Не удалось прочитать настройки папки IslandBot.',
        'Could not read IslandBot folder settings.',
      );
    }
  }

  Future<void> _tail = Future.value();

  // A note saved during migration is applied to the newly committed directory,
  // or to the old one when the migration has rolled back.
  Future<T> run<T>(Future<T> Function(Directory) operation) async {
    final before = _tail;
    final done = Completer<void>();
    _tail = done.future;
    try {
      await before;
      await initialize();
      if (error != null)
        throw const FileSystemException('Invalid storage location');
      final folder = _custom ?? _base;
      if (_custom != null &&
          await _type(folder) != FileSystemEntityType.directory) {
        throw const FileSystemException('Storage folder unavailable');
      }
      return await operation(folder);
    } finally {
      done.complete();
    }
  }

  Future<List<Map<String, String>>> projects() => run((root) async {
    final f = _file(root, 'projects.json');
    if (!await f.exists()) return [];
    final rows = jsonDecode(await f.readAsString()) as List;
    return rows.map((r) {
      final row = Map<String, String>.from(r as Map);
      if (!_local(row['path']!)) throw const FormatException();
      return row;
    }).toList();
  });
  Future<void> linkDrive(String path, String name, String url) =>
      run((root) async {
        final uri = Uri.parse(url);
        if (uri.scheme != 'https' ||
            ![
              'drive.google.com',
              'docs.google.com',
              'sheets.google.com',
              'slides.google.com',
            ].contains(uri.host))
          throw const FormatException();
        final f = _file(root, 'projects.json');
        final rows = jsonDecode(await f.readAsString()) as List;
        final row = rows.singleWhere((p) => p['path'] == path);
        row['driveName'] = name;
        row['driveUrl'] = url;
        await _writeJson(f, rows);
      });
  Future<void> saveProjects(List<Map<String, String>> rows) =>
      run((root) => _writeJson(_file(root, 'projects.json'), rows));

  Future<void> updateProject(String path, Map<String, String>? changes) => run((
    root,
  ) async {
    if (!_local(path)) throw const FormatException('Invalid project path');
    final file = _file(root, 'projects.json');
    final rows = await file.exists()
        ? (jsonDecode(await file.readAsString()) as List)
              .map((row) => Map<String, String>.from(row as Map))
              .toList()
        : <Map<String, String>>[];
    String key(String value) => value
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'/+$'), '')
        .toLowerCase();
    final index = rows.indexWhere((r) => key(r['path']!) == key(path));
    if (changes == null) {
      if (index < 0) return;
      rows.removeAt(index);
    } else if (index < 0) {
      rows.add({...changes, 'path': path});
    } else {
      rows[index] = {...rows[index], ...changes, 'path': rows[index]['path']!};
    }
    await _writeJson(file, rows);
  });
  Future<void> flush() => _tail;
  void notesChanged() => notifyListeners();

  static Future<Directory> _files(Directory root, {bool create = false}) async {
    final folder = _folder(root, 'Files');
    final type = await _type(folder);
    if (type == FileSystemEntityType.notFound) {
      if (create) await folder.create(recursive: true);
    } else if (type != FileSystemEntityType.directory) {
      throw const FileSystemException('Invalid Files directory');
    }
    return folder;
  }

  static void _validate(List<String> names) {
    if (names.length > 100 ||
        names.map((n) => n.toLowerCase()).toSet().length != names.length ||
        names.any(
          (n) =>
              n.isEmpty ||
              n.endsWith('.') ||
              n.endsWith(' ') ||
              RegExp(r'[\\/:*?"<>|\x00-\x1f]').hasMatch(n),
        )) {
      throw const FormatException('Invalid file list');
    }
  }

  static Future<List<String>> _read(Directory folder) async {
    final index = _file(folder, 'pocket.json');
    if (await _type(index) == FileSystemEntityType.notFound) return [];
    if (await _type(index) != FileSystemEntityType.file ||
        await index.length() > 1024 * 1024)
      throw const FormatException();
    final raw = jsonDecode(await index.readAsString());
    if (raw is! Map || raw['version'] != 1 || raw['files'] is! List) {
      throw const FormatException();
    }
    final names = List<String>.from(raw['files']);
    _validate(names);
    return names;
  }

  static Future<void> _index(Directory folder, List<String> names) async {
    _validate(names);
    await _writeJson(_file(folder, 'pocket.json'), {
      'version': 1,
      'files': names,
    });
  }

  Future<List<File>> savedFiles() => run((root) async {
    final names = await _read(root);
    final dir = await _files(root);
    return [for (final name in names) _file(dir, name)];
  });

  Future<void> updateIndex(List<String> names) =>
      run((root) => _index(root, names));

  Future<List<File>> saveCopies(List<String> paths) => run((root) async {
    final old = await _read(root);
    if (old.length + paths.length > 100) throw const FormatException();
    final folder = await _files(root, create: true);
    final batch = _Copies();
    try {
      final copies = <File>[];
      for (final path in paths) {
        if (!_local(path)) throw const FormatException();
        copies.add(await batch.copy(File(path), folder, allowSuffix: true));
      }
      await _index(root, [
        for (final f in copies) f.uri.pathSegments.last,
        ...old,
      ]);
      return copies;
    } catch (_) {
      await batch.rollback();
      rethrow;
    }
  });

  Future<void> changeFolder(String parent) => run((old) async {
    if (!_local(parent)) throw const FormatException();
    final dest = Directory(parent);
    if (await _type(dest) != FileSystemEntityType.directory) {
      throw const FileSystemException('Invalid destination');
    }
    if (await old.exists() &&
        await FileSystemEntity.identical(old.path, dest.path))
      return;
    final names = await _read(old);
    final batch = _Copies();
    try {
      final next = await batch.newFolder(dest);
      final projects = _file(old, 'projects.json');
      if (await _type(projects) != FileSystemEntityType.notFound)
        await batch.copy(projects, next);
      final notebook = _file(old, 'notebook.json');
      if (await _type(notebook) != FileSystemEntityType.notFound) {
        await batch.copy(notebook, next);
      }
      if (names.isNotEmpty) {
        final source = await _files(old);
        final files = await _files(next, create: true);
        batch.created.add(files);
        for (final name in names) {
          await batch.copy(_file(source, name), files);
        }
        await batch.copy(_file(old, 'pocket.json'), next);
      }
      // Commit the pointer last, after every required copy has succeeded.
      await _writeJson(_pointer, {'version': 1, 'path': next.path});
      _custom = next;
    } catch (_) {
      await batch.rollback();
      rethrow;
    }
    notifyListeners();
  });
}
