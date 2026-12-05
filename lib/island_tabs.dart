import 'l10n.dart';

import 'package:material_ui/material_ui.dart';

import 'preferences.dart';

class IslandTabs extends StatelessWidget {
  const IslandTabs({
    super.key,
    required this.selected,
    this.agentName = 'Codex',
    required this.onSelect,
    required this.colors,
    required this.busy,
    required this.unread,
  }) : assert(selected >= 0 && selected < 3);

  final int selected;
  final String agentName;
  final ValueChanged<int> onSelect;
  final IslandColors colors;
  final bool busy;
  final bool unread;

  static const _bounds = [
    Rect.fromLTWH(1, 1, 68, 34),
    Rect.fromLTWH(71, 1, 76, 34),
    Rect.fromLTWH(149, 1, 38, 34),
  ];

  String? get _status => switch ((busy, unread)) {
    (true, true) => tr(
      'В работе, есть новый ответ',
      'Working, new reply available',
    ),
    (true, false) => tr('В работе', 'Working'),
    (false, true) => tr('Новый ответ', 'New reply'),
    _ => null,
  };

  Widget _indicator() => Positioned(
    top: 6,
    right: 5,
    child: Container(
      width: 8,
      height: 8,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: busy ? null : colors.accent,
        border: busy ? Border.all(color: colors.accent, width: 1.5) : null,
      ),
      child: busy && unread
          ? DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.accent,
              ),
              child: const SizedBox.square(dimension: 3),
            )
          : null,
    ),
  );

  Widget _tab(int index, bool reduceMotion) {
    final bounds = _bounds[index];
    final active = index == selected;
    final label = [
      tr('Фокус', 'Focus'),
      agentName,
      tr('Музыка', 'Music'),
    ][index];
    final color = active
        ? (index == 2 ? colors.accent : colors.text)
        : colors.muted;
    void select() => onSelect(index);

    Widget content(Color tone) => index == 2
        ? Icon(Icons.music_note_rounded, size: 20, color: tone)
        : Padding(
            padding: EdgeInsets.symmetric(horizontal: index == 1 ? 13 : 8),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 14,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: tone,
                ),
              ),
            ),
          );
    return Positioned(
      left: bounds.left - 1,
      width: bounds.width + 2,
      top: 0,
      bottom: 0,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        value: index == 1 ? _status : null,
        onTap: select,
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: select,
            hoverColor: colors.text.withValues(alpha: 0.06),
            splashColor: colors.accent.withValues(alpha: 0.13),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (reduceMotion)
                  content(color)
                else
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: color),
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOut,
                    builder: (_, tone, _) => content(tone ?? color),
                  ),
                if (index == 1 && (busy || unread)) _indicator(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final target = _bounds[selected];
    final pill = DecoratedBox(
      key: const ValueKey('island-tab-highlight'),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          colors.accent.withValues(alpha: 0.09),
          colors.panel,
        ),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: colors.accent.withValues(alpha: 0.1)),
      ),
    );
    return SizedBox(
      width: 188,
      height: 36,
      child: Stack(
        children: [
          if (reduceMotion)
            Positioned.fromRect(rect: target, child: pill)
          else
            AnimatedPositioned.fromRect(
              rect: target,
              duration: const Duration(milliseconds: 260),
              curve: const Cubic(0.22, 0.78, 0.22, 1),
              child: pill,
            ),
          for (var i = 0; i < 3; i++) _tab(i, reduceMotion),
        ],
      ),
    );
  }
}
