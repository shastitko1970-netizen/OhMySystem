import 'optical.dart';
import 'l10n.dart';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'preferences.dart';

Map<String, ({String name, IslandColors colors})> get _themes => {
  'mint': (name: tr('Мята', 'Mint'), colors: IslandColors()),
  'sky': (
    name: tr('Океан', 'Ocean'),
    colors: IslandColors(
      background: Color(0xff091625),
      panel: Color(0xff142c43),
      accent: Color(0xff95ceff),
      text: Color(0xfff1f8ff),
      muted: Color(0xffabc6dd),
    ),
  ),
  'lilac': (
    name: tr('Сирень', 'Lilac'),
    colors: IslandColors(
      background: Color(0xff171324),
      panel: Color(0xff2a223e),
      accent: Color(0xffc7adff),
      text: Color(0xfffaf6ff),
      muted: Color(0xffbcb0d7),
    ),
  ),
  'rose': (
    name: tr('Роза', 'Rose'),
    colors: IslandColors(
      background: Color(0xff20111b),
      panel: Color(0xff3a2031),
      accent: Color(0xffffa9ca),
      text: Color(0xfffff2f6),
      muted: Color(0xffd4adbf),
    ),
  ),
  'peach': (
    name: tr('Закат', 'Sunset'),
    colors: IslandColors(
      background: Color(0xff24160f),
      panel: Color(0xff3a281e),
      accent: Color(0xffffb18f),
      text: Color(0xfffff3eb),
      muted: Color(0xffcfb7a8),
    ),
  ),
  'paper': (
    name: tr('Бумага', 'Paper'),
    colors: IslandColors(
      background: Color(0xfff7f5ef),
      panel: Color(0xffe7e5df),
      accent: Color(0xff00664e),
      text: Color(0xff1c2521),
      muted: Color(0xff505c57),
    ),
  ),
};

enum _Role {
  background('Фон', 'Background'),
  panel('Карточка', 'Card'),
  accent('Акцент', 'Accent'),
  text('Текст', 'Text'),
  muted('Вторичный', 'Secondary');

  const _Role(this.ru, this.en);
  final String ru, en;
  String get label => tr(ru, en);

  Color read(IslandColors c) => switch (this) {
    background => c.background,
    panel => c.panel,
    accent => c.accent,
    text => c.text,
    muted => c.muted,
  };
  IslandColors update(IslandColors c, Color value) => switch (this) {
    background => c.copyWith(background: value),
    panel => c.copyWith(panel: value),
    accent => c.copyWith(accent: value),
    text => c.copyWith(text: value),
    muted => c.copyWith(muted: value),
  };
}

String _hex(Color c) =>
    '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';
double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

class Appearance extends StatefulWidget {
  const Appearance({
    super.key,
    required this.preferences,
    required this.change,
    required this.preview,
    required this.onClose,
  });
  final IslandPreferences preferences;
  final ValueChanged<IslandPreferences> change;
  final VoidCallback preview, onClose;

  @override
  State<Appearance> createState() => _AppearanceState();
}

class _AppearanceState extends State<Appearance> {
  // Controls stay readable even if the user experiments with a very low-contrast theme.
  static const _ink = Color(0xfff6f6fa),
      _hint = Color(0xffb8b9c6),
      _surface = Color(0xff24252e),
      _mint = Color(0xffa7efcd);
  _Role role = _Role.accent;
  IslandColors? draft;
  IslandColors get colors => draft ?? widget.preferences.colors;
  late final hex = TextEditingController(text: _hex(role.read(colors)));
  final focus = FocusNode();
  bool get invalid => !RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(hex.text.trim());

  @override
  void didUpdateWidget(Appearance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (draft == null &&
        !focus.hasFocus &&
        role.read(oldWidget.preferences.colors) != role.read(colors)) {
      hex.text = _hex(role.read(colors));
    }
  }

  @override
  void dispose() {
    hex.dispose();
    focus.dispose();
    super.dispose();
  }

  void _select(_Role next) {
    focus.unfocus();
    setState(() {
      draft = null;
      role = next;
      hex.text = _hex(role.read(colors));
    });
  }

  void _apply(IslandPreferences prefs) {
    focus.unfocus();
    setState(() {
      draft = null;
      hex.text = _hex(role.read(prefs.colors));
    });
    widget.change(prefs);
  }

  void _type(String input) {
    setState(() {});
    if (invalid) return;
    final rgb = int.parse(input.trim().replaceFirst('#', ''), radix: 16);
    widget.change(
      widget.preferences.copyWith(
        colors: role.update(colors, Color(0xff000000 | rgb)),
      ),
    );
  }

  void _slide(int shift, double component, {required bool commit}) {
    final next =
        (role.read(colors).toARGB32() & ~(255 << shift)) |
        (component.round() << shift);
    final palette = role.update(colors, Color(next));
    if (commit) {
      _apply(widget.preferences.copyWith(colors: palette));
    } else {
      setState(() {
        draft = palette;
        hex.text = _hex(Color(next));
      });
    }
  }

  Widget _label(
    String value, {
    double size = 13,
    Color color = _ink,
    bool bold = false,
  }) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      value,
      maxLines: 1,
      style: TextStyle(
        fontSize: size,
        height: 1.2,
        color: color,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
      ),
    ),
  );

  Widget _choice({
    required Widget child,
    required bool chosen,
    required VoidCallback action,
  }) => Expanded(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        selected: chosen,
        button: true,
        child: Material(
          color: chosen ? const Color(0xff263933) : _surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
            side: BorderSide(
              color: chosen
                  ? _mint.withValues(alpha: 0.77)
                  : Colors.transparent,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: action,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _sample() {
    final c = colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: c.background,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          Icon(Icons.blur_on_rounded, color: c.accent, size: 27),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _label(
                'Oh My System',
                size: 16,
                bold: true,
                color: c.text,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 9,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: c.panel,
                borderRadius: BorderRadius.circular(13),
              ),
              child: Row(
                children: [
                  Icon(Icons.terminal_rounded, color: c.accent, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: _label(
                            tr(
                              '${widget.preferences.agent.label} работает',
                              '${widget.preferences.agent.label} is working',
                              '${widget.preferences.agent.label} працює',
                            ),
                            color: c.text,
                            bold: true,
                            size: 14,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Flexible(
                          child: _label(
                            tr('Проверяю изменения', 'Reviewing changes'),
                            color: c.muted,
                            size: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 48,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _label('01:24', color: c.accent, bold: true),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _presets() => Row(
    children: [
      for (final entry in _themes.entries)
        _choice(
          chosen: _Role.values.every(
            (r) => r.read(colors) == r.read(entry.value.colors),
          ),
          action: () => _apply(
            widget.preferences.copyWith(
              accent: entry.key,
              colors: entry.value.colors,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 46,
                height: 13,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final c in [
                        entry.value.colors.background,
                        entry.value.colors.panel,
                        entry.value.colors.accent,
                        entry.value.colors.text,
                      ])
                        Expanded(child: ColoredBox(color: c)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              _label(entry.value.name, size: 12),
            ],
          ),
        ),
    ],
  );

  Widget _roles() => Row(
    children: [
      for (final r in _Role.values)
        _choice(
          chosen: role == r,
          action: () => _select(r),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 13,
                  height: 13,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: r.read(colors),
                    border: Border.all(color: Colors.white38),
                  ),
                ),
                const SizedBox(width: 5),
                _label(r.label, size: 12, color: role == r ? _mint : _ink),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _channel(String name, int shift) {
    final base = role.read(colors).toARGB32();
    final value = (base >> shift) & 255;
    final start = base & ~(255 << shift);
    return Expanded(
      child: Row(
        children: [
          SizedBox(
            width: 16,
            child: _label(name, color: _hint, size: 12, bold: true),
          ),
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Container(
                    height: 6,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.white12),
                      gradient: LinearGradient(
                        colors: [Color(start), Color(start | (255 << shift))],
                      ),
                    ),
                  ),
                ),
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 10,
                    ),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                      elevation: 3,
                    ),
                    activeTrackColor: Colors.transparent,
                    inactiveTrackColor: Colors.transparent,
                    thumbColor: Colors.white,
                    overlayColor: Colors.white12,
                  ),
                  child: Slider(
                    value: value.toDouble(),
                    max: 255,
                    semanticFormatterCallback: (v) => '$name ${v.round()}',
                    onChanged: (v) => _slide(shift, v, commit: false),
                    onChangeEnd: (v) => _slide(shift, v, commit: true),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 28, child: _label('$value', size: 12)),
        ],
      ),
    );
  }

  Widget _editor() => Row(
    children: [
      SizedBox(
        width: 130,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: role.read(colors),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: Colors.white30),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _label(
                      invalid
                          ? tr('Нужно 6 цифр HEX', 'Enter 6 HEX digits')
                          : 'HEX',
                      color: invalid ? const Color(0xffffb38f) : _hint,
                      size: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            SizedBox(
              height: 38,
              child: TextField(
                controller: hex,
                focusNode: focus,
                onTap: () => hex.selection = TextSelection(
                  baseOffset: 0,
                  extentOffset: hex.text.length,
                ),
                onChanged: _type,
                onSubmitted: (_) {
                  if (!invalid) _select(role);
                },
                style: const TextStyle(
                  fontFamily: 'Consolas',
                  fontSize: 15,
                  color: _ink,
                ),
                cursorColor: _mint,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: _surface,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(
                      color: invalid ? const Color(0xffffb38f) : _mint,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 20),
      Expanded(
        child: Column(
          children: [_channel('R', 16), _channel('G', 8), _channel('B', 0)],
        ),
      ),
    ],
  );

  Widget _contrastNote() {
    final c = colors;
    final checks = <({double ratio, _Role role})>[
      for (final role in [_Role.text, _Role.muted, _Role.accent])
        for (final bg in [c.background, c.panel])
          (ratio: _contrast(role.read(c), bg), role: role),
    ]..sort((a, b) => a.ratio.compareTo(b.ratio));
    final worst = checks.first;
    final low = worst.ratio < 4.5;
    final color = low ? const Color(0xffffbd89) : _hint;
    return Row(
      children: [
        Icon(
          low
              ? Icons.warning_amber_rounded
              : Icons.check_circle_outline_rounded,
          size: 15,
          color: color,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: _label(
            '${low ? tr('Низкий контраст', 'Low contrast', 'Низький контраст') : tr('Минимальный контраст', 'Minimum contrast')} · ${worst.role.label}  ${worst.ratio.toStringAsFixed(1)}:1',
            size: 12,
            color: color,
          ),
        ),
        if (low) ...[
          const SizedBox(width: 8),
          InkWell(
            onTap: () => _select(worst.role),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: _label(tr('Изменить', 'Edit'), size: 12, color: _mint),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.15,
    child: OpticalSurface(const IslandColors(background:Color(0xff15161c)),
      borderRadius: BorderRadius.circular(23),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            SizedBox(
              height: 34,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _label(
                        tr('Оформление', 'Appearance'),
                        size: 18,
                        bold: true,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () =>
                        _apply(widget.preferences.copyWith(resetColors: true)),
                    child: _label(
                      tr('Сбросить цвета', 'Reset colors'),
                      color: _hint,
                      size: 12,
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Закрыть оформление', 'Close appearance'),
                    onPressed: widget.onClose,
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      Icons.close_rounded,
                      color: _ink,
                      size: 20,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: 76, child: _sample()),
            SizedBox(height: 49, child: _presets()),
            SizedBox(height: 35, child: _roles()),
            SizedBox(height: 92, child: _editor()),
            SizedBox(height: 27, child: _contrastNote()),
            const Divider(height: 1, color: Colors.white12),
            SizedBox(
              height: 32,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _label(
                        tr('Свернуть в каплю через', 'Shrink to a drop after'),
                        size: 14,
                        bold: true,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: widget.preview,
                    icon: const Icon(
                      Icons.water_drop_rounded,
                      size: 16,
                      color: _mint,
                    ),
                    label: _label(tr('Показать', 'Preview'), color: _mint),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 34,
              child: Row(
                children: [
                  for (final e in {
                    15: tr('15 с', '15 s'),
                    60: tr('1 мин', '1 min'),
                    180: tr('3 мин', '3 min'),
                    0: tr('Никогда', 'Never'),
                  }.entries)
                    _choice(
                      chosen: widget.preferences.idleSeconds == e.key,
                      action: () => widget.change(
                        widget.preferences.copyWith(idleSeconds: e.key),
                      ),
                      child: _label(
                        e.value,
                        color: widget.preferences.idleSeconds == e.key
                            ? _mint
                            : _ink,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
