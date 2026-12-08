part of 'mascot.dart';

// Logical positions are in a 48 × 40 viewport. Every change of activity
// blends out of the exact pose held on the preceding frame.
class _Pose {
  const _Pose({
    this.center = const Offset(24, 20),
    this.left = const Offset(11.6, 32.5),
    this.right = const Offset(36.4, 32.5),
    this.look = Offset.zero,
    this.angle = 0,
    this.squish = 0,
    this.joy = 0,
    this.sleep = 0,
    this.wide = 0,
    this.smile = 0,
    this.worry = 0,
    this.wink = 0,
    this.spin = 0,
    this.blush = 0,
  });
  final Offset center, left, right, look;
  final double angle, squish, joy, sleep, wide, smile, worry, wink, spin, blush;
  static _Pose mix(_Pose a, _Pose b, double u) {
    double blend(double x, double y, double u) => x + (y - x) * u;
    return _Pose(
      center: Offset.lerp(a.center, b.center, u)!,
      left: Offset.lerp(a.left, b.left, u)!,
      right: Offset.lerp(a.right, b.right, u)!,
      look: Offset.lerp(a.look, b.look, u)!,
      angle: blend(a.angle, b.angle, u),
      squish: blend(a.squish, b.squish, u),
      joy: blend(a.joy, b.joy, u),
      sleep: blend(a.sleep, b.sleep, u),
      wide: blend(a.wide, b.wide, u),
      smile: blend(a.smile, b.smile, u),
      worry: blend(a.worry, b.worry, u),
      wink: blend(a.wink, b.wink, u),
      spin: blend(a.spin, b.spin, u),
      blush: blend(a.blush, b.blush, u),
    );
  }
}

double _ease(double value) {
  final u = value.clamp(0.0, 1.0);
  return u * u * (3 - 2 * u);
}

double _hold(double t, double start, double end, [double ramp = .2]) =>
    _ease((t - start) / ramp) * _ease((end - t) / ramp);

Offset _toss(double t) {
  final travel = ((t - .13) / .74).clamp(0.0, 1.0) * 2;
  final u = travel <= 1 ? travel : 2 - travel;
  return Offset(2 * u - 1, 4 * u * (1 - u));
}

_Pose _pose(_Beat beat, double t, double side, Offset pull, double hand) {
  final p = _hold(t, 0, 1, .18);
  final a = 2 * math.pi * t;
  final sin = math.sin;
  final cos = math.cos;
  var x = 0.0, y = 0.0, angle = 0.0, squish = 0.0, gx = 0.0, gy = 0.0;
  var joy = 0.0,
      sleep = 0.0,
      wide = 0.0,
      smile = 0.0,
      worry = 0.0,
      wink = 0.0,
      spin = 0.0,
      blush = 0.0;
  var left = const _Pose().left, right = const _Pose().right;
  void move(double s, double dx, double dy) {
    if (s < 0) {
      left += Offset(dx, dy);
    } else {
      right += Offset(dx, dy);
    }
  }

  void both(double out, double rise, {double lag = 0}) {
    move(-1, -out, -rise + lag);
    move(1, out, -rise - lag);
  }

  switch (beat) {
    case _Beat.reveal:
      // The paws trail the slide, then the right hand presents the controls.
      final lift = _hold(t, 0, .54, .18);
      final present = _hold(t, .21, 1, .22);
      x = -1.6 * lift + 1.9 * present;
      y = 1.8 * lift - 2.1 * present;
      squish = .095 * lift - .045 * present;
      angle = -.16 * lift + .13 * present;
      gx = .93 * present;
      gy = -.38 * present;
      smile = p;
      wink = -_hold(t, .41, .74, .1);
      move(-1, 2.2 * present, -7.2 * lift);
      move(1, 4 * present, -(13 + 2 * sin(a * 2)) * present);
    case _Beat.juggle:
      // Follow a pair of parabolic throws, lifting the receiving palm first.
      final u = _toss(t);
      gx = u.dx * p;
      gy = (.55 - 1.55 * u.dy) * p;
      angle = gx * .125;
      y = (1.75 - 3.4 * u.dy) * p;
      smile = p;
      wide = u.dy * p;
      both(3.2 * p, 7 * p, lag: 5 * gx);
    case _Beat.ask:
      // Lean in, raise a hand twice, then look toward the action.
      angle = -.14 * p;
      wide = p;
      y = -2.3 * p;
      gx = _hold(t, .28, 1);
      move(1, (3.2 + 2 * sin(3 * a)) * p, -(17 - 4 * cos(2 * a)) * p);
      move(-1, 4 * p, -3 * p);
      worry = .42 * p;
    case _Beat.read:
      gx = .85 * sin(2 * a) * p;
      gy = .65 * p;
      y = 2 * p;
      angle = .075 * gx;
      both(-3.3 * p, 6 * p, lag: 1.8 * gx);
      smile = _hold(t, .64, 1, .12);
    case _Beat.breathe:
      y = -1.45 * sin(a / 2);
      squish = -.038 * sin(a / 2);
      both(.55 * p, .8 * p, lag: .6 * sin(a) * p);
    case _Beat.glance:
      gx = side * (_hold(t, 0, .56) - .8 * _hold(t, .52, 1));
      x = 2.9 * gx;
      angle = .14 * gx;
      wide = .8 * p;
      move(side, side * 2 * p, -3 * p);
    case _Beat.peek:
      y = 11 * _hold(t, 0, .78, .27) - 2.4 * _hold(t, .7, 1, .14);
      x = side * 4.6 * sin(a) * p;
      gx = -side * sin(a) * p;
      gy = -p;
      wide = p;
      both(1.6 * p, .8 * p, lag: 1.55 * sin(a * 2) * p);
    case _Beat.stretch:
      y = -2 * p;
      angle = side * .21 * sin(a) * p;
      sleep = .95 * p;
      smile = .85 * p;
      squish = -.08 * p;
      for (final s in [-1.0, 1.0]) {
        final lift = _hold(t, s == side ? 0 : .11, s == side ? .91 : 1, .27);
        move(s, s * 4.4 * lift, -22.5 * lift);
      }
    case _Beat.doze:
      final rest = _hold(t, 0, 1, .14);
      y = rest * (5.5 + 1.2 * sin(a * 2));
      x = side * 3 * rest;
      angle = .22 * side * rest;
      sleep = rest;
      squish = .075 * rest;
      both(-4 * rest, 1.1 * rest, lag: side * rest);
    case _Beat.wave:
      angle = -side * .17 * p;
      x = -side * 2 * p;
      move(
        side,
        side * (3.4 + 1.5 * sin(a * 3)) * p,
        -(17 + 3 * cos(a * 3)) * p,
      );
      wink = side * p;
      smile = p;
      blush = .5 * p;
    case _Beat.game:
      x = 2.2 * sin(a * 2) * p;
      angle = .16 * sin(a * 2) * p;
      wide = p;
      smile = .65 * p;
      gx = sin(a * 3) * p;
      gy = -.4 * p;
      both(-4 * p, 2 * p, lag: 1.8 * sin(a * 7) * p);
    case _Beat.cinema:
      gx = sin(a) * p;
      gy = -.55 * p;
      wide = .75 * p;
      angle = -.08 * p;
      move(1, -6 * p, -(5 + 3 * sin(a * 2)) * p);
      smile = .75 * p;
    case _Beat.delivery:
      y = -4 * sin(a * 1.5).abs() * p;
      angle = .13 * sin(a) * p;
      joy = .72 * p;
      both(1.2 * p, 4 * p, lag: sin(a * 2) * p);
      smile = p;
    case _Beat.type:
      gx = .7 * sin(a * 1.5) * p;
      gy = .95 * p;
      y = (1.2 + sin(a * 4) * .75) * p;
      angle = .08 * sin(a * 2) * p;
      both(-3 * p, 3.8 * p, lag: 3.35 * sin(a * 4) * p);
    case _Beat.think:
      gx = -side * p;
      gy = -.82 * p;
      x = -1.5 * side * p;
      angle = -.2 * side * p;
      move(side, -side * 6.8 * p, -(6.6 + 1.1 * sin(2 * a)) * p);
      move(-side, side * 1.3 * p, -1 * p);
    case _Beat.point:
      gx = .74 * p;
      x = .6 * p;
      y = -p;
      wide = p;
      angle = .13 * p;
      move(1, (4.3 + sin(3 * a)) * p, -(10 + 2 * sin(2 * a)) * p);
      move(-1, 4 * p, -1.5 * p);
      smile = .75 * p;
    case _Beat.celebrate:
      final hop = sin(1.5 * a).abs() * p;
      joy = p;
      blush = p;
      smile = p;
      y = -3.6 * hop;
      squish = (.1 - .16 * hop) * p;
      angle = .12 * sin(a * 1.5) * p;
      both(3.8 * p, (14.2 + 5 * hop) * p, lag: 2 * sin(a * 2) * p);
    case _Beat.listen:
      angle = .26 * side * p;
      gx = -side * .6 * p;
      wide = p;
      move(side, side * 2.4 * p, -13 * p);
      move(-side, 2 * side * p, -1.35 * p);
    case _Beat.voiceListening:
      angle = -.19 * p;
      wide = .52 * p;
      gx = .8 * p;
      move(1, 1.6 * p, -(10 + 1.5 * sin(a * 2)) * p);
      smile = .33 * p;
    case _Beat.voiceDone:
      final nod = sin(a * 1.5).abs() * p;
      y = -2.4 * nod;
      squish = .10 * nod;
      joy = .65 * p;
      smile = p;
      both(1.6 * p, 6.6 * p);
    case _Beat.voiceReview:
      gy = .65 * p;
      angle = .12 * p;
      wide = .64 * p;
      move(1, -3.2 * p, -(2 + 3.2 * sin(a).abs()) * p);
    case _Beat.dance:
      final sway = sin(2 * a) * p;
      x = sway * 3.6;
      y = -2.2 * sin(4 * a).abs() * p;
      angle = sway * .24;
      joy = .95 * p;
      smile = p;
      squish = .06 * cos(4 * a) * p;
      both(3.65 * p, 9.7 * p, lag: 7.5 * sway);
    case _Beat.sigh:
      y = 2.6 * p;
      x = side * 1.6 * p;
      angle = .18 * side * p;
      gy = .32 * p;
      worry = p;
      squish = .07 * p;
      both(-1.5 * p, .7 * p);
    case _Beat.focus:
      gx = .85 * p;
      gy = .32 * p;
      angle = .13 * p;
      y = 2 * sin(a * 2) * p;
      move(1, -1 * p, -(8 + 3 * sin(a * 2)) * p);
      move(-1, 4 * p, -1.2 * p);
    case _Beat.file:
      gy = .85 * p;
      wide = p;
      smile = .6 * p;
      y = -1.8 * p;
      both(.2 * p, 2.3 * p, lag: sin(a) * p);
    case _Beat.press:
      final down = _ease(t * 1.7);
      squish = .14 * down;
      y = 2.6 * down;
      wide = down;
      if (hand == 0) {
        both(1.6 * down, 1.3 * down);
      } else {
        move(hand, 0, -5.2 * down);
      }
    case _Beat.cuddle:
      final c = _ease(t * 5);
      joy = c;
      smile = c;
      blush = c;
      angle = .12 * sin(a) * c;
      y = (2 + sin(a)) * c;
      squish = .11 * c;
      both(.2 * c, 5.8 * c, lag: .85 * sin(2 * a) * c);
    case _Beat.pet:
      joy = p;
      smile = p;
      blush = p;
      angle = .16 * sin(2 * a) * p;
      x = 2.8 * sin(2 * a) * p;
      y = -1.8 * p;
      squish = .045 * cos(2 * a) * p;
      both(-.6 * p, 6.4 * p, lag: 1.2 * sin(a * 2) * p);
    case _Beat.slap:
      final lift = _hold(t, 0, .86, .16);
      x = -side * 2.2 * p;
      wink = side * p;
      smile = p;
      angle = -side * .16 * p;
      move(
        side,
        side * (3.6 + 1.6 * cos(a * 2)) * lift,
        -(19 + 2.7 * sin(a * 2)) * lift,
      );
      move(-side, side * p, -1.8 * p);
    case _Beat.giggle:
      joy = p;
      smile = p;
      blush = p;
      squish = .105 * sin(a * 3) * p;
      y = -2.8 * sin(a * 3).abs() * p;
      both(-2.1 * p, 4.8 * p, lag: 2.1 * sin(a * 3) * p);
    case _Beat.dizzy:
      spin = p;
      x = 2.35 * sin(2 * a) * p;
      y = 1.7 * cos(2 * a) * p;
      angle = .31 * sin(a * 2) * p;
      both(4.3 * p, 8.7 * p, lag: 3 * sin(2 * a) * p);
    case _Beat.spring:
      final rebound = math.exp(-4 * t) * sin(3 * a) * (1 - t);
      y = -6 * rebound;
      squish = -.23 * rebound;
      angle = .16 * rebound;
      wide = p;
      both(1.5 * p, 8 * rebound.abs(), lag: rebound * 2);
    case _Beat.curious:
      wide = 1.3 * p;
      y = -2 * p;
      x = 2.4 * side * p;
      angle = .19 * side * p;
      both(-1.5 * p, 2.6 * p, lag: side * p);
    case _Beat.tug:
      if (hand != 0) {
        move(hand, pull.dx, pull.dy);
        x = .16 * pull.dx;
        y = .12 * pull.dy;
        angle = .008 * pull.dx;
        gx = hand;
        gy = .45;
        wide = 1;
      } else {
        x = pull.dx * .28;
        y = pull.dy * .26;
        angle = .015 * pull.dx;
        squish = .012 * pull.dy;
        wide = .75;
        both(-2, 2.2, lag: pull.dx * .08);
      }
    case _Beat.clap:
      final clap = sin(1.5 * a).abs() * p;
      both(-7 * clap, (2.1 + 1.5 * clap) * p);
      joy = p;
      smile = p;
      y = -2.6 * clap;
      squish = .06 * (1 - clap) * p;
  }
  Offset bound(Offset h) =>
      Offset(h.dx.clamp(6.6, 41.4), h.dy.clamp(6.6, 33.2));
  return _Pose(
    center: Offset(24 + x, 20 + y),
    angle: angle,
    squish: squish,
    left: bound(left),
    right: bound(right),
    look: Offset(gx, gy),
    joy: joy,
    sleep: sleep,
    wide: wide,
    smile: smile,
    worry: worry,
    wink: wink,
    spin: spin,
    blush: blush,
  );
}
