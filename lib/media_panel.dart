import 'dart:async';

import 'preferences.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('island/media');

class MediaPanel extends StatefulWidget {
  const MediaPanel({
    super.key,
    required this.accent,
    this.openSpotify,
    this.colors = const IslandColors(),
  });
  final VoidCallback? openSpotify;
  final IslandColors colors;
  final Color accent;

  @override
  State<MediaPanel> createState() => _MediaPanelState();
}

class _MediaPanelState extends State<MediaPanel> {
  Timer? _refresh;
  Map<String, Object?>? _track;
  bool _visible = false, _busy = false, _loading = true, _error = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    if (_visible == visible) return;
    _visible = visible;
    _refresh?.cancel();
    if (_visible) unawaited(_request());
  }

  Future<void> _request([String method = 'current']) async {
    if (!_visible || _busy) return;
    _refresh?.cancel();
    _busy = true;
    Map<String, Object?>? result;
    var failed = false;
    try {
      result = await _channel
          .invokeMapMethod<String, Object?>(method)
          .timeout(const Duration(seconds: 5));
    } on PlatformException {
      failed = true;
    } on MissingPluginException {
      failed = true;
    } on TimeoutException {
      failed = true;
    }
    _busy = false;
    if (!mounted || !_visible) return;
    setState(() {
      _track = result;
      _loading = false;
      _error = failed;
    });
    // Only repeat reads. A failed playback command must not be retried.
    _refresh = Timer(
      Duration(seconds: result?['playing'] == true ? 1 : 3),
      _request,
    );
  }

  @override
  void dispose() {
    _refresh?.cancel();
    super.dispose();
  }

  Widget _heading(String title, String artist) =>
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.5,
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    widget.accent.withValues(alpha: 0.26),
                    widget.accent.withValues(alpha: 0.06),
                  ],
                ),
              ),
              child: Icon(
                Icons.music_note_rounded,
                size: 26,
                color: widget.accent,
              ),
            ),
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
          onTap: enabled ? () => _request(method) : null,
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
  Widget build(BuildContext context) {
    final track = _track;
    if (track == null) {
      return Center(
        child: _heading(
          _loading
              ? 'Ищу плеер…'
              : _error
              ? 'Плеер недоступен'
              : 'Нет активного плеера',
          _loading
              ? 'Мультимедиа Windows'
              : _error
              ? 'Повторю через пару секунд'
              : 'Включите музыку или видео',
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
          text('title', 'Без названия'),
          text('artist', playing ? 'Воспроизводится' : 'На паузе'),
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
              'Предыдущий трек',
              Icons.skip_previous_rounded,
              track['canPrevious'] == true,
            ),
            const SizedBox(width: 10),
            _control(
              'toggle',
              playing ? 'Пауза' : 'Воспроизвести',
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              track['canToggle'] == true,
            ),
            const SizedBox(width: 10),
            _control(
              'next',
              'Следующий трек',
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
