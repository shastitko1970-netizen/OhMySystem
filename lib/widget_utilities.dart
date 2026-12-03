import 'l10n.dart';

import 'package:material_ui/material_ui.dart';

import 'system_controls.dart';
import 'widget_layout.dart';

String? _tool(TileKind k) => switch (k) {
  TileKind.system => 'system',
  TileKind.volume => 'volume',
  TileKind.battery => 'battery',
  TileKind.calculator => 'calculator',
  _ => null,
};

bool isUtilityTile(TileKind k) => _tool(k) != null;
Future<bool> openUtilityTile(TileKind k) async {
  final key = _tool(k);
  return key != null && await openSystemTool(key);
}

class WindowsTile extends StatelessWidget {
  const WindowsTile({
    super.key,
    required this.kind,
    required this.tint,
    required this.ink,
    required this.active,
    required this.title,
    required this.tall,
  });
  final TileKind kind;
  final Color tint, ink;
  final bool active, tall;
  final Widget title;
  Color get quiet => ink.withValues(alpha: .7);
  Widget text(String value, double size, {Color? color}) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      height: 1.12,
      color: color ?? ink,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
  Widget bar(int? amount, Color color) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: LinearProgressIndicator(
      value: (amount ?? 0) / 100,
      minHeight: tall ? 8 : 5,
      color: color,
      backgroundColor: ink.withValues(alpha: .13),
    ),
  );
  String percent(int? v) => v == null ? '—' : '$v%';
  Widget meter(String label, int? value, Color color) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: text(label, tall ? 17 : 12, color: quiet)),
          text(percent(value), tall ? 21 : 14),
        ],
      ),
      const SizedBox(height: 5),
      bar(value, color),
    ],
  );
  Widget system(SystemStats stats) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      title,
      const Spacer(),
      meter('CPU', stats.cpu, tint),
      const Spacer(),
      meter('RAM', stats.ram, Color.lerp(tint, ink, .48)!),
      if (tall) ...[
        const Spacer(),
        text(tr('Диспетчер задач', 'Task Manager'), 13, color: quiet),
      ],
    ],
  );
  Widget power(SystemStats stats) {
    final battery = stats.battery;
    final color = battery != null && battery <= 15 && !stats.ac
        ? const Color(0xffff846f)
        : tint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        const Spacer(),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                stats.charging
                    ? Icons.battery_charging_full_rounded
                    : stats.ac
                    ? Icons.power_rounded
                    : Icons.battery_std_rounded,
                size: tall ? 35 : 25,
                color: color,
              ),
              const SizedBox(width: 6),
              text(percent(battery), tall ? 45 : 30),
            ],
          ),
        ),
        const Spacer(),
        bar(battery, color),
        const SizedBox(height: 9),
        text(
          battery == null
              ? tr('Нет данных', 'Unavailable')
              : stats.charging
              ? tr('Заряжается', 'Charging')
              : stats.ac
              ? tr('В сети', 'Plugged in')
              : tr('От батареи', 'On battery'),
          12,
          color: quiet,
        ),
      ],
    );
  }

  Widget shortcut(String key, String label, IconData icon) => Expanded(
    child: Tooltip(
      message: label,
      child: Material(
        color: ink.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: () => openSystemTool(key),
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: Icon(icon, size: tall ? 28 : 21, color: ink),
          ),
        ),
      ),
    ),
  );
  Widget tools() => Column(
    children: [
      title,
      const SizedBox(height: 8),
      Expanded(
        child: Row(
          children: [
            shortcut(
              'calculator',
              tr('Калькулятор', 'Calculator'),
              Icons.calculate_outlined,
            ),
            const SizedBox(width: 6),
            shortcut(
              'system',
              tr('Диспетчер задач', 'Task Manager'),
              Icons.monitor_heart_outlined,
            ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      Expanded(
        child: Row(
          children: [
            shortcut(
              'brightness',
              tr('Экран', 'Display'),
              Icons.brightness_6_outlined,
            ),
            const SizedBox(width: 6),
            shortcut('volume', tr('Звук', 'Sound'), Icons.volume_up_rounded),
          ],
        ),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    if (kind == TileKind.calculator) return tools();
    Widget body(SystemStats stats) => switch (kind) {
      TileKind.system => system(stats),
      TileKind.battery => power(stats),
      _ => _Volume(tile: this, stats: stats),
    };
    if (!active) return body(systemStats.value);
    return ValueListenableBuilder(
      valueListenable: systemStats,
      builder: (_, stats, _) => body(stats),
    );
  }
}

class _Volume extends StatefulWidget {
  const _Volume({required this.tile, required this.stats});
  final WindowsTile tile;
  final SystemStats stats;
  @override
  State<_Volume> createState() => _VolumeState();
}

class _VolumeState extends State<_Volume> {
  int? preview;
  int revision = 0;
  bool failed = false;
  Future<void> apply(Future<bool> command) async {
    final id = ++revision;
    final ok = await command;
    if (mounted && id == revision)
      setState(() {
        preview = null;
        failed = !ok;
      });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tile, s = widget.stats;
    final value = preview ?? s.volume;
    final available = s.volume != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        t.title,
        const Spacer(),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: t.text(t.percent(value), t.tall ? 42 : 27),
                ),
              ),
            ),
            SizedBox.square(
              dimension: 34,
              child: IconButton(
                onPressed: !available
                    ? null
                    : () => apply(setSystemMuted(!s.muted)),
                tooltip: s.muted
                    ? tr('Включить звук', 'Unmute')
                    : tr('Выключить звук', 'Mute'),
                padding: EdgeInsets.zero,
                icon: Icon(
                  s.muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  size: 20,
                  color: t.tint,
                ),
                style: IconButton.styleFrom(
                  backgroundColor: t.tint.withValues(alpha: .14),
                ),
              ),
            ),
          ],
        ),
        const Spacer(),
        if (!available || failed)
          t.text(
            !available
                ? tr('Нет данных', 'Unavailable')
                : tr('Ошибка звука', 'Audio error'),
            11,
            color: t.quiet,
          ),
        SizedBox(
          height: 28,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              overlayShape: SliderComponentShape.noOverlay,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              trackHeight: 5,
            ),
            child: Slider(
              value: (value ?? 0).toDouble(),
              min: 0,
              max: 100,
              activeColor: s.muted ? t.quiet : t.tint,
              inactiveColor: t.ink.withValues(alpha: .15),
              onChanged: !available
                  ? null
                  : (v) => setState(() {
                      revision++;
                      preview = v.round();
                      failed = false;
                    }),
              onChangeEnd: !available
                  ? null
                  : (v) => apply(setSystemVolume(v.round())),
            ),
          ),
        ),
      ],
    );
  }
}
