import 'package:material_ui/material_ui.dart';

import 'preferences.dart';

/// Local highlights only. No desktop capture, blur pass or animation clock.
BoxDecoration optical(
  IslandColors c,
  double radius, {
  bool selected = false,
  bool shell = false,
  bool lens = false,
}) {
  final base = shell ? c.background : c.panel;
  final light = base.computeLuminance() > .45;
  final glint = light ? const Color(0xff455572) : const Color(0xffc4d7ff);
  Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
  final body = mix(
    base,
    c.accent,
    selected
        ? 0.15
        : shell
        ? 0.012
        : .023,
  );
  final rim = mix(glint, c.accent, selected ? 0.6 : .08);
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(
      color: rim.withValues(
        alpha: selected
            ? 0.34
            : lens
            ? 0.25
            : shell
            ? 0.19
            : .105,
      ),
      width: .85,
    ),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: shell ? const [0, .08, .54, .94, 1] : const [0, .12, .55, .82, 1],
      colors: [
        mix(
          body,
          glint,
          lens
              ? 0.21
              : shell
              ? 0.085
              : .094,
        ),
        mix(
          body,
          glint,
          lens
              ? 0.115
              : shell
              ? 0.037
              : .038,
        ),
        body,
        mix(body, c.background, shell ? 0 : .18),
        mix(
          body,
          light ? glint : const Color(0xffa499ca),
          lens
              ? 0.105
              : shell
              ? 0.035
              : .058,
        ),
      ],
    ),
  );
}

/// Ink keeps hover, focus, splash and pointer hit areas on the same material.
class OpticalSurface extends StatelessWidget {
  const OpticalSurface(
    this.colors, {
    required this.child,
    this.radius = 20,
    this.shell = true,
    this.selected = false,
    this.textStyle,
    this.clipBehavior = Clip.none,
    this.borderRadius,
    this.shape,
    super.key,
  });
  final IslandColors colors;
  final Widget child;
  final double radius;
  final bool shell, selected;
  final TextStyle? textStyle;
  final Clip clipBehavior;
  final BorderRadius? borderRadius;
  final ShapeBorder? shape;
  @override
  Widget build(BuildContext context) {
    final r = borderRadius?.topLeft.x ?? radius;
    return Material(
      color: colors.background,
      textStyle: textStyle,
      shape:
          shape ??
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(r)),
      clipBehavior: clipBehavior,
      child: Ink(
        decoration: optical(colors, r, shell: shell, selected: selected),
        child: child,
      ),
    );
  }
}

/// One curved fill represents the whole level, including its end stops.
class LevelGlass extends StatelessWidget {
  const LevelGlass(this.level, this.tint, this.duration, {super.key});
  final int level;
  final Color tint;
  final Duration duration;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: duration,
    curve: Curves.easeOutCubic,
    tween: Tween(end: level / 100),
    builder: (_, v, _) => CustomPaint(painter: _Level(v, tint)),
  );
}

class _Level extends CustomPainter {
  const _Level(this.value, this.tint);
  final double value;
  final Color tint;
  @override
  void paint(Canvas canvas, Size size) {
    if (value <= 0 || size.isEmpty) return;
    final h = size.height;
    final wave = 8 * (4 * value * (1 - value));
    final x = size.width * value;
    final path = Path()
      ..lineTo(x, 0)
      ..cubicTo(x + wave, h * .28, x + wave, h * .72, x, h)
      ..lineTo(0, h)
      ..close();
    final ink = Color.lerp(const Color(0xff07102b), tint, .47)!;
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(ink, tint, .33)!,
            ink,
            Color.lerp(ink, Colors.black, .22)!,
          ],
        ).createShader(Offset.zero & size),
    );
    if (value < 1)
      canvas.drawPath(
        Path()
          ..moveTo(x, 0)
          ..cubicTo(x + wave, h * .28, x + wave, h * .72, x, h),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = tint.withValues(alpha: .82),
      );
  }

  @override
  bool shouldRepaint(_Level old) => old.value != value || old.tint != tint;
}
