import 'l10n.dart' as l10n;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'system_events.dart';

/// Each value comes from a supported Windows provider. Missing readings never
/// become percentages or sample data.
class SystemStats {
  const SystemStats({
    this.cpu,
    this.ram,
    this.battery,
    this.volume,
    this.brightness,
    this.muted = false,
    this.ac = false,
    this.charging = false,
    this.unsupported = const {},
  });
  final int? cpu, ram, battery, volume, brightness;
  final bool muted, ac, charging;
  final Set<SystemKind> unsupported;

  factory SystemStats.parse(Object? raw) {
    if (raw is! Map)
      return const SystemStats(
        unsupported: {
          SystemKind.volume,
          SystemKind.brightness,
          SystemKind.battery,
        },
      );
    int? level(String name) {
      final v = raw[name];
      return v is int && v >= 0 && v <= 100 ? v : null;
    }

    return SystemStats(
      cpu: level('cpu'),
      ram: level('ram'),
      battery: level('battery'),
      brightness: level('brightness'),
      volume: level('volume'),
      muted: raw['muted'] == true,
      ac: raw['ac'] == true,
      charging: raw['charging'] == true,
      unsupported: {
        for (final k in [
          SystemKind.volume,
          SystemKind.brightness,
          SystemKind.battery,
        ])
          if (raw[k.name + 'Available'] == false) k,
      },
    );
  }
  int? reading(SystemKind kind) => switch (kind) {
    SystemKind.volume => volume,
    SystemKind.battery => battery,
    SystemKind.brightness => brightness,
    _ => null,
  };
}

/// One timer shared by all visible system tiles and the settings panel.
/// Values remain available with notification switches off.
class _StatsFeed extends ValueNotifier<SystemStats> {
  _StatsFeed() : super(const SystemStats());
  Timer? _timer;
  int _epoch = 0;
  bool _reading = false;
  bool _refreshAgain = false;
  @override
  void addListener(VoidCallback listener) {
    final start = !hasListeners;
    super.addListener(listener);
    if (start) {
      _epoch++;
      unawaited(_observe(true));
      unawaited(refresh());
      _timer = Timer.periodic(
        const Duration(milliseconds: 600),
        (_) => unawaited(refresh()),
      );
    }
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners && _timer != null) {
      _epoch++;
      _timer?.cancel();
      _timer = null;
      unawaited(_observe(false));
      value = const SystemStats();
    }
  }

  Future<void> _observe(bool enabled) async {
    try {
      await SystemMonitor.channel.invokeMethod<void>('observe', enabled);
    } on Exception {
      return;
    }
  }

  Future<void> refresh() async {
    if (!hasListeners) return;
    if (_reading) {
      _refreshAgain = true;
      return;
    }
    _reading = true;
    final epoch = _epoch;
    Object? data;
    try {
      data = await SystemMonitor.channel
          .invokeMethod('stats')
          .timeout(const Duration(seconds: 3));
    } on Exception {
      data = null;
    } finally {
      _reading = false;
    }
    if (hasListeners && _epoch == epoch) value = SystemStats.parse(data);
    if (_refreshAgain) {
      _refreshAgain = false;
      unawaited(refresh());
    }
  }
}

final _feed = _StatsFeed();
final ValueNotifier<SystemStats> systemStats = _feed;

class SystemStatsBuilder extends StatelessWidget {
  const SystemStatsBuilder({super.key, required this.builder});
  final Widget Function(BuildContext, SystemStats) builder;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: systemStats,
    builder: (context, stats, _) => builder(context, stats),
  );
}

Future<bool> _send(String method, Object value) async {
  try {
    final ok = await SystemMonitor.channel
        .invokeMethod<bool>(method, value)
        .timeout(const Duration(seconds: 5));
    if (method != 'openTool') unawaited(_feed.refresh());
    return ok == true;
  } on Exception {
    return false;
  }
}

Future<bool> setSystemVolume(int level) async =>
    level >= 0 && level <= 100 && await _send('setVolume', level);
Future<bool> setSystemMuted(bool muted) => _send('setMuted', muted);
Future<bool> setSystemBrightness(int level) async {
  if (level < 0 || level > 100) return false;
  if (await _send('setBrightness', level)) return true;
  // Windows can deliver the brightness notification after the WMI call
  // has returned. Allow two telemetry ticks without repeating the write.
  for (var attempt = 0; attempt < 2; attempt++) {
    if (systemStats.value.brightness == level) return true;
    await Future<void>.delayed(const Duration(milliseconds: 650));
  }
  return systemStats.value.brightness == level;
}

Future<bool> openSystemTool(String name) async =>
    const {
      'volume',
      'battery',
      'brightness',
      'system',
      'calculator',
    }.contains(name) &&
    await _send('openTool', name);

class SystemControls extends StatelessWidget {
  const SystemControls({
    super.key,
    required this.kind,
    required this.prefs,
    required this.accent,
    required this.english,
  });
  final SystemKind kind;
  final EventPreferences prefs;
  final Color accent;
  final bool english;
  @override
  Widget build(BuildContext context) {
    if (kind.index > SystemKind.battery.index) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            english
                ? 'Notification preview'
                : l10n.ukrainian
                ? 'Перегляд сповіщення'
                : 'Пример уведомления',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: 48,
            width: 344,
            child: EventBanner(
              event: SystemSignal.sample(kind),
              prefs: prefs,
              accent: accent,
              english: english,
            ),
          ),
        ],
      );
    }
    return _Level(key: ValueKey(kind), panel: this);
  }
}

class _Level extends StatefulWidget {
  const _Level({super.key, required this.panel});
  final SystemControls panel;
  @override
  State<_Level> createState() => _LevelState();
}

class _LevelState extends State<_Level> {
  SystemControls get panel => widget.panel;
  SystemKind get kind => panel.kind;
  String t(String ru, String en) => panel.english
      ? en
      : l10n.ukrainian
      ? l10n.tr(ru, en)
      : ru;
  int? drag, queued;
  bool saving = false, failed = false, tracking = false;
  // Volume follows a drag with at most one pending write. WMI brightness
  // commits only on release because a monitor can take seconds to respond.
  Future<void> submit(int target) async {
    queued = target;
    if (saving) return;
    setState(() {
      saving = true;
      failed = false;
    });
    bool ok = false;
    while (queued != null) {
      final value = queued!;
      queued = null;
      ok = kind == SystemKind.volume
          ? await setSystemVolume(value)
          : await setSystemBrightness(value);
    }
    if (mounted)
      setState(() {
        failed = !ok;
        saving = false;
        if (!tracking) drag = null;
      });
  }

  Future<void> mute(bool value) async {
    setState(() {
      saving = true;
      failed = false;
    });
    final ok = await setSystemMuted(value);
    if (mounted)
      setState(() {
        saving = false;
        failed = !ok;
      });
  }

  @override
  Widget build(BuildContext context) => SystemStatsBuilder(
    builder: (context, stats) {
      final reading = stats.reading(kind);
      final current = drag ?? reading;
      final color = panel.prefs.colored ? kind.tint : panel.accent;
      final volume = kind == SystemKind.volume;
      final battery = kind == SystemKind.battery;
      final label = kind.label(panel.english);
      final status = reading == null
          ? (stats.unsupported.contains(kind)
                ? t('Недоступно', 'Unavailable')
                : t('Получаем данные…', 'Reading…'))
          : battery
          ? SystemSignal(
              kind,
              level: reading,
              ac: stats.ac,
              charging: stats.charging,
            ).title(panel.prefs, english: panel.english)
          : volume && stats.muted
          ? t('Звук выключен', 'Muted')
          : t('Сейчас в Windows', 'Windows level');
      return Material(
        color: const Color(0xff14141a),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (volume && reading != null)
                    IconButton(
                      tooltip: stats.muted
                          ? t('Включить звук', 'Unmute')
                          : t('Выключить звук', 'Mute'),
                      onPressed: saving ? null : () => mute(!stats.muted),
                      icon: Icon(
                        stats.muted ? Icons.volume_off_rounded : kind.icon,
                        color: color,
                        size: 22,
                      ),
                    )
                  else
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        battery && stats.charging
                            ? Icons.battery_charging_full_rounded
                            : kind.icon,
                        color: color,
                        size: 21,
                      ),
                    ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (current != null)
                    Text(
                      current.toString() + '%',
                      style: TextStyle(
                        color: color,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  IconButton(
                    tooltip: t(
                      'Открыть параметры Windows',
                      'Open Windows settings',
                    ),
                    onPressed: () async {
                      if (!await openSystemTool(kind.name) && mounted)
                        setState(() => failed = true);
                    },
                    icon: const Icon(
                      Icons.open_in_new_rounded,
                      size: 17,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
              if (reading != null && battery)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 12,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: reading / 100,
                      minHeight: 5,
                      color: color,
                      backgroundColor: Colors.white12,
                    ),
                  ),
                ),
              if (reading != null && !battery)
                SizedBox(
                  height: 36,
                  child: Slider(
                    min: 0,
                    max: 100,
                    value: current!.toDouble(),
                    activeColor: color,
                    inactiveColor: Colors.white12,
                    semanticFormatterCallback: (v) =>
                        v.round().toString() + '%',
                    onChangeStart: (_) => tracking = true,
                    onChanged: (v) {
                      final next = v.round();
                      if (next == drag) return;
                      setState(() => drag = next);
                      if (volume) unawaited(submit(next));
                    },
                    onChangeEnd: (v) {
                      tracking = false;
                      if (!volume || drag != v.round()) {
                        unawaited(submit(v.round()));
                      } else if (!saving) {
                        setState(() => drag = null);
                      }
                    },
                  ),
                ),
              if (failed)
                Text(
                  kind == SystemKind.brightness
                      ? t(
                          'Windows не подтвердила изменение яркости.',
                          'Windows did not confirm the brightness change.',
                        )
                      : t(
                          'Windows не выполнила действие. Попробуйте параметры системы.',
                          'Windows could not complete the action. Try system settings.',
                        ),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xffffb697),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
