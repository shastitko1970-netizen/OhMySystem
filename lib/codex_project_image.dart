import 'l10n.dart';

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'codex_activity.dart';
import 'preferences.dart';

const _limit = 4 * 1024 * 1024;
final _trustedRoot = findIslandProjectRoot();

/// Resolve only local project files. Reject network paths, alternate streams
/// and symlinks before touching a candidate outside the trusted directory.
Future<Uint8List?> readCodexImage(String source, {String? projectRoot}) async {
  if (source.isEmpty || source.length > 4096) return null;
  try {
    var name = Uri.decodeComponent(source).replaceAll('\\', '/');
    if (name.startsWith('file:///')) name = name.substring(7);
    if (Platform.isWindows && RegExp(r'^/[a-zA-Z]:/').hasMatch(name)) {
      name = name.substring(1);
    }
    final relative = Platform.isWindows
        ? name.replaceFirst(RegExp(r'^[a-zA-Z]:/'), '')
        : name;
    if (name.startsWith('//') ||
        relative.contains(':') ||
        RegExp(r'[\x00-\x1f?#]').hasMatch(name) ||
        name.split('/').contains('..') ||
        !const [
          '.png',
          '.jpeg',
          '.jpg',
        ].contains(p.extension(name).toLowerCase())) {
      return null;
    }
    final root = projectRoot ?? _trustedRoot;
    if (root == null ||
        root.isEmpty ||
        !p.isAbsolute(root) ||
        root.replaceAll('\\', '/').startsWith('//'))
      return null;
    final base = p.normalize(p.absolute(root));
    final path = p.normalize(p.join(base, name));
    if (!p.isWithin(base, path)) return null;
    var file = base;
    for (final part in p.split(p.relative(path, from: base))) {
      file = p.join(file, part);
      final type = await FileSystemEntity.type(file, followLinks: false);
      if (type !=
          (p.equals(file, path)
              ? FileSystemEntityType.file
              : FileSystemEntityType.directory))
        return null;
    }
    final real = await File(path).resolveSymbolicLinks();
    if (!p.isWithin(await Directory(base).resolveSymbolicLinks(), real))
      return null;
    final input = await File(real).open();
    final Uint8List bytes;
    try {
      final size = await input.length();
      if (size < 8 || size > _limit) return null;
      bytes = await input.read(size);
      if (bytes.length != size) return null;
    } finally {
      await input.close();
    }
    final png = p.extension(path).toLowerCase() == '.png';
    final signature = png
        ? const [137, 80, 78, 71, 13, 10, 26, 10]
        : const [255, 216, 255];
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return null;
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final info = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (info.width > 8192 ||
            info.height > 8192 ||
            info.width * info.height > 16000000)
          return null;
      } finally {
        info.dispose();
      }
    } finally {
      buffer.dispose();
    }
    return bytes;
  } catch (_) {
    return null;
  }
}

class CodexProjectImage extends StatefulWidget {
  const CodexProjectImage({
    super.key,
    required this.source,
    required this.alt,
    required this.colors,
    required this.compact,
    this.projectRoot,
  });
  final String source, alt;
  final String? projectRoot;
  final IslandColors colors;
  final bool compact;

  @override
  State<CodexProjectImage> createState() => _CodexProjectImageState();
}

class _CodexProjectImageState extends State<CodexProjectImage> {
  late Future<Uint8List?> _bytes = _load();
  Future<Uint8List?> _load() =>
      readCodexImage(widget.source, projectRoot: widget.projectRoot);
  @override
  void didUpdateWidget(CodexProjectImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source ||
        oldWidget.projectRoot != widget.projectRoot)
      _bytes = _load();
  }

  ImageProvider _bounded(Uint8List bytes, int size) => ResizeImage(
    MemoryImage(bytes),
    width: size,
    height: size,
    policy: ResizeImagePolicy.fit,
  );

  void _show(Uint8List bytes) {
    final c = widget.colors;
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: c.background,
        insetPadding: const EdgeInsets.all(5),
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              maxScale: 5,
              child: Image(
                image: _bounded(bytes, 1400),
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => Center(
                  child: Text(
                    tr(
                      'Не удалось открыть изображение',
                      'Could not open image',
                    ),
                    style: TextStyle(color: c.text),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 4,
              top: 4,
              child: IconButton.filled(
                icon: const Icon(Icons.close_rounded),
                tooltip: tr('Закрыть изображение', 'Close image'),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snapshot) {
      final bytes = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      final alt = widget.alt.isEmpty ? tr('Изображение', 'Image') : widget.alt;
      Widget fallback() =>
          Text(alt, style: TextStyle(color: widget.colors.muted, fontSize: 12));
      if (bytes == null) return fallback();
      return Tooltip(
        message: tr('Увеличить изображение', 'Zoom image'),
        child: InkWell(
          onTap: () => _show(bytes),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Image(
              image: _bounded(bytes, 480),
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              height: widget.compact ? 74 : 155,
              semanticLabel: alt,
              errorBuilder: (_, _, _) => fallback(),
            ),
          ),
        ),
      );
    },
  );
}
