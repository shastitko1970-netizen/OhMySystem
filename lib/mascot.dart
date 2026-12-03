import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Coordinates follow the cursor, with (0, 0) looking straight ahead.
/// The parent owns hit testing. Increment [poke] once per tap on the face.
class IslandMascot extends StatefulWidget {
  const IslandMascot({
    super.key,
    required this.gazeX,
    required this.gazeY,
    required this.excited,
    this.working = false,
    this.fresh = false,
    this.poke = 0,
  });

  final double gazeX;
  final double gazeY;
  final bool excited;
  final bool working;
  final bool fresh;
  final int poke;

  @override
  State<IslandMascot> createState() => _IslandMascotState();
}

enum _Beat {
  blink(190),
  glance(1320),
  peek(1240),
  nod(590),
  wave(1130),
  giggle(830),
  shy(1150),
  type(1280),
  cheer(1190);

  const _Beat(this.ms);
  final int ms;
}

class _IslandMascotState extends State<IslandMascot>
    with TickerProviderStateMixin {
  final _rng = math.Random();
  late final _motion = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _schedule();
    });
  late final _eyes = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 130),
    value: 1,
  );
  late final _repaint = Listenable.merge([_motion, _eyes]);
  late Tween<Offset> _look = Tween(begin: _target, end: _target);
  Offset get _target => Offset(widget.gazeX, widget.gazeY);
  Timer? _next;
  bool _animate = false;
  _Beat _beat = _Beat.blink;
  double _side = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (_animate == enabled) return;
    _animate = enabled;
    if (enabled) {
      if (widget.fresh || widget.working) {
        _play(widget.fresh ? _Beat.cheer : _Beat.type);
      } else {
        _schedule();
      }
    } else {
      _next?.cancel();
      _eyes.value = 1;
      _motion.reset();
    }
  }

  void _play(_Beat beat) {
    _next?.cancel();
    _beat = beat;
    _side = _rng.nextBool() ? 1 : -1;
    _motion.duration = Duration(milliseconds: beat.ms);
    _motion.forward(from: 0);
  }

  // Short performances separated by real pauses. No vsync is requested while
  // waiting, even if Codex is running a long task in the background.
  void _schedule() {
    _next?.cancel();
    final delay = widget.working && !widget.fresh
        ? 600 + _rng.nextInt(700)
        : 1750 + _rng.nextInt(1900);
    _next = Timer(Duration(milliseconds: delay), () {
      const idle = [
        _Beat.glance,
        _Beat.peek,
        _Beat.nod,
        _Beat.blink,
        _Beat.blink,
      ];
      final beat = widget.fresh
          ? (_beat == _Beat.wave ? _Beat.blink : _Beat.wave)
          : widget.working
          ? _Beat.type
          : idle[_rng.nextInt(idle.length)];
      setState(() => _play(beat));
    });
  }

  @override
  void didUpdateWidget(IslandMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_look.end != _target) {
      _look = Tween(begin: _look.evaluate(_eyes), end: _target);
      if (_animate) _eyes.forward(from: 0);
    }
    if (!_animate) return;
    if (widget.poke != oldWidget.poke) {
      const taps = [_Beat.wave, _Beat.giggle, _Beat.shy, _Beat.peek];
      _play(taps[(widget.poke - 1) % taps.length]);
    } else if (widget.fresh && !oldWidget.fresh) {
      _play(_Beat.cheer);
    } else if (widget.working && !oldWidget.working) {
      _play(_Beat.type);
    } else if (widget.excited != oldWidget.excited ||
        widget.working != oldWidget.working ||
        widget.fresh != oldWidget.fresh) {
      _play(_Beat.nod);
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    _eyes.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: const Size(48, 40),
      painter: _Face(
        mascot: widget,
        beat: _beat,
        side: _side,
        motion: _motion,
        gaze: _look.animate(_eyes),
        repaint: _repaint,
      ),
    ),
  );
}

// Ease into a held pose, then let go. Each hand can start or land separately.
double _hold(double t, double start, double end, [double ramp = 0.2]) {
  final phase = (math.min(t - start, end - t) / ramp).clamp(0.0, 1.0);
  return phase * phase * (3 - 2 * phase);
}

class _Face extends CustomPainter {
  _Face({
    required this.mascot,
    required this.beat,
    required this.side,
    required this.motion,
    required this.gaze,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final IslandMascot mascot;
  final _Beat beat;
  final double side;
  final Animation<double> motion;
  final Animation<Offset> gaze;

  static const _porcelain = RadialGradient(
    center: Alignment(-0.26, -0.44),
    radius: 0.76,
    colors: [Color(0xFFFFFEFB), Color(0xFFFFF6E6), Color(0xFFDCC9BA)],
    stops: [0, 0.68, 1],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width / 48, size.height / 40);
    canvas.save();
    canvas.translate(
      (size.width - 48 * scale) / 2,
      (size.height - 40 * scale) / 2,
    );
    canvas.scale(scale);
    final t = motion.value;
    final pulse = _hold(t, 0, 1);
    final cycle = t * 2 * math.pi;
    final scan = beat == _Beat.glance ? pulse * side : 0.0;
    final peek = beat == _Beat.peek ? _hold(t, 0, .77, .29) : 0.0;
    final wave = beat == _Beat.wave ? pulse : 0.0;
    final cheer = beat == _Beat.cheer ? pulse : 0.0;
    final typing = beat == _Beat.type ? pulse : 0.0;
    final shy = beat == _Beat.shy ? pulse : 0.0;
    final laugh = beat == _Beat.giggle ? pulse : 0.0;
    final nod = beat == _Beat.nod ? math.sin(cycle) * pulse : 0.0;
    final bob = math.sin(cycle * 2.5);
    final hop = (cheer + laugh) * (1.8 + 1.4 * bob);
    final squash = .08 * nod + .09 * laugh * bob + .07 * shy;
    final look = gaze.value;
    final gx = (look.dx + scan * .94 + typing * math.sin(cycle) * .68).clamp(
      -1.0,
      1.0,
    );
    final gy = (look.dy - peek + typing * .9 + shy * .7).clamp(-1.0, 1.0);
    final lean = gx * 1.6 + side * (peek * 3.1 - wave * 2.5 + shy * 2);
    final y =
        21.0 -
        (mascot.excited ? .8 : 0) +
        11.5 * peek +
        2.7 * nod +
        2.3 * shy +
        typing * (.8 + .8 * bob) -
        hop;
    final angle = .043 * lean + .1 * laugh * bob + .07 * scan;
    canvas.save();
    canvas.clipRect(const Rect.fromLTRB(0, 0, 48, 33), doAntiAlias: true);
    canvas.translate(24 + lean, y);
    canvas.rotate(angle);
    canvas.scale(1 + squash, 1 - squash);
    const head = Rect.fromLTWH(-16, -16, 32, 32);
    final fill = Paint()..shader = _porcelain.createShader(head);
    canvas.drawOval(head, fill);
    canvas.translate(gx * 3.4, gy * 2.4);
    final blink = beat == _Beat.blink ? _hold(t, 0, 1, .45) : 0.0;
    final blush = Paint()
      ..color = Color.lerp(
        mascot.excited ? const Color(0xFFFFB8A3) : const Color(0xFFFFD1BA),
        const Color(0xFFFF8B80),
        shy + laugh + cheer,
      )!;
    final ink = Paint()..color = const Color(0xFF252027);
    final shine = Paint()..color = const Color(0xEEFFFFFF);
    for (final s in [-1.0, 1.0]) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(8.6 * s, 4),
          width: 4.6 + shy,
          height: 2.6,
        ),
        blush,
      );
      final x = s * 5.1;
      if (laugh + cheer > .45 || (wave > .55 && s == side)) {
        final smile = Path()
          ..moveTo(x - 2.4, .8)
          ..quadraticBezierTo(x, -3.3, x + 2.4, .8);
        canvas.drawPath(
          smile,
          Paint()
            ..color = ink.color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.1
            ..strokeCap = StrokeCap.round,
        );
      } else {
        final height =
            (mascot.fresh
                ? 8.9
                : mascot.working
                ? 5.7
                : 7.7) +
            peek * 1.3 -
            shy * 3.3;
        final h = height * (1 - .83 * blink);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, 0),
            width: 4.7 - gx * s * .6,
            height: h,
          ),
          ink,
        );
        if (h > 4) canvas.drawCircle(Offset(x - .55, -h * .21), .73, shine);
      }
    }
    canvas.restore();

    final rim = Paint()..color = const Color(0xC4282020);
    for (final s in [-1.0, 1.0]) {
      final raised = s == side ? wave : 0.0;
      final drum = typing * (1 + s * math.sin(4 * cycle)) * 2.6;
      final reach = cheer * (11 + 3 * s * bob) + raised * (15 + 3.1 * bob);
      final hand = Offset(
        24 +
            s *
                (12.4 +
                    raised * (2.9 + 1.9 * math.cos(2.5 * cycle)) +
                    3.2 * cheer -
                    5 * shy -
                    2 * typing -
                    3.5 * laugh),
        32.5 -
            reach -
            drum -
            shy * (s == side ? 10 : 7) -
            laugh * (4.2 + 2.7 * s * bob) -
            peek * (1.4 + s * side),
      );
      final bounds = Rect.fromCircle(center: hand, radius: 5.5);
      canvas.drawCircle(hand, 6.5, rim);
      canvas.drawOval(bounds, fill..shader = _porcelain.createShader(bounds));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Face oldDelegate) =>
      oldDelegate.mascot.excited != mascot.excited ||
      oldDelegate.mascot.working != mascot.working ||
      oldDelegate.mascot.fresh != mascot.fresh ||
      oldDelegate.mascot.gazeX != mascot.gazeX ||
      oldDelegate.mascot.gazeY != mascot.gazeY ||
      oldDelegate.beat != beat ||
      oldDelegate.side != side;
}
