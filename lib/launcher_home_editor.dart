import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'launcher_layout.dart';
import 'oms_theme.dart';
import 'preferences.dart';

String launcherSectionLabel(LauncherSection section) => switch (section) {
  LauncherSection.pinned => tr('Закреплённые', 'Pinned', 'Закріплені'),
  LauncherSection.recent => tr('Недавние', 'Recent', 'Нещодавні'),
  LauncherSection.quick => tr(
    'Быстрый доступ',
    'Quick access',
    'Швидкий доступ',
  ),
  LauncherSection.apps => tr('Все приложения', 'All apps', 'Усі програми'),
};

class LauncherHomeEditor extends StatefulWidget {
  const LauncherHomeEditor({
    super.key,
    required this.layout,
    required this.colors,
    required this.save,
    required this.close,
  });

  final LauncherLayout layout;
  final IslandColors colors;
  final Future<bool> Function(LauncherLayout) save;
  final VoidCallback close;

  @override
  State<LauncherHomeEditor> createState() => _LauncherHomeEditorState();
}

class _LauncherHomeEditorState extends State<LauncherHomeEditor> {
  late LauncherLayout draft = widget.layout;
  bool busy = false, failed = false;

  void move(int from, int to) {
    final order = [...draft.order];
    final section = order.removeAt(from);
    order.insert(to, section);
    setState(() => draft = draft.copyWith(order: order));
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      failed = false;
    });
    final ok = await widget.save(draft);
    if (!mounted) return;
    if (ok) {
      widget.close();
    } else {
      setState(() {
        busy = false;
        failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ui = OmsTheme(widget.colors);
    final up = tr('Выше', 'Move up', 'Вище');
    final down = tr('Ниже', 'Move down', 'Нижче');
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (!busy) widget.close();
        },
      },
      child: Focus(
        autofocus: true,
        child: Material(
          color: widget.colors.background,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: tr('Назад', 'Back', 'Назад'),
                      onPressed: busy ? null : widget.close,
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    Expanded(
                      child: Text(
                        tr(
                          'Главная Launcher',
                          'Launcher home',
                          'Головна Launcher',
                        ),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: busy
                          ? null
                          : () =>
                                setState(() => draft = const LauncherLayout()),
                      child: Text(tr('Сбросить', 'Reset', 'Скинути')),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: busy ? null : save,
                      child: Text(tr('Сохранить', 'Save', 'Зберегти')),
                    ),
                  ],
                ),
                Divider(color: ui.line, height: 18),
                Expanded(
                  child: ListView(
                    children: [
                      for (final (i, section) in draft.order.indexed)
                        Card(
                          child: ListTile(
                            dense: true,
                            title: Text(launcherSectionLabel(section)),
                            leading: Switch(
                              value: !draft.hidden.contains(section),
                              onChanged: busy
                                  ? null
                                  : (visible) {
                                      final hidden = {...draft.hidden};
                                      visible
                                          ? hidden.remove(section)
                                          : hidden.add(section);
                                      setState(
                                        () => draft = draft.copyWith(
                                          hidden: hidden,
                                        ),
                                      );
                                    },
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: up,
                                  onPressed: busy || i == 0
                                      ? null
                                      : () => move(i, i - 1),
                                  icon: const Icon(Icons.keyboard_arrow_up),
                                ),
                                IconButton(
                                  tooltip: down,
                                  onPressed: busy || i + 1 == draft.order.length
                                      ? null
                                      : () => move(i, i + 1),
                                  icon: const Icon(Icons.keyboard_arrow_down),
                                ),
                              ],
                            ),
                          ),
                        ),
                      const SizedBox(height: 10),
                      SwitchListTile(
                        title: Text(
                          tr(
                            'Панель рабочего стола',
                            'Desktop panel',
                            'Панель робочого столу',
                          ),
                        ),
                        value: draft.desktop,
                        onChanged: busy
                            ? null
                            : (on) => setState(
                                () => draft = draft.copyWith(desktop: on),
                              ),
                      ),
                      SwitchListTile(
                        title: Text(
                          tr(
                            'Быстрый доступ к сервисам',
                            'Service shortcuts',
                            'Швидкий доступ до сервісів',
                          ),
                        ),
                        value: draft.services,
                        onChanged: busy
                            ? null
                            : (on) => setState(
                                () => draft = draft.copyWith(services: on),
                              ),
                      ),
                    ],
                  ),
                ),
                if (failed)
                  Text(
                    tr(
                      'Не удалось сохранить настройки',
                      'Could not save the layout',
                      'Не вдалося зберегти налаштування',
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
