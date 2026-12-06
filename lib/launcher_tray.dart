import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'oms_theme.dart';
import 'preferences.dart';
import 'system_events.dart';

typedef TrayEntry = ({String key, String name, Uint8List icon});

List<TrayEntry> readTrayEntries(Object? raw) {
  if (raw is! List) return [];
  final keys = <String>{};
  final entries = <TrayEntry>[];
  for (final entry in raw.take(32)) {
    if (entry case [String key, String name, Uint8List icon]) {
      if (key.isEmpty ||
          key.length > 64 ||
          name.trim().isEmpty ||
          !keys.add(key))
        continue;
      entries.add((
        key: key,
        name: name.characters.take(58).toString(),
        icon: icon,
      ));
    }
  }
  return entries
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

class LauncherTray extends StatefulWidget {
  const LauncherTray({
    super.key,
    required this.colors,
    required this.scan,
    required this.open,
    required this.system,
    required this.close,
    this.power,
  });

  final IslandColors colors;
  final Future<Object?> Function() scan;
  final Future<bool> Function(String key) open, system;
  final Future<SystemSignal?> Function()? power;
  final VoidCallback close;

  @override
  State<LauncherTray> createState() => _LauncherTrayState();
}

class _LauncherTrayState extends State<LauncherTray> {
  List<TrayEntry> entries = [];
  SystemSignal? charge;
  bool loading = false, failed = false, opening = false;
  String? openFailed;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  Future<void> refresh() async {
    if (loading || opening) return;
    setState(() {
      loading = true;
      failed = false;
      openFailed = null;
    });
    final power = widget.power;
    if (power != null) {
      unawaited(
        power()
            .then((reading) {
              if (mounted) setState(() => charge = reading);
            })
            .catchError((Object _) {}),
      );
    }
    try {
      final result = await widget.scan();
      if (!mounted) return;
      if (result is! List) throw const FormatException('tray response');
      setState(() => entries = readTrayEntries(result));
    } on Exception {
      if (mounted) setState(() => failed = true);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> open(Future<bool> Function() action, String name) async {
    if (opening) return;
    setState(() {
      opening = true;
      openFailed = null;
    });
    var ok = false;
    try {
      ok = await action();
    } on Exception {
      // Keep the tray open and make the Windows fallback available.
    } finally {
      if (mounted)
        setState(() {
          opening = false;
          openFailed = ok ? null : name;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final ui = OmsTheme(c);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.close,
        const SingleActivator(LogicalKeyboardKey.f5): refresh,
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: c.background,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: tr('Назад', 'Back', 'Назад'),
                      onPressed: widget.close,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        tr('Системный трей', 'System tray', 'Системний трей'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (charge case final battery?)
                      Tooltip(
                        message: SystemKind.battery.label(english),
                        child: Row(
                          children: [
                            Icon(battery.icon, color: c.accent, size: 17),
                            const SizedBox(width: 5),
                            Text('${battery.level}%', style: ui.readout()),
                          ],
                        ),
                      ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: tr(
                        'Обновить список',
                        'Refresh tray',
                        'Оновити список',
                      ),
                      onPressed: loading || opening ? null : refresh,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final (id, icon, label) in [
                      (
                        'sound',
                        Icons.volume_up_outlined,
                        tr('Звук', 'Sound', 'Звук'),
                      ),
                      (
                        'network',
                        Icons.wifi_rounded,
                        tr('Сеть', 'Network', 'Мережа'),
                      ),
                      ('bluetooth', Icons.bluetooth_rounded, 'Bluetooth'),
                      (
                        'taskManager',
                        Icons.monitor_heart_outlined,
                        tr(
                          'Диспетчер задач',
                          'Task Manager',
                          'Диспетчер завдань',
                        ),
                      ),
                    ])
                      OutlinedButton.icon(
                        onPressed: opening
                            ? null
                            : () => open(() => widget.system(id), label),
                        icon: Icon(icon, size: 17),
                        label: Text(label),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Divider(color: ui.line, height: 1),
                const SizedBox(height: 12),
                Text(
                  tr(
                    'Приложения в области уведомлений',
                    'Notification area apps',
                    'Програми в області сповіщень',
                  ),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
                if (openFailed != null)
                  Text(
                    tr(
                      'Не удалось открыть $openFailed. Попробуйте трей Windows.',
                      'Could not open $openFailed. Try the Windows tray.',
                      'Не вдалося відкрити $openFailed. Спробуйте трей Windows.',
                    ),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                Expanded(
                  child: loading
                      ? Center(
                          child: CircularProgressIndicator(color: c.accent),
                        )
                      : entries.isEmpty || failed
                      ? Center(
                          child: Text(
                            failed
                                ? tr(
                                    'Список приложений недоступен',
                                    'Tray apps unavailable',
                                    'Список програм недоступний',
                                  )
                                : tr(
                                    'Windows не вернула активных значков',
                                    'Windows returned no active tray apps',
                                    'Windows не повернула активних піктограм',
                                  ),
                            style: TextStyle(color: c.muted),
                          ),
                        )
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 150,
                                mainAxisExtent: 80,
                                mainAxisSpacing: 8,
                                crossAxisSpacing: 8,
                              ),
                          itemCount: entries.length,
                          itemBuilder: (_, i) {
                            final app = entries[i];
                            return Card(
                              child: InkWell(
                                borderRadius: OmsTheme.cardRadius,
                                overlayColor: ui.overlay(c.text),
                                onTap: opening
                                    ? null
                                    : () => open(
                                        () => widget.open(app.key),
                                        app.name,
                                      ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      app.icon.isEmpty
                                          ? Icon(
                                              Icons.apps_rounded,
                                              color: c.muted,
                                              size: 25,
                                            )
                                          : Image.memory(
                                              app.icon,
                                              width: 26,
                                              height: 26,
                                              errorBuilder: (_, _, _) => Icon(
                                                Icons.apps_rounded,
                                                color: c.muted,
                                                size: 25,
                                              ),
                                            ),
                                      const SizedBox(height: 5),
                                      Text(
                                        app.name,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: opening
                        ? null
                        : () => open(() => widget.system('tray'), 'Windows'),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: Text(
                      tr(
                        'Открыть трей Windows',
                        'Open Windows tray',
                        'Відкрити трей Windows',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
