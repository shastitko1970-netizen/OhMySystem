import 'optical.dart';
import 'l10n.dart' as l10n;
import 'preferences.dart' show IslandColors;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum SystemKind { volume, brightness, battery, audio, usb, bluetooth, touchpad }

extension SystemLabels on SystemKind {
  String get title => l10n.ukrainian
      ? switch (this) {
          SystemKind.volume => 'Гучність',
          SystemKind.brightness => 'Яскравість',
          SystemKind.battery => 'Батарея',
          SystemKind.audio => 'Звук і навушники',
          SystemKind.usb => 'USB',
          SystemKind.touchpad => 'Тачпад',
          SystemKind.bluetooth => 'Bluetooth',
        }
      : switch (this) {
          SystemKind.volume => 'Громкость',
          SystemKind.brightness => 'Яркость',
          SystemKind.battery => 'Батарея',
          SystemKind.audio => 'Звук и наушники',
          SystemKind.usb => 'USB',
          SystemKind.touchpad => 'Тачпад',
          SystemKind.bluetooth => 'Bluetooth',
        };
  String label(bool english) => !english
      ? title
      : switch (this) {
          SystemKind.volume => 'Volume',
          SystemKind.brightness => 'Brightness',
          SystemKind.battery => 'Battery',
          SystemKind.audio => 'Audio and headphones',
          SystemKind.usb => 'USB',
          SystemKind.touchpad => 'Touchpad',
          SystemKind.bluetooth => 'Bluetooth',
        };
  IconData get icon => switch (this) {
    SystemKind.volume => Icons.volume_up_rounded,
    SystemKind.brightness => Icons.brightness_6_rounded,
    SystemKind.battery => Icons.battery_std_rounded,
    SystemKind.audio => Icons.headphones_rounded,
    SystemKind.usb => Icons.usb_rounded,
    SystemKind.touchpad => Icons.touch_app_outlined,
    SystemKind.bluetooth => Icons.bluetooth_rounded,
  };
  Color get tint => switch (this) {
    SystemKind.volume => const Color(0xffb4beff),
    SystemKind.brightness => const Color(0xffffd483),
    SystemKind.battery => const Color(0xff94e7b2),
    SystemKind.audio => const Color(0xffe9bcff),
    SystemKind.usb => const Color(0xffffad91),
    SystemKind.touchpad => const Color(0xffb4beff),
    SystemKind.bluetooth => const Color(0xff87ceff),
  };
}

class EventPreferences {
  const EventPreferences({
    this.disabled = const {},
    this.duration = 3,
    this.names = true,
    this.colored = true,
    this.wake = true,
    this.batteryThreshold = 20,
    this.notifyDone = true,
    this.outside = true,
    this.volumeKeys = false,
    this.brightnessKeys = false,
  });
  final Set<SystemKind> disabled;
  final int duration, batteryThreshold;
  final bool names,
      colored,
      wake,
      notifyDone,
      outside,
      volumeKeys,
      brightnessKeys;
  Map<String, bool> get enabled => {
    for (final k in SystemKind.values) k.name: !disabled.contains(k),
  };
  EventPreferences copyWith({
    Set<SystemKind>? disabled,
    int? duration,
    int? batteryThreshold,
    bool? names,
    bool? colored,
    bool? wake,
    bool? notifyDone,
    bool? outside,
    bool? volumeKeys,
    bool? brightnessKeys,
  }) => EventPreferences(
    disabled: disabled ?? this.disabled,
    duration: duration ?? this.duration,
    names: names ?? this.names,
    colored: colored ?? this.colored,
    wake: wake ?? this.wake,
    batteryThreshold: batteryThreshold ?? this.batteryThreshold,
    notifyDone: notifyDone ?? this.notifyDone,
    outside: outside ?? this.outside,
    volumeKeys: volumeKeys ?? this.volumeKeys,
    brightnessKeys: brightnessKeys ?? this.brightnessKeys,
  );
  Map<String, Object> toJson() => {
    'off': disabled.map((e) => e.name).toList(),
    'duration': duration,
    'batteryThreshold': batteryThreshold,
    'names': names,
    'colored': colored,
    'wake': wake,
    'notifyDone': notifyDone,
    'outside': outside,
    'volumeKeys': volumeKeys,
    'brightnessKeys': brightnessKeys,
  };
  factory EventPreferences.read(Object? m) {
    if (m is! Map) return const EventPreferences();
    final off = m['off'];
    return EventPreferences(
      disabled: {
        for (final k in SystemKind.values)
          if (off is List && off.contains(k.name)) k,
      },
      duration:
          const [2, 3, 5, 8].contains(m['duration']) && m['duration'] is int
          ? m['duration']
          : 3,
      batteryThreshold:
          const [10, 15, 20, 30].contains(m['batteryThreshold']) &&
              m['batteryThreshold'] is int
          ? m['batteryThreshold']
          : 20,
      names: m['names'] != false,
      colored: m['colored'] != false,
      wake: m['wake'] != false,
      notifyDone: m['notifyDone'] != false,
      outside: m['outside'] != false,
      volumeKeys: m['volumeKeys'] == true,
      brightnessKeys: m['brightnessKeys'] == true,
    );
  }
}

class SystemSignal {
  const SystemSignal(
    this.kind, {
    this.level,
    this.muted = false,
    this.ac = false,
    this.charging = false,
    this.name = '',
    this.connected = true,
  });
  final SystemKind kind;
  final int? level;
  final bool muted, ac, charging, connected;
  final String name;
  bool get device => level == null;
  static SystemSignal? parse(Object? raw) {
    if (raw is! Map) return null;
    final kind = SystemKind.values
        .where((k) => k.name == raw['kind'])
        .firstOrNull;
    if (kind == null) return null;
    final int? level;
    if (kind.index <= 2) {
      final n = raw['value'];
      if (n is! int || n < 0 || n > 100) return null;
      level = n;
    } else {
      if (raw['connected'] is! bool) return null;
      level = null;
    }
    final title = raw['name'];
    return SystemSignal(
      kind,
      level: level,
      muted: raw['muted'] == true,
      ac: raw['ac'] == true,
      charging: raw['charging'] == true,
      connected: raw['connected'] != false,
      name: title is String
          ? String.fromCharCodes(title.runes.take(96))
                .replaceAll(RegExp(r'[\r\n\t]'), ' ')
                .trim()
          : '',
    );
  }

  static SystemSignal sample(SystemKind kind) => switch (kind) {
    SystemKind.volume => const SystemSignal(SystemKind.volume, level: 68),
    SystemKind.brightness => const SystemSignal(
      SystemKind.brightness,
      level: 82,
    ),
    SystemKind.battery => const SystemSignal(
      SystemKind.battery,
      level: 74,
      charging: true,
      ac: true,
    ),
    _ => SystemSignal(
      kind,
      name: switch (kind) {
        SystemKind.touchpad => '',
        SystemKind.audio => l10n.tr(
          'Студийные наушники',
          'Studio Headphones',
          'Студійні навушники',
        ),
        SystemKind.usb => l10n.tr(
          'USB-накопитель',
          'USB Drive',
          'USB-накопичувач',
        ),
        _ => l10n.tr('Беспроводная мышь', 'Wireless Mouse', 'Бездротова миша'),
      },
    ),
  };
  String title(EventPreferences p, {bool english = false}) {
    if (device) return p.names && name.isNotEmpty ? name : kind.label(english);
    if (english) {
      if (kind == SystemKind.volume && muted) return 'Muted';
      if (kind == SystemKind.battery)
        return charging
            ? 'Charging'
            : ac
            ? 'Plugged in'
            : level! <= p.batteryThreshold
            ? 'Low battery'
            : 'On battery';
      return kind.label(true);
    }
    if (l10n.ukrainian) {
      if (kind == SystemKind.volume && muted) return 'Звук вимкнено';
      if (kind == SystemKind.battery) {
        return charging
            ? 'Заряджання'
            : ac
            ? 'Підключено до мережі'
            : level! <= p.batteryThreshold
            ? 'Низький заряд'
            : 'Від батареї';
      }
      return kind.title;
    }
    if (kind == SystemKind.volume && muted) return 'Без звука';
    if (kind == SystemKind.battery)
      return charging
          ? 'Заряжается'
          : ac
          ? 'В сети'
          : level! <= p.batteryThreshold
          ? 'Низкий заряд'
          : 'От батареи';
    return kind.title;
  }

  IconData get icon => kind == SystemKind.volume && muted
      ? Icons.volume_off_rounded
      : kind == SystemKind.battery && charging
      ? Icons.battery_charging_full_rounded
      : kind.icon;
}

class SystemMonitor {
  SystemMonitor(this.onEvent);
  static Future<void> setLanguage(String language) async {
    try {
      await const MethodChannel('island/desktop')
          .invokeMethod<void>('setLanguage', language);
    } on Exception {
      // Optional in widget tests and on platforms without the Windows runner.
    }
  }

  final ValueChanged<SystemSignal> onEvent;
  final available = ValueNotifier<Map<String, bool>>({});
  static const channel = MethodChannel('island/system');
  EventPreferences prefs = const EventPreferences();

  bool _closed = false;
  int _request = 0;
  void start(EventPreferences p) {
    channel.setMethodCallHandler((call) async {
      if (_closed) return;
      if (call.method == 'status') {
        status(call.arguments);
        return;
      }
      if (call.method == 'event') {
        final e = SystemSignal.parse(call.arguments);
        if (e != null) accept(e);
      }
    });
    unawaited(configure(p));
  }

  void status(Object? m) {
    if (!_closed && m is Map)
      available.value = {
        'volumeKeys': m['volumeKeys'] == true,
        'brightnessKeys': m['brightnessKeys'] == true,
        for (final k in SystemKind.values)
          if (m[k.name] is bool) k.name: m[k.name] as bool,
      };
  }

  void accept(SystemSignal e) {
    if (_closed || prefs.disabled.contains(e.kind)) return;
    onEvent(e);
  }

  Future<void> configure(EventPreferences p) async {
    final request = ++_request;
    prefs = p;
    try {
      await channel.invokeMethod<bool>('configure', {
        ...p.enabled,
        'threshold': p.batteryThreshold,
        if (p.brightnessKeys)
          'brightnessKeys': !p.disabled.contains(SystemKind.brightness),
        'volumeKeys': p.volumeKeys && !p.disabled.contains(SystemKind.volume),
      });
      final result = await channel.invokeMethod('available');
      if (request == _request) status(result);
    } on Exception {
      if (!_closed && request == _request)
        available.value = {
          'volumeKeys': false,
          for (final k in SystemKind.values) k.name: false,
        };
    }
  }

  void dispose() {
    _closed = true;
    channel.setMethodCallHandler(null);
    available.dispose();
  }
}

class EventBanner extends StatelessWidget {
  const EventBanner({
    super.key,
    required this.event,
    required this.prefs,
    required this.accent,
    this.english = false,
  });
  final SystemSignal event;
  final EventPreferences prefs;
  final Color accent;
  final bool english;
  @override
  Widget build(BuildContext context) {
    final e = event;
    final color =
        e.kind == SystemKind.battery &&
            !e.ac &&
            e.level! <= prefs.batteryThreshold
        ? const Color(0xffff927e)
        : prefs.colored
        ? e.kind.tint
        : accent;
    final speed = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 140);
    final level = e.muted ? 0 : e.level;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: const Color(0xff101014),
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: optical(
                IslandColors(accent: color),
                24,
                shell: true,
                lens: true,
              ),
            ),
            if (level != null)
              LevelGlass(
                level,
                prefs.colored
                    ? switch (e.kind) {
                        SystemKind.volume => const Color(0xff147aff),
                        SystemKind.brightness => const Color(0xfff39a21),
                        SystemKind.battery when e.ac => const Color(0xff00bb89),
                        _ => color,
                      }
                    : color,
                speed,
              ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    color.withValues(alpha: .13),
                    color.withValues(alpha: .015),
                  ],
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: .12),
                    ),
                    child: AnimatedSwitcher(
                      duration: speed,
                      child: Icon(
                        e.icon,
                        key: ValueKey(e.icon),
                        size: 20,
                        color: level == null ? color : Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.title(prefs, english: english),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Segoe UI',
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            height: 1.15,
                          ),
                        ),
                        if (level == null) const SizedBox(height: 5),
                        if (level == null)
                          Text(
                            e.kind == SystemKind.touchpad
                                ? (english
                                      ? (e.connected ? 'Enabled' : 'Disabled')
                                      : l10n.ukrainian
                                      ? (e.connected ? 'Увімкнено' : 'Вимкнено')
                                      : (e.connected ? 'Включён' : 'Выключен'))
                                : e.kind.label(english) +
                                      ' · ' +
                                      (english
                                          ? (e.connected
                                                ? 'Connected'
                                                : 'Disconnected')
                                          : l10n.ukrainian
                                          ? (e.connected
                                                ? 'Підключено'
                                                : 'Від’єднано')
                                          : (e.connected
                                                ? 'Подключено'
                                                : 'Отключено')),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: 'Segoe UI',
                              color: color,
                              fontSize: 11,
                              height: 1,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (level != null)
                    SizedBox(
                      width: 48,
                      child: Text(
                        level.toString() + '%',
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'Segoe UI',
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          fontSize: 15,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    )
                  else
                    Icon(
                      e.connected
                          ? Icons.check_circle_rounded
                          : Icons.link_off_rounded,
                      color: color,
                      size: 20,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
