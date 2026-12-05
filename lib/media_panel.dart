import 'l10n.dart';

import 'dart:async';

import 'preferences.dart';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('island/media');

/// A single poller is shared by the pill, the activity strip and the full player.
class MediaController extends ChangeNotifier {
  Timer? _refresh;
  Map<String, Object?>? _track;
  bool _running = false, _busy = false, _loading = true, _error = false;
  bool _disposed = false;
  bool _polling = false;
  int _revision = 0;

  Map<String, Object?>? get track => _track;
  bool get busy => _busy;
  bool get loading => _loading;
  bool get error => _error;

  void start() {
    if (_running || _disposed) return;
    _running = true;
    unawaited(request());
  }

  void stop() {
    _running = false;
    _revision++;
    _refresh?.cancel();
  }

  void _schedule(Duration delay) {
    _refresh?.cancel();
    if (_running && !_busy && !_polling) _refresh = Timer(delay, request);
  }

  Future<void> request([String method = 'current']) async {
    if (!_running || _busy) return;
    if (method != 'current') return _command(method);
    if (_polling) return;
    _refresh?.cancel();
    _polling = true;
    final revision = _revision;
    final previous = _track;
    final known = previous != null && previous['artwork'] is Uint8List
        ? previous['artworkId']
        : null;
    Map<String, Object?>? result;
    var failed = false;
    try {
      final reply = await _channel
          .invokeMapMethod<String, Object?>('current', known)
          .timeout(const Duration(seconds: 5));
      if (reply != null) {
        result = Map.of(reply);
        if (known != null &&
            reply['artworkId'] == known &&
            reply['artwork'] == null) {
          result['artwork'] = previous!['artwork'];
        }
      }
    } on PlatformException {
      failed = true;
    } on MissingPluginException {
      failed = true;
    } on TimeoutException {
      failed = true;
    }
    _polling = false;
    if (!_running) return;
    if (revision != _revision) {
      // A click or a stop/start invalidated this snapshot. Never let a slow
      // metadata provider undo a transport action, even after its ack.
      _schedule(const Duration(milliseconds: 160));
      return;
    }
    final changed =
        _loading || _error != failed || !mapEquals(previous, result);
    _track = result;
    _loading = false;
    _error = failed;
    _schedule(Duration(seconds: result?['playing'] == true ? 1 : 3));
    if (changed) notifyListeners();
  }

  Future<void> _command(String method) async {
    final previous = _track;
    if (previous == null) return;
    final revision = ++_revision;
    _refresh?.cancel();
    _busy = true;
    final playing = previous['playing'] == true;
    if (method == 'toggle') {
      _track = {...previous, 'playing': !playing};
      notifyListeners();
    }
    var accepted = false;
    try {
      final ack = await _channel
          .invokeMapMethod<String, Object?>(method, {
            'sessionId': previous['sessionId'],
            'playing': playing,
          })
          .timeout(const Duration(seconds: 3));
      accepted = ack != null && ack['accepted'] != false;
    } on PlatformException {
      // The session changed, the command was disabled or the player exited.
    } on MissingPluginException {
      // The bridge is unavailable.
    } on TimeoutException {
      // A delayed toggle must never be replayed.
    }
    _busy = false;
    if (!_running) return;
    if (revision == _revision) {
      if (!accepted) _track = previous;
      _error = !accepted;
      notifyListeners();
    }
    // Refresh metadata only once the app has had time to apply the command.
    _schedule(const Duration(milliseconds: 160));
  }

  @override
  void dispose() {
    stop();
    _disposed = true;
    super.dispose();
  }
}

class MediaArtwork extends StatelessWidget {
  const MediaArtwork({
    super.key,
    required this.track,
    required this.accent,
    this.size = 42,
  });
  final Map<String, Object?>? track;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    final bytes = track?['artwork'];
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: .26),
            accent.withValues(alpha: .06),
          ],
        ),
      ),
      child: Center(
        child: Icon(Icons.music_note_rounded, size: size * .62, color: accent),
      ),
    );
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(size * .28),
        child:
            bytes is Uint8List &&
                bytes.isNotEmpty &&
                bytes.length <= 2 * 1024 * 1024
            ? Image.memory(
                bytes,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                cacheWidth: 144,
                cacheHeight: 144,
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
  }
}

class MediaPanel extends StatefulWidget {
  const MediaPanel({
    super.key,
    required this.accent,
    this.openSpotify,
    this.controller,
    this.colors = const IslandColors(),
  });
  final VoidCallback? openSpotify;
  final MediaController? controller;
  final IslandColors colors;
  final Color accent;

  @override
  State<MediaPanel> createState() => _MediaPanelState();
}

class _MediaPanelState extends State<MediaPanel> {
  MediaController? _owned;
  MediaController get _controller =>
      widget.controller ?? (_owned ??= MediaController());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncVisibility();
  }

  @override
  void didUpdateWidget(covariant MediaPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller == oldWidget.controller) return;
    _owned?.dispose();
    _owned = null;
    _syncVisibility();
  }

  void _syncVisibility() {
    if (widget.controller != null) return;
    if (TickerMode.valuesOf(context).enabled) {
      _controller.start();
    } else {
      _owned?.stop();
    }
  }

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  Widget _heading(String title, String artist) =>
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        child: Row(
          children: [
            MediaArtwork(track: _controller.track, accent: widget.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: widget.colors.text,
                      fontSize: 15,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.colors.muted,
                      fontSize: 13,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.openSpotify != null) ...[
              const SizedBox(width: 6),
              Material(
                color: const Color(0xff143023),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  onTap: widget.openSpotify,
                  borderRadius: BorderRadius.circular(16),
                  child: const SizedBox(
                    width: 90,
                    height: 32,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Spotify',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xff53ea8b),
                              ),
                            ),
                            SizedBox(width: 4),
                            Icon(
                              Icons.open_in_full_rounded,
                              size: 14,
                              color: Color(0xff53ea8b),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );

  Widget _control(String method, String label, IconData icon, bool enabled) {
    final primary = method == 'toggle';
    return Semantics(
      label: label,
      button: true,
      enabled: enabled,
      child: Material(
        shape: const CircleBorder(),
        color: primary
            ? (enabled
                  ? widget.accent
                  : widget.colors.text.withValues(alpha: 0.1))
            : Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled ? () => _controller.request(method) : null,
          child: SizedBox.square(
            dimension: 38,
            child: Icon(
              icon,
              size: primary ? 25 : 23,
              color: !enabled
                  ? widget.colors.text.withValues(alpha: 0.3)
                  : primary
                  ? (widget.accent.computeLuminance() > 0.179
                        ? Colors.black
                        : Colors.white)
                  : widget.colors.text,
            ),
          ),
        ),
      ),
    );
  }

  Widget _time(double seconds, Alignment alignment) {
    final t = seconds.floor();
    String digits(int n) => n.toString().padLeft(2, '0');
    final hours = t ~/ 3600;
    final prefix = hours == 0 ? '' : '$hours:';
    final minutes = hours == 0 ? (t ~/ 60).toString() : digits(t ~/ 60 % 60);
    final rest = digits(t % 60);
    return Expanded(
      child: FittedBox(
        alignment: alignment,
        fit: BoxFit.scaleDown,
        child: Text(
          seconds < 0 ? '–:––' : '$prefix$minutes:$rest',
          style: TextStyle(
            fontSize: 12,
            fontFeatures: [FontFeature.tabularFigures()],
            color: widget.colors.muted,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: _controller, builder: (_, _) => _content());

  Widget _content() {
    final track = _controller.track;
    final loading = _controller.loading;
    final error = _controller.error;
    if (track == null) {
      return Center(
        child: _heading(
          loading
              ? tr('Ищу плеер…', 'Finding a player…')
              : error
              ? tr('Плеер недоступен', 'Player unavailable')
              : tr('Нет активного плеера', 'No active player'),
          loading
              ? tr('Мультимедиа Windows', 'Windows media')
              : error
              ? tr('Повторю через пару секунд', 'Retrying in a few seconds')
              : tr('Включите музыку или видео', 'Play some music or video'),
        ),
      );
    }
    String text(String key, String fallback) {
      final raw = track[key];
      return raw is String && raw.trim().isNotEmpty ? raw.trim() : fallback;
    }

    double seconds(String key) {
      final raw = track[key];
      return raw is num && raw.isFinite && raw > 0 ? raw.toDouble() : 0;
    }

    final playing = track['playing'] == true;
    final duration = seconds('duration');
    final elapsed = seconds('position');
    final position = duration > 0 && elapsed > duration ? duration : elapsed;
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _heading(
          text('title', tr('Без названия', 'Untitled')),
          text(
            'artist',
            playing
                ? tr('Воспроизводится', 'Playing')
                : tr('На паузе', 'Paused'),
          ),
        ),
        LinearProgressIndicator(
          value: duration > 0 ? position / duration : 0,
          color: widget.accent,
          backgroundColor: widget.colors.text.withValues(alpha: 0.12),
          minHeight: 3,
          borderRadius: BorderRadius.circular(3),
        ),
        Row(
          children: [
            _time(position, Alignment.centerLeft),
            _control(
              'previous',
              tr('Предыдущий трек', 'Previous track'),
              Icons.skip_previous_rounded,
              track['canPrevious'] == true,
            ),
            const SizedBox(width: 10),
            _control(
              'toggle',
              playing ? tr('Пауза', 'Pause') : tr('Воспроизвести', 'Play'),
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              track['canToggle'] == true,
            ),
            const SizedBox(width: 10),
            _control(
              'next',
              tr('Следующий трек', 'Next track'),
              Icons.skip_next_rounded,
              track['canNext'] == true,
            ),
            _time(duration > 0 ? duration : -1, Alignment.centerRight),
          ],
        ),
      ],
    );
  }
}
