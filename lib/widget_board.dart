import 'l10n.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'desktop.dart';
import 'notebook.dart';
import 'island_storage.dart';
import 'preferences.dart';
import 'widget_layout.dart';
import 'widget_tiles.dart';

class WidgetBoard extends StatefulWidget {
  const WidgetBoard({
    super.key,
    required this.colors,
    required this.tiles,
    this.pins = const [],
    this.pin,
    required this.data,
    required this.change,
    required this.active,
  });
  final IslandColors colors;
  final List<TileSpec> tiles;
  final List<TileKind> pins;
  final ValueChanged<TileKind>? pin;
  final ValueChanged<List<TileSpec>> change;
  final TileData data;
  final bool active;
  @override
  State<WidgetBoard> createState() => _BoardState();
}

class _BoardState extends State<WidgetBoard> {
  IslandColors get c => widget.colors;
  List<TileSpec> get tiles => widget.tiles;
  bool editing = false, gallery = false;
  TileKind? selection;
  String note = '', error = '';
  List<TileSpec>? undo;
  int revision = 0;
  @override
  void initState() {
    super.initState();
    IslandStorage.instance.addListener(loadNotes);
    loadNotes();
  }

  @override
  void dispose() {
    IslandStorage.instance.removeListener(loadNotes);
    super.dispose();
  }

  @override
  void didUpdateWidget(WidgetBoard old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active ||
        !old.tiles.any((e) => e.kind == TileKind.notes) &&
            tiles.any((e) => e.kind == TileKind.notes))
      loadNotes();
  }

  Future<void> loadNotes() async {
    if (!widget.active || !tiles.any((e) => e.kind == TileKind.notes)) return;
    final id = ++revision;
    try {
      final notes = await const NotebookStore().load();
      final latest =
          notes.where((e) => e.pinned).firstOrNull ?? notes.firstOrNull;
      if (mounted && revision == id)
        setState(() => note = latest?.heading ?? '');
    } catch (_) {
      if (mounted) setState(() => note = tr('Открыть заметки', 'Open notes'));
    }
  }

  void change(List<TileSpec> list) {
    setState(() {
      undo = tiles;
      error = '';
    });
    widget.change(List.unmodifiable(list));
  }

  void patch(TileSpec next) =>
      change([for (final t in tiles) t.kind == next.kind ? next : t]);
  void leave() {
    setState(() {
      gallery = false;
      selection = null;
      error = '';
    });
  }

  void remove(TileKind k) {
    change(tiles.where((t) => t.kind != k).toList());
    leave();
  }

  Widget text(String value, {double size = 13, Color? color}) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: color ?? c.text,
      fontSize: size,
      fontWeight: FontWeight.w600,
    ),
  );
  Widget tool(
    String title,
    IconData glyph,
    VoidCallback? tap, {
    bool active = false,
    bool label = false,
  }) {
    return Tooltip(
      message: title,
      child: Opacity(
        opacity: tap == null ? .42 : 1,
        child: Material(
          color: active ? c.accent.withValues(alpha: .15) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: tap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: label ? 11 : 7,
                vertical: 6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(glyph, size: 17, color: active ? c.accent : c.muted),
                  if (label) ...[
                    const SizedBox(width: 6),
                    text(title, size: 12, color: active ? c.accent : c.text),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String name(TileKind k) =>
      k == TileKind.codex ? widget.data.agentName : tileLabels[k]!.$1;
  Widget bar(bool roomy) {
    final detail = selection != null || gallery;
    return Row(
      children: [
        if (detail) tool(tr('Назад', 'Back'), Icons.arrow_back_rounded, leave),
        Expanded(
          child: text(
            selection != null
                ? name(selection!)
                : gallery
                ? tr('Все виджеты', 'All widgets')
                : editing
                ? (roomy
                      ? tr(
                          'Перетащите плитку или нажмите для настройки',
                          'Drag to reorder or click to customize',
                        )
                      : tr('Порядок и стиль', 'Layout and style'))
                : tr('Мой остров', 'My island'),
            size: roomy ? 15 : 13,
          ),
        ),
        if (!detail) ...[
          if (editing) ...[
            tool(
              tr('Отменить изменение', 'Undo change'),
              Icons.undo_rounded,
              undo == null
                  ? null
                  : () {
                      final before = undo!;
                      setState(() => undo = null);
                      widget.change(before);
                    },
            ),
            tool(
              tr('Вернуть исходный набор', 'Restore defaults'),
              Icons.restart_alt_rounded,
              () => change(defaultTiles),
            ),
          ],
          tool(tr('Добавить', 'Add'), Icons.add_rounded, () {
            setState(() => gallery = true);
          }, label: roomy),
          const SizedBox(width: 5),
          tool(
            editing ? tr('Готово', 'Done') : tr('Настроить', 'Customize'),
            editing ? Icons.check_rounded : Icons.tune_rounded,
            () => setState(() => editing = !editing),
            active: true,
            label: true,
          ),
        ] else if (selection != null) ...[
          if (widget.pin != null)
            tool(
              widget.pins.contains(selection)
                  ? tr('Открепить', 'Unpin')
                  : widget.pins.length >= 3
                  ? tr(
                      'Уже закреплено три виджета',
                      'Three widgets already pinned',
                    )
                  : tr('В таблетку', 'Pin to pill'),
              widget.pins.contains(selection)
                  ? Icons.push_pin_rounded
                  : Icons.push_pin_outlined,
              widget.pins.length >= 3 && !widget.pins.contains(selection)
                  ? null
                  : () => widget.pin!(selection!),
              active: widget.pins.contains(selection),
              label: roomy && widget.pins.length < 3,
            ),
          tool(
            tr('Убрать', 'Remove'),
            Icons.remove_circle_outline_rounded,
            () => remove(selection!),
            label: true,
          ),
          tool(
            tr('Готово', 'Done'),
            Icons.check_rounded,
            leave,
            label: true,
            active: true,
          ),
        ],
      ],
    );
  }

  Widget card(TileSpec t, bool edit) {
    final tile = LiveTile(
      spec: t,
      active: widget.active,
      data: widget.data,
      note: note,
      onTap: () {
        if (t.kind == TileKind.clock || t.kind == TileKind.calendar) {
          setState(() => selection = t.kind);
          return;
        }
        widget.data.open(t.kind);
      },
    );
    if (!edit) return tile;
    final title = tileLabels[t.kind]!;
    return DragTarget<TileKind>(
      onWillAcceptWithDetails: (d) => d.data != t.kind,
      onAcceptWithDetails: (d) => change(moveTile(tiles, d.data, t.kind)),
      builder: (_, over, _) {
        return Draggable<TileKind>(
          data: t.kind,
          feedback: Material(
            color: c.panel,
            borderRadius: BorderRadius.circular(18),
            elevation: 10,
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(title.$2, color: t.tint),
                  const SizedBox(width: 8),
                  text(name(t.kind)),
                ],
              ),
            ),
          ),
          childWhenDragging: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(19),
              color: c.panel,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(child: Opacity(opacity: .68, child: tile)),
              Material(
                color: over.isEmpty
                    ? Colors.transparent
                    : c.accent.withValues(alpha: .24),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(19),
                  side: BorderSide(
                    width: over.isEmpty ? 1 : 2,
                    color: over.isEmpty
                        ? c.muted.withValues(alpha: .38)
                        : c.accent,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(19),
                  onTap: () => setState(() => selection = t.kind),
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: c.background,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          size: 15,
                          color: c.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 5,
                left: 4,
                right: 4,
                child: Center(
                  child: Material(
                    color: c.background,
                    borderRadius: BorderRadius.circular(14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        tool(
                          tr('Сдвинуть назад', 'Move back'),
                          Icons.chevron_left_rounded,
                          tiles.first == t
                              ? null
                              : () => change(
                                  moveTile(
                                    tiles,
                                    t.kind,
                                    tiles[tiles.indexOf(t) - 1].kind,
                                  ),
                                ),
                        ),
                        tool(
                          tr('Настроить ', 'Customize ') + name(t.kind),
                          Icons.drag_indicator_rounded,
                          () => setState(() => selection = t.kind),
                        ),
                        tool(
                          tr('Сдвинуть вперёд', 'Move forward'),
                          Icons.chevron_right_rounded,
                          tiles.last == t
                              ? null
                              : () => change(
                                  moveTile(
                                    tiles,
                                    t.kind,
                                    tiles[tiles.indexOf(t) + 1].kind,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget grid(BoxConstraints b) {
    if (tiles.isEmpty)
      return Center(
        child: tool(
          tr('Выбрать виджеты', 'Choose widgets'),
          Icons.add_rounded,
          () => setState(() => gallery = true),
          active: true,
          label: true,
        ),
      );
    final cols = b.maxWidth >= 684
        ? 4
        : b.maxWidth >= 505
        ? 3
        : 2;
    final cells = tileCells(tiles, cols);
    final width = (b.maxWidth + 10) / cols;
    final height = math.max(168.0, (b.maxHeight + 10) / 2);
    final rows = cells.map((r) => r.bottom).reduce(math.max);
    return SingleChildScrollView(
      key: const PageStorageKey('tiles'),
      child: SizedBox(
        height: rows * height - 10,
        child: Stack(
          children: [
            for (int i = 0; i < tiles.length; i++)
              AnimatedPositioned(
                key: ValueKey(tiles[i].kind),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 270),
                curve: Curves.easeOutCubic,
                left: cells[i].left * width,
                top: cells[i].top * height,
                width: cells[i].width * width - 10,
                height: cells[i].height * height - 10,
                child: card(tiles[i], editing),
              ),
          ],
        ),
      ),
    );
  }

  Widget catalog(bool roomy) => GridView.count(
    crossAxisCount: roomy ? 4 : 2,
    mainAxisSpacing: 10,
    crossAxisSpacing: 10,
    mainAxisExtent: 135,
    children: [
      for (final k in TileKind.values)
        Builder(
          builder: (_) {
            final added = tiles.any((t) => t.kind == k);
            final entry = tileLabels[k]!;
            final original = tileDefaults[k]!;
            return Material(
              borderRadius: BorderRadius.circular(18),
              color: c.panel,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () {
                  if (!added) change([...tiles, original]);
                  setState(() {
                    gallery = false;
                    selection = k;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(entry.$2, color: original.tint, size: 26),
                          const Spacer(),
                          Icon(
                            added
                                ? Icons.check_circle_rounded
                                : Icons.add_circle_outline_rounded,
                            color: added ? c.accent : c.muted,
                            size: 19,
                          ),
                        ],
                      ),
                      const Spacer(),
                      text(name(k), size: 16),
                      const SizedBox(height: 5),
                      text(
                        added
                            ? tr('Настроить', 'Customize')
                            : tr('Добавить', 'Add'),
                        size: 12,
                        color: c.muted,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
    ],
  );
  Future<void> pick(TileSpec t) async {
    try {
      final path = await Desktop.channel.invokeMethod<String>(
        'pickWidgetPhoto',
      );
      if (path == null || !mounted || selection != t.kind) return;
      if (path.length > 1024 || await File(path).length() > 24 * 1024 * 1024)
        throw const FormatException();
      if (mounted && selection == t.kind)
        patch(t.copyWith(photo: path, fill: TileFill.photo));
    } catch (_) {
      if (mounted)
        setState(
          () => error = tr(
            'Выберите локальную картинку до 24 МБ',
            'Choose a local image up to 24 MB',
          ),
        );
    }
  }

  Widget palette(TileSpec t, bool accent) {
    final colors = accent
        ? [0x83e9cd, 0xffcc85, 0xf5a1be, 0xb9acff, 0x86c5ff, 0xffffff, 0x181922]
        : [
            0x151519,
            0x302238,
            0x152945,
            0x153b36,
            0x472c28,
            0xf4e9da,
            0xcce0fa,
          ];
    final current = accent ? t.accent : t.base;
    void set(int v) => patch(
      accent
          ? t.copyWith(accent: v)
          : t.copyWith(
              base: v,
              fill: t.fill == TileFill.photo ? TileFill.solid : t.fill,
            ),
    );
    return Row(
      children: [
        for (final color in colors)
          InkWell(
            onTap: () => set(color),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 23,
              height: 23,
              margin: const EdgeInsets.only(right: 5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color(color | 0xff000000),
                border: Border.all(
                  width: current == color ? 2 : 1,
                  color: current == color
                      ? c.accent
                      : c.muted.withValues(alpha: .36),
                ),
              ),
            ),
          ),
        const SizedBox(width: 5),
        SizedBox(
          width: 88,
          height: 33,
          child: TextFormField(
            key: ValueKey((accent, current)),
            initialValue: current
                .toRadixString(16)
                .padLeft(6, '0')
                .toUpperCase(),
            onFieldSubmitted: (s) {
              final v = int.tryParse(s.replaceFirst('#', ''), radix: 16);
              if (v != null && v >= 0 && v <= 0xffffff) set(v);
            },
            onChanged: (s) {
              final str = s.replaceFirst('#', '');
              if (str.length == 6) {
                final v = int.tryParse(str, radix: 16);
                if (v != null && v >= 0 && v <= 0xffffff) set(v);
              }
            },
            style: TextStyle(fontSize: 12, color: c.text),
            decoration: InputDecoration(
              prefixText: '#',
              prefixStyle: TextStyle(color: c.muted),
              filled: true,
              fillColor: c.panel,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 7,
              ),
              border: OutlineInputBorder(
                borderSide: BorderSide.none,
                borderRadius: BorderRadius.circular(9),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget properties(TileSpec t, bool roomy) {
    final preview = SizedBox(
      width: t.w == 1 ? 175 : 340,
      height: t.h == 1 ? 160 : 324,
      child: IgnorePointer(child: card(t, false)),
    );
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(top: 9, bottom: 5),
      child: text(title, color: c.muted, size: 12),
    );
    final settings = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading(tr('Размер', 'Size')),
        Wrap(
          children: [
            for (final s in TileSize.values)
              tool(
                ['1 × 1', '2 × 1', '2 × 2', '1 × 2'][s.index],
                [
                  Icons.crop_square_rounded,
                  Icons.crop_16_9_rounded,
                  Icons.grid_view_rounded,
                  Icons.crop_portrait_rounded,
                ][s.index],
                () => patch(t.copyWith(size: s)),
                active: t.size == s,
                label: true,
              ),
          ],
        ),
        heading(tr('Фон', 'Background')),
        Wrap(
          children: [
            for (final f in TileFill.values)
              if (f != TileFill.artwork || t.kind == TileKind.music)
                tool(
                  [
                    tr('Цвет', 'Solid'),
                    tr('Сияние', 'Glow'),
                    tr('Пейзаж', 'Landscape'),
                    tr('Фото', 'Photo'),
                    tr('Обложка', 'Album art'),
                  ][f.index],
                  [
                    Icons.circle_outlined,
                    Icons.gradient_rounded,
                    Icons.landscape_outlined,
                    Icons.image_outlined,
                    Icons.album_outlined,
                  ][f.index],
                  () => f == TileFill.photo
                      ? pick(t)
                      : patch(t.copyWith(fill: f)),
                  active: t.fill == f,
                  label: true,
                ),
          ],
        ),
        if (t.kind == TileKind.music) ...[
          const SizedBox(height: 6),
          tool(
            tr('Подзаголовок из плеера', 'Show media subtitle'),
            t.showSubtitle
                ? Icons.check_box_rounded
                : Icons.check_box_outline_blank_rounded,
            () => patch(t.copyWith(showSubtitle: !t.showSubtitle)),
            active: t.showSubtitle,
            label: true,
          ),
          Text(
            tr(
              'Если плеер передаёт подзаголовок, он появится под исполнителем.',
              'When the player provides a subtitle, it appears below the artist.',
            ),
            style: TextStyle(color: c.muted, fontSize: 11),
          ),
        ],
        if (error.isNotEmpty) text(error, size: 11, color: c.accent),
        heading(tr('Цвет фона', 'Background color')),
        palette(t, false),
        heading(tr('Акцент', 'Accent')),
        palette(t, true),
        if (t.photo.isNotEmpty)
          tool(
            tr('Убрать фото', 'Remove photo'),
            Icons.close_rounded,
            () => patch(t.copyWith(photo: '', fill: TileFill.glow)),
            label: true,
          ),
      ],
    );
    if (!roomy)
      return SingleChildScrollView(
        child: Column(children: [preview, settings]),
      );
    return Row(
      children: [
        Expanded(
          child: Center(
            child: FittedBox(fit: BoxFit.scaleDown, child: preview),
          ),
        ),
        const SizedBox(width: 18),
        SizedBox(width: 358, child: SingleChildScrollView(child: settings)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, b) {
      final roomy = b.maxWidth >= 670;
      final chosen = tiles.where((e) => e.kind == selection).firstOrNull;
      return Column(
        children: [
          SizedBox(height: 34, child: bar(roomy)),
          const SizedBox(height: 8),
          Expanded(
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              child: KeyedSubtree(
                key: ValueKey(
                  selection?.name ?? (gallery ? 'gallery' : 'grid'),
                ),
                child: chosen != null
                    ? properties(chosen, roomy)
                    : gallery
                    ? catalog(roomy)
                    : LayoutBuilder(builder: (_, s) => grid(s)),
              ),
            ),
          ),
        ],
      );
    },
  );
}
