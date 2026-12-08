part of 'mascot.dart';

class _Face extends CustomPainter {
  _Face(this.state, Listenable repaint) : super(repaint: repaint);
  final _IslandMascotState state;
  static const porcelain = RadialGradient(
    center: Alignment(-.26, -.44),
    radius: .8,
    colors: [Color(0xfffffefb), Color(0xfffff5e5), Color(0xffd9bfae)],
    stops: [0, .68, 1],
  );
  static const ink = Color(0xff29212b);
  static const rim = Color(0xc4302122);

  Paint _stroke(Color color, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = color
    ..strokeWidth = width;

  @override
  void paint(Canvas c, Size size) {
    final w = state.widget;
    final pose = state._sample();
    final t = state._motion.value;
    final scale = math.min(size.width / 48, size.height / 40);
    c.save();
    c.translate((size.width - 48 * scale) / 2, (size.height - 40 * scale) / 2);
    c.scale(scale);
    c.clipRect(const Rect.fromLTWH(0, 0, 48, 40));
    final gaze = state._look.evaluate(state._eyes);
    final look =
        gaze *
            (1 - pose.spin) *
            (1 - pose.joy) *
            (1 - pose.sleep) *
            (1 - pose.look.distance.clamp(0.0, 1.0)) +
        pose.look;
    final gx = look.dx.clamp(-1.0, 1.0), gy = look.dy.clamp(-1.0, 1.0);
    final center = pose.center + Offset(gx * 1.35, w.excited ? -.6 : 0);
    final head = Rect.fromCenter(center: Offset.zero, width: 32, height: 32);
    c.save();
    c.clipRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(0, -4, 48, 36.5),
        const Radius.circular(13),
      ),
      doAntiAlias: true,
    );
    c.translate(center.dx, math.max(16 * (1 - pose.squish), center.dy));
    c.rotate(pose.angle + gx * .045);
    c.scale(1 + pose.squish, 1 - pose.squish);
    c.drawOval(head, Paint()..shader = porcelain.createShader(head));
    c.translate(gx * 3.25, gy * 2.2);
    final blush = Paint()
      ..color = Color.lerp(
        w.excited ? const Color(0xffffb69f) : const Color(0xffffc9b2),
        const Color(0xffff847c),
        pose.blush,
      )!;
    final blink = math
        .pow(math.sin(math.pi * state._blink.value), 2)
        .toDouble();
    for (final side in [-1.0, 1.0]) {
      c.drawOval(
        Rect.fromCenter(
          center: Offset(8.7 * side, 4),
          width: 4.5 + pose.blush,
          height: 2.6 + .5 * pose.blush,
        ),
        blush,
      );
      c.save();
      c.translate(side * 5.1, 0);
      final happy = math.max(pose.joy, math.max(0.0, pose.wink * side));
      if (pose.spin > .25) {
        final path = Path()..moveTo(0, 0);
        for (var i = 1; i <= 32; i++) {
          final a = i * .31 + t * math.pi * 5;
          path.lineTo(.097 * i * math.cos(a), .103 * i * math.sin(a));
        }
        c.drawPath(path, _stroke(ink, 1.28));
      } else if (happy > .52 || pose.sleep > .76) {
        final curve = pose.sleep > .76 ? 2.3 : -3.3;
        c.drawPath(
          Path()
            ..moveTo(-2.25, .5)
            ..quadraticBezierTo(0, curve, 2.25, .5),
          _stroke(ink, 1.85),
        );
      } else {
        final height =
            ((w.fresh
                    ? 8.6
                    : w.working
                    ? 6.3
                    : 7.8) +
                1.75 * pose.wide) *
            (1 - .87 * blink) *
            (1 - .77 * pose.sleep) *
            (1 - .86 * happy);
        c.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: 4.7 - gx * side * .55 + .4 * pose.wide,
            height: height,
          ),
          Paint()..color = ink,
        );
        if (height > 3.9)
          c.drawCircle(
            Offset(-.6, -height * .213),
            .8,
            Paint()..color = const Color(0xf5ffffff),
          );
        if (pose.worry > .2)
          c.drawLine(
            Offset(-side * 2, -5.2),
            Offset(side * 1.8, -4),
            _stroke(ink.withValues(alpha: pose.worry), 1.25),
          );
      }
      c.restore();
    }
    final mouth = pose.smile - pose.worry;
    if (mouth.abs() > .05) {
      c.drawPath(
        Path()
          ..moveTo(-1.8, 4.2)
          ..quadraticBezierTo(0, 4.2 + 3 * mouth, 1.8, 4.2),
        _stroke(ink.withValues(alpha: mouth.abs().clamp(0.0, 1.0)), 1.28),
      );
    }
    if (pose.spin > .4)
      c.drawOval(const Rect.fromLTWH(-1.2, 3, 2.4, 2.8), Paint()..color = ink);
    c.restore();
    final beat = state._beat;
    final effect = _hold(t, 0, 1, .16);
    if (state._enabled && effect > 0) {
      final color = w.accent.withValues(alpha: effect);
      final pen = _stroke(color, 1.5);
      final float = math.sin(t * math.pi * 2);
      switch (beat) {
        case _Beat.juggle:
          final toss = _toss(t);
          final token = Offset(24 + 15.6 * toss.dx, 13.1 - 9 * toss.dy);
          c.drawCircle(token, 3.25 * effect, Paint()..color = color);
          c.drawCircle(
            token - const Offset(.8, .9),
            effect,
            Paint()..color = const Color(0xbfffffff),
          );
        case _Beat.game:
        case _Beat.cinema:
        case _Beat.type:
          c.save();
          c.translate(24, 32 + float);
          c.scale(effect);
          final gaming = beat == _Beat.game;
          c.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(-9, -4, 18, 9),
              Radius.circular(gaming ? 4 : 2),
            ),
            Paint()..color = color,
          );
          if (gaming) {
            c.drawLine(
              const Offset(-6, 0),
              const Offset(-2, 0),
              _stroke(ink, 1),
            );
            c.drawLine(
              const Offset(-4, -2),
              const Offset(-4, 2),
              _stroke(ink, 1),
            );
            for (final o in [const Offset(3, 1), const Offset(6, -1)]) {
              c.drawCircle(o, 1, Paint()..color = ink);
            }
          } else if (beat == _Beat.cinema) {
            c.drawPath(
              Path()
                ..moveTo(-1.6, -2.5)
                ..lineTo(3, 0)
                ..lineTo(-1.6, 2.5)
                ..close(),
              Paint()..color = ink,
            );
          } else {
            for (var i = 0; i < 10; i++) {
              c.drawCircle(
                Offset(-6 + (i % 5) * 3.0, i < 5 ? -1.2 : 1.6),
                .75,
                Paint()
                  ..color = i == (t * 30).floor() % 10
                      ? const Color(0xffffffff)
                      : ink,
              );
            }
          }
          c.restore();
        case _Beat.delivery:
        case _Beat.file:
          c.save();
          c.translate(24, 34 - 4 * effect);
          c.scale(effect);
          c.drawRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(-9, -5, 18, 11),
              const Radius.circular(2),
            ),
            Paint()..color = color,
          );
          c.drawPath(
            Path()
              ..moveTo(-7, -3)
              ..lineTo(0, 1)
              ..lineTo(7, -3),
            _stroke(ink, 1.1),
          );
          c.restore();
        case _Beat.voiceListening:
        case _Beat.voiceDone:
        case _Beat.voiceReview:
          c.save();
          c.translate(39, 8 - 1.5 * float);
          c.scale(effect);
          if (beat == _Beat.voiceListening) {
            for (var i = 0; i < 3; i++) {
              final x = (i - 1) * 2.5;
              final height = 1.1 + (i == 1 ? 2 : 1) * (.6 + .4 * float);
              c.drawLine(Offset(x, -height), Offset(x, height), pen);
            }
          } else if (beat == _Beat.voiceDone) {
            c.drawPath(
              Path()
                ..moveTo(-3, 0)
                ..lineTo(-.8, 2.1)
                ..lineTo(3.2, -2.2),
              pen,
            );
          } else {
            c.drawRRect(
              RRect.fromRectAndRadius(
                const Rect.fromLTWH(-4, -3.5, 8, 7),
                const Radius.circular(1.5),
              ),
              pen,
            );
            c.drawLine(const Offset(-2, -.8), const Offset(2, -.8), pen);
            c.drawLine(const Offset(-2, 1.3), const Offset(.7, 1.3), pen);
          }
          c.restore();
        case _Beat.pet:
        case _Beat.cuddle:
          c.save();
          c.translate(39, 10 - 4 * effect + float);
          c.scale(effect);
          c.drawPath(
            Path()
              ..moveTo(0, 4)
              ..cubicTo(-10, -3, -3, -7, 0, -3)
              ..cubicTo(3, -7, 10, -3, 0, 4),
            Paint()..color = const Color(0xffff808f),
          );
          c.restore();
        case _Beat.dance:
          c.save();
          c.translate(40, 6 - 1.4 * float);
          c.drawPath(
            Path()
              ..moveTo(-1, 2)
              ..lineTo(-1, -4)
              ..lineTo(3, -3),
            pen,
          );
          c.drawOval(const Rect.fromLTWH(-5, 1, 5, 4), Paint()..color = color);
          c.restore();
        case _Beat.doze:
          c.save();
          c.translate(state._side > 0 ? 6 : 37, 9 - 2 * float);
          c.drawPath(
            Path()
              ..moveTo(-2, -2)
              ..lineTo(2, -2)
              ..lineTo(-2, 2)
              ..lineTo(2, 2),
            pen,
          );
          c.restore();
        case _Beat.celebrate:
        case _Beat.slap:
        case _Beat.clap:
        case _Beat.dizzy:
          for (final side in [-1.0, 1.0]) {
            if (beat == _Beat.slap && side != state._side) continue;
            c.save();
            c.translate(24 + side * 17, 6 + 2 * side * float);
            c.rotate(.38 * float);
            c.scale(.8 + .2 * side * float);
            c.drawPath(
              Path()
                ..moveTo(0, -4)
                ..lineTo(1, -1)
                ..lineTo(3.6, 0)
                ..lineTo(1, 1)
                ..lineTo(0, 4)
                ..lineTo(-1, 1)
                ..lineTo(-3.6, 0)
                ..lineTo(-1, -1)
                ..close(),
              Paint()..color = color,
            );
            c.restore();
          }
        default:
          break;
      }
    }
    for (final hand in [pose.left, pose.right]) {
      final bounds = Rect.fromCircle(center: hand, radius: 5.45);
      c.drawCircle(hand, 6.36, Paint()..color = rim);
      c.drawOval(bounds, Paint()..shader = porcelain.createShader(bounds));
    }
    c.restore();
  }

  // Pointer drags can update the held pose after the entrance ticker has stopped.
  @override
  bool shouldRepaint(_Face oldDelegate) => true;
}
