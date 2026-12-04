import 'l10n.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'clipboard_history.dart';
import 'preferences.dart';

const _channel = MethodChannel('island/clipboard');
Map<ClipKind, (String, IconData)> get _types => <ClipKind, (String, IconData)>{
  ClipKind.text: (tr('Текст', 'Text'), Icons.notes_rounded),
  ClipKind.code: (tr('Код', 'Code'), Icons.code_rounded),
  ClipKind.link: (tr('Ссылки', 'Links'), Icons.link_rounded),
  ClipKind.image: (tr('Фото', 'Photo'), Icons.image_outlined),
  ClipKind.files: (tr('Файлы', 'Files'), Icons.folder_open_rounded),
  ClipKind.color: (tr('Цвета', 'Colors'), Icons.palette_outlined),
};

enum _Action { clear, disable, all, saveToDisk, memoryOnly }

class ClipboardPanel extends StatefulWidget {
  const ClipboardPanel({
    super.key,
    required this.history,
    required this.colors,
    required this.active,
    required this.request,
    required this.onPasted,
  });
  final ClipboardHistory history;
  final IslandColors colors;
  final bool active;
  final ValueNotifier<int> request;
  final VoidCallback onPasted;

  @override
  State<ClipboardPanel> createState() => _ClipboardPanelState();
}

class _ClipboardPanelState extends State<ClipboardPanel> {
  ClipboardHistory get h => widget.history;
  IslandColors get c => widget.colors;
  final query = TextEditingController();
  final searchFocus = FocusNode();
  final list = ScrollController();
  ClipKind? kind;
  bool pinned = false, zoom = false, dictations = false;
  bool remember = false;
  String? selected;
  String target = '';
  _Action? confirmation;
  List<ClipItem> get entries {
    final matches = h.search(query.text, kind: kind, pinnedOnly: pinned);
    return dictations
        ? matches.where((item) => item.source == 'TinyASR').toList()
        : matches;
  }

  @override
  void initState() {
    super.initState();
    widget.request.addListener(reopen);
    if (widget.active) open();
  }

  @override
  void didUpdateWidget(ClipboardPanel old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) open();
  }

  void reopen() {
    query.clear();
    kind = null;
    pinned = false;
    dictations = false;
    reset();
    open();
  }

  void open() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active) return;
      setState(() {
        confirmation = null;
        zoom = false;
        target = '';
      });
      if (h.enabled) {
        searchFocus.requestFocus();
        query.selection = TextSelection(
          baseOffset: 0,
          extentOffset: query.text.length,
        );
      }
      unawaited(readTarget());
    });
  }

  Future<void> readTarget() async {
    try {
      final value = await _channel.invokeMethod<String>('targetName');
      if (mounted && widget.active)
        setState(
          () => target = (value ?? '').replaceFirst(
            RegExp(r'\.exe$', caseSensitive: false),
            '',
          ),
        );
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  @override
  void dispose() {
    widget.request.removeListener(reopen);
    query.dispose();
    searchFocus.dispose();
    list.dispose();
    super.dispose();
  }

  void reset() {
    setState(() {
      selected = null;
      zoom = false;
      confirmation = null;
    });
    if (list.hasClients) list.jumpTo(0);
  }

  void move(int delta) {
    final items = entries;
    if (items.isEmpty) return;
    final current = items.indexWhere((e) => e.id == selected);
    final index = ((current < 0 ? 0 : current) + delta).clamp(
      0,
      items.length - 1,
    );
    setState(() => selected = items[index].id);
    if (!list.hasClients) return;
    final top = index * 54.0;
    final bottom = top + 54 - list.position.viewportDimension;
    if (top < list.offset || bottom > list.offset) {
      list.jumpTo(
        (top < list.offset ? top : bottom).clamp(
          0.0,
          list.position.maxScrollExtent,
        ),
      );
    }
  }

  Future<void> paste(ClipItem item) async {
    if (h.busy || !widget.active || confirmation != null) return;
    final result = await h.paste(item);
    if (mounted && widget.active && result == 'pasted') widget.onPasted();
  }

  Widget icon(
    String title,
    IconData glyph,
    VoidCallback? tap, {
    bool on = false,
    double width = 32,
  }) => Tooltip(
    message: title,
    child: IconButton(
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: width, height: 32),
      onPressed: tap,
      icon: Icon(
        glyph,
        color: tap == null
            ? c.muted.withValues(alpha: .45)
            : on
            ? c.accent
            : c.muted,
        size: 18,
      ),
    ),
  );
  Widget button(
    String title,
    VoidCallback? tap, {
    bool primary = false,
    IconData? glyph,
  }) => Material(
    color: primary ? c.accent : c.panel,
    borderRadius: BorderRadius.circular(11),
    child: InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(11),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 11),
        child: Builder(
          builder: (_) {
            final color = primary
                ? (c.accent.computeLuminance() > .179
                      ? Colors.black
                      : Colors.white)
                : c.text;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (glyph != null) ...[
                  Icon(glyph, color: color, size: 16),
                  const SizedBox(width: 6),
                ],
                Text(
                  title,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                    color: color,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
  Text label(
    String s, {
    double size = 12,
    Color? color,
    bool bold = false,
    int lines = 1,
  }) => Text(
    s,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color ?? c.muted,
      fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      fontSize: size,
      height: 1.3,
    ),
  );

  Widget storageSwitch({bool initial = false}) {
    final enabled = initial ? remember : h.persistent;
    final ink = enabled ? c.accent : c.muted;
    return Semantics(
      toggled: enabled,
      label: tr('Сохранять историю на диске', 'Save history to disk'),
      child: Tooltip(
        message: initial
            ? tr(
                'Шифрование Windows для текущей учётной записи (DPAPI)',
                'Windows encryption for this account (DPAPI)',
              )
            : enabled
            ? tr(
                'История на диске зашифрована Windows (DPAPI)',
                'History encrypted by Windows (DPAPI)',
              )
            : tr(
                'Хранить историю после перезапуска',
                'Keep history after restart',
              ),
        child: Material(
          color: enabled ? c.accent.withValues(alpha: .1) : c.panel,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: h.busy
                ? null
                : () => setState(() {
                    if (initial) {
                      remember = !remember;
                    } else {
                      confirmation = enabled
                          ? _Action.memoryOnly
                          : _Action.saveToDisk;
                    }
                  }),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: initial ? 14 : 9,
                vertical: 7,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (initial) ...[
                    Icon(Icons.lock_outline_rounded, size: 16, color: ink),
                    const SizedBox(width: 7),
                  ],
                  label(
                    initial
                        ? tr('Сохранять на диске', 'Save to disk')
                        : enabled
                        ? tr('На диске', 'On disk')
                        : tr('В памяти', 'In memory'),
                    bold: true,
                    color: enabled || !initial ? ink : c.text,
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 160),
                    width: 30,
                    height: 18,
                    padding: const EdgeInsets.all(3),
                    alignment: enabled
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      color: enabled
                          ? c.accent
                          : c.muted.withValues(alpha: .28),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: enabled && c.accent.computeLuminance() > .179
                            ? Colors.black
                            : Colors.white,
                      ),
                      child: const SizedBox.square(dimension: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget intro() => Center(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: c.accent.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(Icons.content_paste_rounded, size: 24, color: c.accent),
          ),
          const SizedBox(height: 12),
          label(
            tr('История буфера обмена', 'Clipboard history'),
            size: 19,
            bold: true,
            color: c.text,
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: 360,
            child: Text(
              tr(
                'Здесь появятся новые копии текста, кода, ссылок, цветов, файлов и картинок.',
                'New text, code, links, colors, files and pictures will appear here.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 13, height: 1.45),
            ),
          ),
          if (h.store != null) ...[
            const SizedBox(height: 14),
            storageSwitch(initial: true),
            const SizedBox(height: 6),
            SizedBox(
              width: 386,
              child: Text(
                remember
                    ? tr(
                        'Windows зашифрует историю для вашей учётной записи (DPAPI). Копии останутся после перезапуска.',
                        'Windows will encrypt history for your account (DPAPI). Copies survive restarts.',
                      )
                    : tr(
                        'По умолчанию копии и закрепления хранятся в памяти до выхода из Oh My System.',
                        'By default, copies and pins stay in memory until you exit Oh My System.',
                      ),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 12, height: 1.35),
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: 370,
            child: Text(
              tr(
                'Перед копированием личных данных поставьте запись на паузу. Фильтр не распознаёт все секреты.',
                'Pause recording before copying private data. The filter can miss secrets.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted, fontSize: 12, height: 1.35),
            ),
          ),
          const SizedBox(height: 18),
          button(
            tr('Включить историю', 'Enable history'),
            h.busy
                ? null
                : () async {
                    final persist = remember;
                    await h.setEnabled(true);
                    if (!mounted || !h.enabled) return;
                    remember = false;
                    if (persist) await h.setPersistent(true);
                    if (mounted) open();
                  },
            primary: true,
            glyph: Icons.add_rounded,
          ),
          if (h.message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: label(h.message!, lines: 2),
            ),
        ],
      ),
    ),
  );
  Widget filter(ClipKind? k) {
    final active = k == kind;
    return Expanded(
      flex: k == ClipKind.link
          ? 13
          : k == ClipKind.files
          ? 12
          : k == null || k == ClipKind.code
          ? 8
          : 10,
      child: Semantics(
        selected: active,
        button: true,
        child: InkWell(
          onTap: () {
            kind = k;
            reset();
          },
          borderRadius: BorderRadius.circular(10),
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 155),
            decoration: BoxDecoration(
              color: active
                  ? c.accent.withValues(alpha: .16)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: label(
                k == null ? tr('Все', 'All') : _types[k]!.$1,
                bold: active,
                color: active ? c.accent : c.muted,
                size: 12.5,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget thumb(ClipItem e) {
    final image = e.kind == ClipKind.image && e.bytes != null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: Container(
        width: 32,
        height: 32,
        color: e.argb == null
            ? c.accent.withValues(alpha: .11)
            : Color(e.argb!),
        child: image
            ? Image.memory(
                e.bytes!,
                fit: BoxFit.cover,
                cacheWidth: e.width >= e.height ? 80 : null,
                cacheHeight: e.height > e.width ? 80 : null,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.broken_image_outlined, color: c.muted, size: 15),
              )
            : e.argb != null
            ? null
            : Icon(_types[e.kind]!.$2, size: 17, color: c.accent),
      ),
    );
  }

  String time(DateTime at) {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(at.hour)}:${pad(at.minute)}';
  }

  Widget tile(ClipItem e, bool active) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Material(
      color: active
          ? Color.alphaBlend(c.accent.withValues(alpha: .13), c.panel)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => setState(() => selected = e.id),
        onDoubleTap: () => paste(e),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7),
          child: Row(
            children: [
              thumb(e),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label(e.title, color: c.text, size: 13, bold: true),
                    const SizedBox(height: 2),
                    label(
                      '${time(e.at)} · ${e.source.isEmpty ? _types[e.kind]!.$1 : e.source}',
                      size: 11,
                    ),
                  ],
                ),
              ),
              if (e.pinned)
                Icon(Icons.push_pin_rounded, color: c.accent, size: 13),
            ],
          ),
        ),
      ),
    ),
  );
  Widget preview(ClipItem e) {
    if ((e.kind == ClipKind.text || e.kind == ClipKind.code) &&
        e.text.length > 3600) {
      const stride = 1400;
      int boundary(int n) {
        if (n >= e.text.length) return e.text.length;
        final u = e.text.codeUnitAt(n);
        return u >= 0xdc00 && u <= 0xdfff ? n - 1 : n;
      }

      final code = e.kind == ClipKind.code;
      return ListView.builder(
        key: ValueKey((e.id, zoom)),
        itemCount: (e.text.length + stride - 1) ~/ stride,
        itemBuilder: (_, i) {
          final chunk = e.text.substring(
            boundary(i * stride),
            boundary((i + 1) * stride),
          );
          return Text.rich(
            code ? TextSpan(children: codeSpans(chunk)) : TextSpan(text: chunk),
            style: TextStyle(
              fontFamily: code ? 'Consolas' : null,
              color: c.text,
              fontSize: zoom ? 14 : 12.5,
              height: 1.42,
            ),
          );
        },
      );
    }
    final text = e.text;
    Widget scroll(Widget child) =>
        SingleChildScrollView(key: ValueKey((e.id, zoom)), child: child);
    switch (e.kind) {
      case ClipKind.image:
        if (e.bytes == null) return label(tr('Нет изображения', 'No image'));
        return ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: Image.memory(
                e.bytes!,
                fit: BoxFit.contain,
                cacheWidth: e.width > (zoom ? 1200 : 640)
                    ? (zoom ? 1200 : 640)
                    : null,
                cacheHeight: e.height > (zoom ? 900 : 480) && e.width < 400
                    ? (zoom ? 900 : 480)
                    : null,
                errorBuilder: (_, _, _) => label(
                  tr(
                    'Не удалось показать изображение',
                    'Could not display image',
                  ),
                  lines: 2,
                ),
              ),
            ),
          ),
        );
      case ClipKind.color:
        final swatch = Color(e.argb ?? 0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: swatch,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.muted.withValues(alpha: .25)),
                ),
              ),
            ),
            const SizedBox(height: 9),
            label(e.text, bold: true, color: c.text, size: 16),
            label(
              'RGB  ${(swatch.r * 255).round()}  ${(swatch.g * 255).round()}  ${(swatch.b * 255).round()}',
            ),
          ],
        );
      case ClipKind.files:
        return ListView.builder(
          itemCount: e.paths.length,
          itemBuilder: (_, i) {
            final path = e.paths[i], name = path.split(RegExp(r'[\\/]')).last;
            return Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(name, bold: true, color: c.text, size: 13),
                  label(path, lines: zoom ? 6 : 2, size: 11),
                ],
              ),
            );
          },
        );
      case ClipKind.link:
        final uri = Uri.tryParse(text.trim());
        return scroll(
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.language_rounded, size: 28, color: c.accent),
              const SizedBox(height: 9),
              label(
                uri?.host ?? e.title,
                bold: true,
                size: 15,
                color: c.text,
                lines: 2,
              ),
              const SizedBox(height: 8),
              Text(
                text,
                style: TextStyle(color: c.accent, fontSize: 12, height: 1.45),
              ),
            ],
          ),
        );
      case ClipKind.code:
        return scroll(
          Text.rich(
            TextSpan(children: codeSpans(text)),
            style: TextStyle(
              fontFamily: 'Consolas',
              fontSize: zoom ? 14 : 12.5,
              height: 1.42,
              color: c.text,
            ),
          ),
        );
      case ClipKind.text:
        return scroll(
          Text(
            text,
            style: TextStyle(
              fontSize: zoom ? 15 : 13,
              height: 1.45,
              color: c.text,
            ),
          ),
        );
    }
  }

  List<TextSpan> codeSpans(String text) {
    final regex = RegExp(
      r'''//[^\n]*|#[^\n]*|"(?:[^"\\]|\\.)*"|'(?:[^'\\]|\\.)*'|\b(?:class|enum|return|if|else|import|export|from|let|var|const|int|String|def|void|async|await|true|false|null|function|for|while|SELECT|FROM|WHERE|INSERT|UPDATE|public|private|new|final|print)\b|\b\d+(?:\.\d+)?\b''',
    );
    final spans = <TextSpan>[];
    var pos = 0;
    for (final match in regex.allMatches(text).take(650)) {
      if (match.start > pos)
        spans.add(TextSpan(text: text.substring(pos, match.start)));
      final s = match.group(0)!;
      final color = s.startsWith('//') || s.startsWith('#')
          ? c.muted
          : s.startsWith('"') || s.startsWith("'")
          ? Color.lerp(c.accent, c.text, .5)
          : c.accent;
      spans.add(
        TextSpan(
          text: s,
          style: TextStyle(color: color, fontWeight: FontWeight.w600),
        ),
      );
      pos = match.end;
    }
    spans.add(TextSpan(text: text.substring(pos)));
    return spans;
  }

  Widget detail(ClipItem e) => Container(
    key: ValueKey(e.id),
    padding: const EdgeInsets.fromLTRB(12, 4, 8, 10),
    decoration: BoxDecoration(
      color: c.panel,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: label(
                e.language ?? _types[e.kind]!.$1,
                color: c.accent,
                bold: true,
              ),
            ),
            icon(
              e.pinned ? tr('Открепить', 'Unpin') : tr('Закрепить', 'Pin'),
              e.pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
              () => h.togglePin(e),
              on: e.pinned,
            ),
            icon(
              tr('Удалить запись', 'Delete entry'),
              Icons.delete_outline_rounded,
              () {
                setState(() {
                  zoom = false;
                  selected = null;
                });
                h.remove(e);
              },
            ),
            icon(
              zoom
                  ? tr('К списку', 'Back to list')
                  : tr('Развернуть превью', 'Expand preview'),
              zoom
                  ? Icons.close_fullscreen_rounded
                  : Icons.open_in_full_rounded,
              () => setState(() => zoom = !zoom),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 4),
            child: SizedBox(width: double.infinity, child: preview(e)),
          ),
        ),
        const SizedBox(height: 7),
        label(e.subtitle, size: 11),
      ],
    ),
  );

  Widget confirm() {
    final action = confirmation!;
    if (action == _Action.saveToDisk || action == _Action.memoryOnly) {
      final turnOn = action == _Action.saveToDisk;
      return Center(
        child: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded, color: c.accent, size: 32),
              const SizedBox(height: 14),
              label(
                turnOn
                    ? tr('Сохранять историю на диске?', 'Save history to disk?')
                    : tr(
                        'Оставить копии только в памяти?',
                        'Keep copies in memory only?',
                      ),
                color: c.text,
                bold: true,
                size: 17,
                lines: 2,
              ),
              const SizedBox(height: 10),
              Text(
                turnOn
                    ? tr(
                        'Windows зашифрует текущие и новые записи для вашей учётной записи (DPAPI). Копии и закрепления останутся после перезапуска и обновления Oh My System.',
                        'Windows will encrypt current and future entries for your account (DPAPI). Copies and pins survive restarts and updates.',
                      )
                    : tr(
                        'Oh My System удалит зашифрованный файл истории. Все записи, включая закреплённые, останутся в памяти до выхода из приложения.',
                        'Oh My System will delete the encrypted history file. All entries including pins stay in memory until you quit.',
                      ),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 13, height: 1.45),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  button(
                    tr('Отмена', 'Cancel'),
                    h.busy ? null : () => setState(() => confirmation = null),
                  ),
                  const SizedBox(width: 10),
                  button(
                    turnOn
                        ? tr('Сохранять', 'Save')
                        : tr('Удалить с диска', 'Delete from disk'),
                    h.busy
                        ? null
                        : () async {
                            await h.setPersistent(turnOn);
                            if (mounted) setState(() => confirmation = null);
                          },
                    primary: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.delete_outline_rounded, color: c.accent, size: 32),
          const SizedBox(height: 11),
          label(
            action == _Action.disable
                ? tr('Выключить историю?', 'Disable history?')
                : tr('Очистить историю?', 'Clear history?'),
            color: c.text,
            bold: true,
            size: 18,
          ),
          const SizedBox(height: 9),
          label(
            action == _Action.clear
                ? tr(
                    'Закреплённые записи останутся.',
                    'Pinned items will stay.',
                  )
                : tr(
                    'Все записи, включая закреплённые, будут удалены.',
                    'All entries including pins will be deleted.',
                  ),
            lines: 2,
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              button(
                tr('Отмена', 'Cancel'),
                () => setState(() => confirmation = null),
              ),
              const SizedBox(width: 10),
              button(
                action == _Action.disable
                    ? tr('Выключить', 'Disable')
                    : tr('Очистить', 'Clear'),
                () async {
                  if (action == _Action.disable) {
                    await h.setEnabled(false);
                  } else {
                    h.clear(includePinned: action == _Action.all);
                  }
                  if (mounted) {
                    query.clear();
                    pinned = false;
                    dictations = false;
                    kind = null;
                    reset();
                  }
                },
                primary: true,
              ),
            ],
          ),
          if (action == _Action.clear && h.items.any((e) => e.pinned))
            TextButton(
              onPressed: () => setState(() => confirmation = _Action.all),
              child: label(
                tr('Включая закреплённые…', 'Include pinned items…'),
                color: c.accent,
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: h,
    builder: (_, _) {
      if (!widget.active) return const SizedBox.shrink();
      if (!h.enabled) return intro();
      if (confirmation != null) return confirm();
      final items = entries;
      final chosen =
          items.where((e) => e.id == selected).firstOrNull ?? items.firstOrNull;
      final showList = !zoom || chosen == null;
      final status =
          h.message ??
          (h.paused
              ? tr('Запись на паузе', 'Recording paused')
              : target.isEmpty
              ? tr(
                  '${items.length} записей',
                  '${items.length} items',
                  'Записи · ${items.length}',
                )
              : tr(
                  'Вставка в $target',
                  'Paste into $target',
                  'Вставити в $target',
                ));
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
              searchFocus.requestFocus(),
          const SingleActivator(LogicalKeyboardKey.arrowDown): () => move(1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () => move(-1),
          if (zoom)
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                setState(() => zoom = false),
          if (chosen != null) ...{
            const SingleActivator(LogicalKeyboardKey.enter): () =>
                paste(chosen),
            const SingleActivator(
              LogicalKeyboardKey.enter,
              control: true,
            ): () =>
                h.copy(chosen),
            const SingleActivator(LogicalKeyboardKey.keyP, control: true): () =>
                h.togglePin(chosen),
          },
        },
        child: Focus(
          onKeyEvent: (_, event) {
            if (event is KeyUpEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                event.logicalKey == LogicalKeyboardKey.arrowUp) {
              move(event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Column(
            children: [
              SizedBox(
                height: 38,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: query,
                        focusNode: searchFocus,
                        style: TextStyle(fontSize: 14, color: c.text),
                        cursorColor: c.accent,
                        onChanged: (_) => reset(),
                        onSubmitted: (_) {
                          if (chosen != null) paste(chosen);
                        },
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: c.panel,
                          hintText: tr('Поиск в буфере', 'Search clipboard'),
                          hintStyle: TextStyle(color: c.muted, fontSize: 13),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: c.muted,
                            size: 18,
                          ),
                          prefixIconConstraints: const BoxConstraints(
                            minWidth: 36,
                          ),
                          suffixIcon: query.text.isEmpty
                              ? null
                              : icon(
                                  tr('Очистить поиск', 'Clear search'),
                                  Icons.close_rounded,
                                  () {
                                    query.clear();
                                    reset();
                                  },
                                ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(13),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (h.store != null) ...[
                      storageSwitch(),
                      const SizedBox(width: 4),
                    ],
                    icon(
                      tr('Только диктовки', 'Dictations only'),
                      Icons.graphic_eq_rounded,
                      () {
                        dictations = !dictations;
                        kind = null;
                        reset();
                      },
                      on: dictations,
                    ),
                    icon(
                      tr('Только закреплённые', 'Pinned only'),
                      pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                      () {
                        pinned = !pinned;
                        reset();
                      },
                      on: pinned,
                    ),
                    icon(
                      h.paused
                          ? tr('Продолжить запись', 'Resume recording')
                          : tr('Пауза записи', 'Pause recording'),
                      h.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                      () => h.setPaused(!h.paused),
                      on: h.paused,
                    ),
                    icon(
                      tr('Очистить историю', 'Clear history'),
                      Icons.delete_sweep_outlined,
                      h.items.isEmpty
                          ? null
                          : () => setState(() => confirmation = _Action.clear),
                    ),
                    icon(
                      tr('Выключить историю', 'Disable history'),
                      Icons.power_settings_new_rounded,
                      () => setState(() => confirmation = _Action.disable),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 7),
              SizedBox(
                height: 30,
                child: Row(
                  children: [
                    filter(null),
                    for (final k in _types.keys) filter(k),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              Expanded(
                child: chosen == null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              h.paused
                                  ? Icons.pause_circle_outline_rounded
                                  : Icons.content_paste_search_rounded,
                              color: c.accent,
                              size: 32,
                            ),
                            const SizedBox(height: 10),
                            label(
                              h.items.isNotEmpty
                                  ? tr('Ничего не найдено', 'Nothing found')
                                  : h.paused
                                  ? tr(
                                      'Запись приостановлена',
                                      'Recording paused',
                                    )
                                  : tr(
                                      'Скопируйте что-нибудь',
                                      'Copy something',
                                    ),
                              size: 16,
                              color: c.text,
                              bold: true,
                            ),
                            const SizedBox(height: 5),
                            label(
                              h.items.isNotEmpty
                                  ? tr(
                                      'Измените запрос или фильтры',
                                      'Try another query or filter',
                                    )
                                  : h.paused
                                  ? tr(
                                      'Для новых копий возобновите запись',
                                      'Resume recording to capture new copies',
                                    )
                                  : h.persistent
                                  ? tr(
                                      'История сохранится после перезапуска',
                                      'History survives restarts',
                                    )
                                  : tr(
                                      'Новые копии появятся здесь до выхода из Oh My System',
                                      'New copies stay here until you exit Oh My System',
                                    ),
                            ),
                          ],
                        ),
                      )
                    : LayoutBuilder(
                        builder: (_, bounds) => Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showList) ...[
                              SizedBox(
                                width: (bounds.maxWidth * .39).clamp(
                                  190.0,
                                  300.0,
                                ),
                                child: ListView.builder(
                                  controller: list,
                                  itemExtent: 54,
                                  itemCount: items.length,
                                  itemBuilder: (_, i) =>
                                      tile(items[i], items[i].id == chosen.id),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(child: detail(chosen)),
                          ],
                        ),
                      ),
              ),
              const SizedBox(height: 9),
              SizedBox(
                height: 39,
                child: Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: status,
                        child: label(
                          status,
                          size: 11.5,
                          lines: 2,
                          color: h.paused ? c.accent : c.muted,
                        ),
                      ),
                    ),
                    if (h.canUndo)
                      icon(
                        tr('Вернуть запись', 'Restore entry'),
                        Icons.undo_rounded,
                        h.undo,
                      ),
                    if (chosen != null) ...[
                      const SizedBox(width: 5),
                      Tooltip(
                        message: tr(
                          'Копировать · Ctrl+Enter',
                          'Copy · Ctrl+Enter',
                        ),
                        child: button(
                          tr('Копировать', 'Copy'),
                          h.busy ? null : () => h.copy(chosen),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Tooltip(
                        message: tr('Вставить · Enter', 'Paste · Enter'),
                        child: button(
                          tr('Вставить', 'Paste'),
                          h.busy ? null : () => paste(chosen),
                          primary: true,
                          glyph: Icons.keyboard_return_rounded,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
