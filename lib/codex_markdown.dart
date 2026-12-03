import 'l10n.dart';

import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';

import 'codex_project_image.dart';
import 'codex_thread.dart';
import 'notebook.dart' show notebookWebUri;
import 'preferences.dart';

/// Native Flutter content only. Markdown is never passed to a WebView and
/// image sources never become network requests.
class CodexMarkdown extends StatefulWidget {
  const CodexMarkdown({
    super.key,
    required this.text,
    required this.colors,
    this.compact = false,
    this.projectRoot,
    this.openLink = openCodexWebLink,
  });
  final String text;
  final IslandColors colors;
  final bool compact;
  final String? projectRoot;
  final Future<void> Function(Uri) openLink;
  @override
  State<CodexMarkdown> createState() => _CodexMarkdownState();
}

class _CodexMarkdownState extends State<CodexMarkdown> {
  IslandColors get c => widget.colors;
  TextStyle get base => TextStyle(
    color: c.text,
    fontSize: 14,
    height: widget.compact ? 1.4 : 1.48,
  );
  TextStyle get mono =>
      TextStyle(fontFamily: 'Consolas', fontSize: 13, color: c.text);
  late List<md.Node> nodes = _parse();
  int images = 0;
  bool linkFailed = false;

  List<md.Node> _parse() {
    if (widget.text.length > 65536) return [];
    try {
      return md.Document(
        extensionSet: md.ExtensionSet.gitHubWeb,
        encodeHtml: false,
      ).parse(widget.text);
    } catch (_) {
      return [];
    }
  }

  @override
  void didUpdateWidget(CodexMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) {
      nodes = _parse();
      linkFailed = false;
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      await widget.openLink(uri);
      if (mounted && linkFailed) setState(() => linkFailed = false);
    } catch (_) {
      if (mounted) setState(() => linkFailed = true);
    }
  }

  InlineSpan _image(String src, String alt) {
    if (notebookWebUri(src) != null || images++ >= 4) {
      return TextSpan(
        text: alt.isEmpty ? tr('Изображение', 'Image') : alt,
        style: TextStyle(color: c.muted),
      );
    }
    return WidgetSpan(
      child: CodexProjectImage(
        source: src,
        alt: alt,
        colors: c,
        compact: widget.compact,
        projectRoot: widget.projectRoot,
      ),
    );
  }

  InlineSpan _span(md.Node node) {
    if (node is! md.Element) return TextSpan(text: node.textContent);
    final children = node.children ?? const <md.Node>[];
    switch (node.tag) {
      case 'br':
        return const TextSpan(text: '\n');
      case 'a':
        final target = node.attributes['href'] ?? '';
        final uri = notebookWebUri(target);
        if (uri == null &&
            RegExp(
              r'\.(?:png|jpe?g)$',
              caseSensitive: false,
            ).hasMatch(target)) {
          return _image(target, node.textContent);
        }
        if (uri == null) return TextSpan(text: node.textContent);
        return WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Tooltip(
            message: uri.toString(),
            child: InkWell(
              onTap: () => _open(uri),
              child: Text(
                node.textContent.isEmpty ? uri.toString() : node.textContent,
                style: base.copyWith(
                  color: c.accent,
                  decoration: TextDecoration.underline,
                  decorationColor: c.accent.withValues(alpha: .55),
                ),
              ),
            ),
          ),
        );
      case 'img':
        return _image(
          node.attributes['src'] ?? '',
          node.attributes['alt'] ?? '',
        );
      case 'input':
        return TextSpan(
          text: node.attributes.containsKey('checked') ? '☑ ' : '☐ ',
        );
      case 'ul':
      case 'ol':
      case 'pre':
      case 'blockquote':
        return WidgetSpan(child: _block(node));
    }
    final style = switch (node.tag) {
      'code' => mono.copyWith(
        color: c.accent,
        backgroundColor: c.accent.withValues(alpha: .10),
      ),
      'strong' => const TextStyle(fontWeight: FontWeight.w700),
      'em' => const TextStyle(fontStyle: FontStyle.italic),
      'del' => const TextStyle(decoration: TextDecoration.lineThrough),
      _ => null,
    };
    return TextSpan(
      style: style,
      children: [for (final child in children) _span(child)],
    );
  }

  Widget _inline(List<md.Node> children, [TextStyle? style]) => Text.rich(
    TextSpan(children: [for (final child in children) _span(child)]),
    style: style ?? base,
  );

  Widget _block(md.Node node) {
    if (node is! md.Element) return Text(node.textContent, style: base);
    final parts = node.children ?? const <md.Node>[];
    switch (node.tag) {
      case 'hr':
        return Divider(color: c.muted.withValues(alpha: .4));
      case 'pre':
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: c.background,
            borderRadius: BorderRadius.circular(9),
          ),
          child: SingleChildScrollView(
            primary: false,
            scrollDirection: Axis.horizontal,
            child: Text(
              node.textContent.trimRight(),
              style: mono.copyWith(height: 1.38),
            ),
          ),
        );
      case 'ol':
      case 'ul':
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, item) in parts.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.tag == 'ol' ? '${start + i}.  ' : '•  ',
                      style: base.copyWith(color: c.accent),
                    ),
                    Expanded(child: _block(item)),
                  ],
                ),
              ),
          ],
        );
      case 'blockquote':
        return Container(
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: c.accent, width: 2)),
          ),
          child: _blocks(parts),
        );
      case 'table':
        final rows = [
          for (final section in parts.whereType<md.Element>())
            for (final row
                in (section.children ?? const <md.Node>[])
                    .whereType<md.Element>())
              row,
        ];
        return SingleChildScrollView(
          primary: false,
          scrollDirection: Axis.horizontal,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in rows)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final cell in row.children ?? const <md.Node>[])
                      Container(
                        width: widget.compact ? 136 : 176,
                        padding: const EdgeInsets.all(5),
                        decoration: BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: c.muted.withValues(alpha: .25),
                            ),
                          ),
                        ),
                        child: _block(cell),
                      ),
                  ],
                ),
            ],
          ),
        );
      case 'th':
        return _inline(parts, base.copyWith(fontWeight: FontWeight.bold));
      case 'li':
        if (parts.any(
          (e) =>
              e is md.Element &&
              const ['ul', 'ol', 'p', 'pre', 'blockquote'].contains(e.tag),
        )) {
          final groups = <Widget>[];
          var inline = <md.Node>[];
          for (final child in parts) {
            if (child is md.Element &&
                const [
                  'ul',
                  'ol',
                  'p',
                  'pre',
                  'blockquote',
                ].contains(child.tag)) {
              if (inline.isNotEmpty) groups.add(_inline(inline));
              inline = [];
              groups.add(_block(child));
            } else {
              inline.add(child);
            }
          }
          if (inline.isNotEmpty) groups.add(_inline(inline));
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: groups,
          );
        }
    }
    if (RegExp(r'^h[1-6]$').hasMatch(node.tag)) {
      final level = int.parse(node.tag[1]);
      return _inline(
        parts,
        base.copyWith(
          fontWeight: FontWeight.w700,
          height: 1.25,
          fontSize: widget.compact
              ? 16
              : level == 1
              ? 21
              : level == 2
              ? 18
              : 16,
        ),
      );
    }
    return _inline(parts);
  }

  Widget _blocks(List<md.Node> parts) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, part) in parts.indexed) ...[
        if (i > 0) SizedBox(height: widget.compact ? 5 : 9),
        _block(part),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    images = 0;
    if (nodes.isEmpty ||
        (nodes.length == 1 &&
            nodes.first is md.Element &&
            (nodes.first as md.Element).tag == 'p' &&
            nodes.first.textContent == widget.text &&
            (nodes.first as md.Element).children!.every((n) => n is md.Text))) {
      return widget.compact
          ? Text(widget.text, style: base)
          : SelectableText(widget.text, style: base);
    }
    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _blocks(nodes),
          if (linkFailed)
            Text(
              tr('Не удалось открыть ссылку', 'Could not open link'),
              style: base.copyWith(color: c.muted),
            ),
        ],
      ),
    );
  }
}
