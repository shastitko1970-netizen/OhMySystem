class FocusTimer {
  int minutes = 25;
  Duration remaining = const Duration(minutes: 25);
  DateTime? deadline;
  bool get running => deadline != null;
  bool get done => remaining == Duration.zero;
  void reset(int value) {
    minutes = value;
    remaining = Duration(minutes: value);
    deadline = null;
  }

  void toggle(DateTime now) {
    if (running) {
      update(now);
      deadline = null;
    } else {
      if (done) reset(minutes);
      deadline = now.add(remaining);
    }
  }

  bool update(DateTime now) {
    if (!running) return false;
    remaining = deadline!.difference(now);
    if (remaining <= Duration.zero) {
      remaining = Duration.zero;
      deadline = null;
      return true;
    }
    return false;
  }

  String get label {
    final seconds = (remaining.inMicroseconds + 999999) ~/ 1000000;
    return clockLabel(seconds ~/ 60, seconds % 60);
  }
}

String clockLabel(int a, int b) =>
    '${a.toString().padLeft(2, '0')}:${b.toString().padLeft(2, '0')}';
