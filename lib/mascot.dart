import 'l10n.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

part 'mascot_pose.dart';
part 'mascot_painter.dart';

/// Background gestures and the agent spinner share one wake-up so their
/// repaints land in the same frame, even on high refresh rate displays.
final islandAmbientFrames = IslandAmbientFrames._();

class IslandAmbientFrames extends ChangeNotifier with WidgetsBindingObserver {
  IslandAmbientFrames._();
  static const _cadence = Duration(milliseconds: 32);
  Timer? _timer;
  int _elapsed = 0;
  int get milliseconds =>
      _elapsed + (_timer?.tick ?? 0) * _cadence.inMilliseconds;

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) {
      final binding = WidgetsBinding.instance;
      binding.addObserver(this);
      didChangeAppLifecycleState(
        binding.lifecycleState ?? AppLifecycleState.inactive,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A no-activate desktop overlay is usually inactive even when visible.
    // Only suspend when Windows hides the view, not when the user types elsewhere.
    if (!hasListeners) return;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _elapsed = milliseconds;
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer.periodic(_cadence, (_) {
      notifyListeners();
      // ChangeNotifier defers removals made inside a notification.
      _stopIfUnused();
    });
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    _stopIfUnused();
  }

  void _stopIfUnused() {
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
      _elapsed = 0;
      WidgetsBinding.instance.removeObserver(this);
    }
  }
}

enum MascotEvent {
  wake,
  started,
  progress,
  attention,
  review,
  completed,
  interrupted,
  focusStart,
  focusDone,
  game,
  video,
  telegram,
  track,
  pause,
  file,
  voiceListening,
  voiceDone,
  voiceReview;

  int get priority => switch (this) {
    attention ||
    completed ||
    interrupted ||
    focusDone ||
    telegram ||
    voiceReview => 3,
    file || voiceDone => 2,
    _ => 1,
  };
}

/// A new identity denotes a new event, even for consecutive identical events.
class MascotSignal {
  MascotSignal(this.event);
  final MascotEvent event;
}

class IslandMascot extends StatefulWidget {
  const IslandMascot({
    super.key,
    required this.gazeX,
    required this.gazeY,
    required this.excited,
    this.expanded = false,
    this.working = false,
    this.fresh = false,
    this.playing = false,
    this.video = false,
    this.focusing = false,
    this.signal,
    this.accent = const Color(0xffc7adff),
    this.seed,
  });
  final double gazeX, gazeY;
  final bool expanded, excited, working, fresh, playing, video, focusing;
  final MascotSignal? signal;
  final Color accent;
  final int? seed;

  @override
  State<IslandMascot> createState() => _IslandMascotState();
}

enum _Beat {
  breathe(2340),
  glance(1590),
  peek(1910),
  stretch(1950),
  doze(3520),
  wave(1340),
  type(1520),
  think(1820),
  point(1250),
  ask(1870),
  read(1660),
  celebrate(1740),
  listen(1370),
  game(2180),
  cinema(2460),
  delivery(1750),
  voiceListening(1350),
  voiceDone(1450),
  voiceReview(1720),
  dance(2250),
  sigh(1710),
  focus(1720),
  file(1440),
  press(230),
  cuddle(1800),
  pet(1760),
  slap(1030),
  giggle(1160),
  dizzy(2480),
  spring(990),
  curious(840),
  tug(230),
  reveal(1230),
  juggle(2150),
  clap(1420);

  const _Beat(this.ms);
  final int ms;
}

class _IslandMascotState extends State<IslandMascot>
    with TickerProviderStateMixin {
  late final _rng = math.Random(widget.seed);
  late final _motion = AnimationController(vsync: this)
    ..addStatusListener(_ended);
  late final _eyes = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 135),
  );
  late final _blink =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 165),
      )..addStatusListener((s) {
        if (s == AnimationStatus.completed) _nextBlink();
      });
  late final _repaint = Listenable.merge([_motion, _eyes, _blink]);
  Offset get _target =>
      Offset(widget.gazeX.clamp(-1.0, 1.0), widget.gazeY.clamp(-1.0, 1.0));
  late Tween<Offset> _look = Tween(begin: _target, end: _target);
  Timer? _idle, _blinking, _hold, _combo, _cooldown, _hoverReset;
  int? _ambientStart;
  bool _enabled = false, _personal = false, _held = false, _hover = false;
  int? _pointer;
  int _taps = 0, _rests = 0;
  double _side = 1, _hand = 0, _travel = 0, _stroke = 0;
  Offset _down = Offset.zero, _last = Offset.zero, _pull = Offset.zero;
  _Beat _beat = _Beat.breathe;
  _Pose _from = const _Pose();
  MascotEvent? _pending;
  final _bag = <_Beat>[];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (enabled == _enabled) return;
    _enabled = enabled;
    if (!enabled) {
      _cancelTimers();
      _pointer = null;
      _personal = false;
      _pending = null;
      _taps = 0;
      _hover = false;
      _motion.reset();
      _eyes.value = 1;
      _blink.reset();
      _from = const _Pose();
      return;
    }
    _nextBlink();
    if (widget.signal != null) {
      _react(widget.signal!.event);
    } else if (widget.fresh) {
      _play(_Beat.celebrate);
    } else if (widget.working) {
      _play(_Beat.type);
    } else if (widget.playing) {
      _play(widget.video ? _Beat.cinema : _Beat.dance);
    } else {
      _schedule();
    }
  }

  void _cancelTimers() {
    for (final timer in [
      _idle,
      _blinking,
      _hold,
      _combo,
      _cooldown,
      _hoverReset,
    ]) {
      timer?.cancel();
    }
    _stopAmbient();
  }

  void _stopAmbient() {
    if (_ambientStart == null) return;
    islandAmbientFrames.removeListener(_advanceAmbient);
    _ambientStart = null;
  }

  void _advanceAmbient() {
    final elapsed = islandAmbientFrames.milliseconds - _ambientStart!;
    if (elapsed >= _beat.ms) {
      _stopAmbient();
      _motion.value = 1; // Completion schedules the next gesture.
    } else {
      _motion.value = elapsed / _beat.ms;
    }
  }

  void _nextBlink() {
    _blinking?.cancel();
    if (!_enabled) return;
    _blinking = Timer(
      Duration(milliseconds: 2050 + _rng.nextInt(2400)),
      () => _blink.forward(from: 0),
    );
  }

  void _ended(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_enabled || _pointer != null)
      return;
    _personal = false;
    final event = _pending;
    _pending = null;
    if (event != null) {
      _react(event);
    } else {
      _schedule();
    }
  }

  // A shuffled bag keeps the little routines varied and guarantees a rest.
  void _schedule() {
    _idle?.cancel();
    final delay = widget.working
        ? 360
        : widget.playing
        ? 460
        : 850;
    _idle = Timer(Duration(milliseconds: delay + _rng.nextInt(720)), () {
      if (!_enabled || _pointer != null) return;
      if (_bag.isEmpty) {
        _bag.addAll(
          widget.working
              ? [
                  _Beat.type,
                  _Beat.think,
                  _Beat.read,
                  _Beat.type,
                  _Beat.point,
                  _Beat.glance,
                ]
              : widget.playing
              ? widget.video
                    ? [_Beat.cinema, _Beat.curious, _Beat.listen]
                    : [_Beat.dance, _Beat.listen, _Beat.dance, _Beat.breathe]
              : widget.focusing
              ? [_Beat.think, _Beat.breathe, _Beat.focus, _Beat.glance]
              : [
                  if (widget.expanded) _Beat.juggle,
                  _Beat.peek,
                  _Beat.breathe,
                  _Beat.glance,
                  _Beat.stretch,
                  _Beat.clap,
                ],
        );
        _bag.shuffle(_rng);
      }
      if (_bag.last == _beat && _bag.length > 1) {
        _bag.insert(0, _bag.removeLast());
      }
      final sleepy =
          !widget.working &&
          !widget.playing &&
          !widget.focusing &&
          !_hover &&
          ++_rests >= 4;
      final next = sleepy ? _Beat.doze : _bag.removeLast();
      if (sleepy) _rests = 0;
      _play(next, ambient: !_hover);
    });
  }

  _Pose _sample() {
    if (!_enabled) return const _Pose();
    final t = _motion.value;
    final dest = _pose(_beat, t, _side, _pull, _hand);
    final mix = Curves.easeOutCubic.transform(
      (t * _beat.ms / 115).clamp(0.0, 1.0),
    );
    return mix >= 1 ? dest : _Pose.mix(_from, dest, mix);
  }

  void _play(
    _Beat beat, {
    double? side,
    bool personal = false,
    bool ambient = false,
  }) {
    if (!_enabled) return;
    _idle?.cancel();
    _stopAmbient();
    _from = _sample();
    _personal = personal;
    _beat = beat;
    _side = side ?? (_rng.nextBool() ? 1 : -1);
    _motion.duration = Duration(milliseconds: beat.ms);
    if (ambient) {
      // A 48px background gesture shouldn't wake the full Flutter surface
      // at the refresh rate of a 120/240 Hz monitor. Keep interactions,
      // eye tracking and event reactions on native vsync. Timer.tick skips
      // elapsed intervals when the UI is busy instead of replaying frames.
      _motion.value = 0;
      islandAmbientFrames.addListener(_advanceAmbient);
      _ambientStart = islandAmbientFrames.milliseconds;
      return;
    }
    _motion.forward(from: 0);
  }

  void _react(MascotEvent event) {
    if (!_enabled) return;
    if (_pointer != null || _personal) {
      if (event.priority > 1 && event.priority >= (_pending?.priority ?? 0))
        _pending = event;
      return;
    }
    if (event == MascotEvent.progress) {
      if (_cooldown?.isActive == true ||
          ((_motion.isAnimating || _ambientStart != null) &&
              [_Beat.celebrate, _Beat.sigh, _Beat.clap].contains(_beat)))
        return;
      _cooldown = Timer(const Duration(seconds: 4), () {});
    }
    _rests = 0;
    _play(switch (event) {
      MascotEvent.wake => _Beat.wave,
      MascotEvent.started => _Beat.type,
      MascotEvent.progress => _Beat.point,
      MascotEvent.attention => _Beat.ask,
      MascotEvent.review => _Beat.read,
      MascotEvent.completed => _Beat.celebrate,
      MascotEvent.interrupted => _Beat.sigh,
      MascotEvent.focusStart => _Beat.focus,
      MascotEvent.focusDone => _Beat.clap,
      MascotEvent.game => _Beat.game,
      MascotEvent.video => _Beat.cinema,
      MascotEvent.telegram => _Beat.delivery,
      MascotEvent.track => _Beat.dance,
      MascotEvent.pause => _Beat.listen,
      MascotEvent.file => _Beat.file,
      MascotEvent.voiceListening => _Beat.voiceListening,
      MascotEvent.voiceDone => _Beat.voiceDone,
      MascotEvent.voiceReview => _Beat.voiceReview,
    }, side: event == MascotEvent.progress ? 1 : null);
  }

  @override
  void didUpdateWidget(IslandMascot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_look.end != _target) {
      _look = Tween(begin: _look.evaluate(_eyes), end: _target);
      if (_enabled) _eyes.forward(from: 0);
    }
    if (!_enabled) return;
    if (oldWidget.expanded != widget.expanded ||
        oldWidget.working != widget.working ||
        oldWidget.video != widget.video ||
        oldWidget.playing != widget.playing ||
        oldWidget.focusing != widget.focusing) {
      _bag.clear();
      _rests = 0;
    }
    if (widget.signal != null && widget.signal != oldWidget.signal) {
      _react(widget.signal!.event);
    } else if (widget.fresh && !oldWidget.fresh) {
      _react(MascotEvent.completed);
    } else if (widget.working && !oldWidget.working) {
      _react(MascotEvent.started);
    } else if (widget.expanded &&
        !oldWidget.expanded &&
        !_personal &&
        _pointer == null &&
        !widget.fresh &&
        !(_motion.isAnimating &&
            [
              _Beat.celebrate,
              _Beat.ask,
              _Beat.sigh,
              _Beat.clap,
            ].contains(_beat))) {
      _play(_Beat.reveal);
    }
  }

  void _tap() {
    if (!_enabled) return;
    _combo?.cancel();
    _taps++;
    _combo = Timer(const Duration(milliseconds: 720), () => _taps = 0);
    _play(
      _taps >= 3
          ? _Beat.dizzy
          : _taps == 2
          ? _Beat.giggle
          : _Beat.wave,
      personal: true,
    );
    if (_taps >= 3) _taps = 0;
  }

  void _press(PointerDownEvent e) {
    if (_enabled && e.buttons == kMiddleMouseButton) {
      _play(_Beat.game, personal: true);
      return;
    }
    if (!_enabled || _pointer != null || e.buttons != kPrimaryButton) return;
    _pointer = e.pointer;
    _down = _last = e.localPosition;
    _pull = Offset.zero;
    _travel = 0;
    _held = false;
    _rests = 0;
    final pose = _sample();
    _hand = (_down - pose.left).distance <= 8
        ? -1
        : (_down - pose.right).distance <= 8
        ? 1
        : 0;
    _play(_Beat.press, side: _hand == 0 ? 1 : _hand, personal: true);
    _hold = Timer(const Duration(milliseconds: 470), () {
      if (_pointer == null || _travel > 6) return;
      _held = true;
      _play(
        _hand == 0 ? _Beat.cuddle : _Beat.slap,
        side: _hand == 0 ? 1 : _hand,
        personal: true,
      );
    });
  }

  void _move(PointerMoveEvent e) {
    if (_pointer != e.pointer) return;
    _travel += (e.localPosition - _last).distance;
    _last = e.localPosition;
    if (_travel < 4) return;
    _hold?.cancel();
    final delta = e.localPosition - _down;
    _pull = Offset(delta.dx.clamp(-22.0, 22.0), delta.dy.clamp(-23.0, 12.0));
    if (_beat != _Beat.tug) {
      _play(_Beat.tug, side: _hand == 0 ? 1 : _hand, personal: true);
    } else {
      setState(() {});
    }
  }

  void _release(PointerEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _hold?.cancel();
    if (e is PointerCancelEvent) {
      _play(_Beat.spring);
      return;
    }
    if (_hand != 0) {
      _play(_Beat.slap, side: _hand, personal: true);
    } else if (widget.expanded && _pull.dy <= -10 && _pull.dx.abs() < 10) {
      _play(_Beat.juggle, personal: true);
    } else if (_travel >= 12 && _pull.dy.abs() < 10) {
      _play(_Beat.pet, personal: true);
    } else if (_travel >= 4 || _held) {
      _play(_Beat.spring, personal: true);
    } else {
      _tap();
    }
  }

  void _over(PointerHoverEvent e) {
    if (!_enabled || _pointer != null || e.localPosition.dy > 24) return;
    _stroke += e.delta.dx.abs().clamp(0.0, 10.0);
    _hoverReset?.cancel();
    _hoverReset = Timer(const Duration(milliseconds: 650), () => _stroke = 0);
    if (_stroke >= 48 && !_personal) {
      _stroke = 0;
      _play(_Beat.pet, personal: true);
    }
  }

  @override
  void dispose() {
    _cancelTimers();
    _motion.dispose();
    _eyes.dispose();
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    onTap: _tap,
    textDirection: TextDirection.ltr,
    hint: tr(
      'Коснитесь ладошки, погладьте или обнимите Little One',
      'Tap a paw, pet or hold Little One',
    ),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) {
        _hover = true;
        _rests = 0;
        if (!_personal && !_motion.isAnimating && _ambientStart == null) {
          _play(_Beat.curious);
        }
      },
      onExit: (_) {
        _hover = false;
        _stroke = 0;
      },
      onHover: _over,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerSignal: (e) {
          if (_enabled && e is PointerScrollEvent && _pointer == null)
            _play(
              e.scrollDelta.dy < 0 ? _Beat.juggle : _Beat.clap,
              personal: true,
            );
        },
        onPointerDown: _press,
        onPointerMove: _move,
        onPointerUp: _release,
        onPointerCancel: _release,
        child: RepaintBoundary(
          child: CustomPaint(
            size: const Size(48, 40),
            painter: _Face(this, _repaint),
          ),
        ),
      ),
    ),
  );
}
