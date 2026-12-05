import 'optical.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'preferences.dart';
import 'launcher.dart';
import 'l10n.dart';

class WindowSwitcher extends StatefulWidget {
  const WindowSwitcher(this.colors, this.back, {super.key});
  final IslandColors colors;
  final VoidCallback back;
  @override
  State<WindowSwitcher> createState() => _Windows();
}

class _Windows extends State<WindowSwitcher> {
  IslandColors get c => widget.colors;
  List<Map> windows = [];
  String query = '', confirm = '';
  bool loading = false, failed = false;
  final focus = FocusNode();
  List<Map> get rows => windows
      .where(
        (m) =>
            m['title'].toString().toLowerCase().contains(query.toLowerCase()),
      )
      .toList();
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    if (loading) return;
    setState(() {
      loading = true;
      failed = false;
      confirm = '';
    });
    try {
      final list = await LauncherController.channel.invokeListMethod('running');
      if (mounted) windows = list?.whereType<Map>().toList() ?? [];
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> run(Map row, String op) async {
    if (loading) return;
    if (op == 'close' && confirm != row['key']) {
      setState(() => confirm = row['key']);
      return;
    }
    setState(() {
      loading = true;
      confirm = '';
    });
    try {
      final ok = await LauncherController.channel.invokeMethod<bool>(
        'windowAction',
        [row['key'], op],
      );
      if (!mounted) return;
      if (ok != true) throw StateError('unavailable');
      if (op == 'focus') {
        widget.back();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 280));
      if (mounted) {
        loading = false;
        await refresh();
      }
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> manager() async {
    try {
      final ok = await LauncherController.channel.invokeMethod<bool>(
        'launch',
        'taskManager',
      );
      if (mounted && ok == true) widget.back();
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = rows;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (confirm.isEmpty) {
            widget.back();
          } else {
            setState(() => confirm = '');
          }
        },
      },
      child: OpticalSurface(c,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Esc',
                    icon: Icon(Icons.arrow_back_rounded, color: c.muted),
                    onPressed: widget.back,
                  ),
                  Expanded(
                    child: TextField(
                      focusNode: focus,
                      autofocus: true,
                      style: TextStyle(color: c.text, fontSize: 17),
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        hintText: tr(
                          'Открытые окна',
                          'Open windows',
                          'Відкриті вікна',
                        ),
                        hintStyle: TextStyle(color: c.muted),
                      ),
                      onChanged: (v) => setState(() {
                        query = v;
                        confirm = '';
                      }),
                      onSubmitted: (_) {
                        if (visible.isNotEmpty && confirm.isEmpty)
                          run(visible.first, 'focus');
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Обновить', 'Refresh', 'Оновити'),
                    icon: Icon(Icons.refresh_rounded, color: c.muted),
                    onPressed: refresh,
                  ),
                ],
              ),
            ),
            if (loading)
              LinearProgressIndicator(color: c.accent, minHeight: 2)
            else
              Divider(height: 1, color: c.panel),
            if (failed)
              Text(
                tr(
                  'Окно недоступно. Обновите список.',
                  'Window unavailable. Refresh the list.',
                  'Вікно недоступне. Оновіть список.',
                ),
                style: TextStyle(color: c.accent),
              ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        loading
                            ? '…'
                            : tr('Нет окон', 'No windows', 'Немає вікон'),
                        style: TextStyle(color: c.muted),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(10),
                      itemCount: visible.length,
                      itemBuilder: (_, i) {
                        final row = visible[i], ask = confirm == row['key'];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Material(
                            color: ask
                                ? c.accent.withValues(alpha: .12)
                                : c.panel.withValues(alpha: .65),
                            borderRadius: BorderRadius.circular(11),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(11),
                              onTap: ask ? null : () => run(row, 'focus'),
                              child: Row(
                                children: [
                                  const SizedBox(width: 14),
                                  Icon(
                                    row['minimized'] == true
                                        ? Icons.minimize_rounded
                                        : Icons.web_asset_rounded,
                                    color: c.accent,
                                    size: 19,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      row['title'],
                                      maxLines: ask ? 3 : 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.text,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  if (ask) ...[
                                    TextButton(
                                      onPressed: () =>
                                          setState(() => confirm = ''),
                                      child: Text(
                                        tr('Отмена', 'Cancel', 'Скасувати'),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () => run(row, 'close'),
                                      child: Text(
                                        tr(
                                          'Закрыть окно',
                                          'Close window',
                                          'Закрити вікно',
                                        ),
                                      ),
                                    ),
                                  ] else ...[
                                    if (row['minimized'] != true)
                                      IconButton(
                                        tooltip: tr(
                                          'Свернуть',
                                          'Minimize',
                                          'Згорнути',
                                        ),
                                        onPressed: () => run(row, 'minimize'),
                                        icon: Icon(
                                          Icons.remove_rounded,
                                          size: 17,
                                          color: c.muted,
                                        ),
                                      ),
                                    IconButton(
                                      tooltip: tr(
                                        'Закрыть окно',
                                        'Close window',
                                        'Закрити вікно',
                                      ),
                                      onPressed: () => run(row, 'close'),
                                      icon: Icon(
                                        Icons.close_rounded,
                                        color: c.muted,
                                        size: 17,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Row(
              children: [
                const SizedBox(width: 20),
                Text(
                  '${visible.length} / ${windows.length}',
                  style: TextStyle(color: c.muted),
                ),
                const Spacer(),
                IconButton(
                  tooltip: tr(
                    'Системный трей',
                    'System tray',
                    'Системний трей',
                  ),
                  onPressed: () => LauncherController.channel
                      .invokeMethod<bool>('launch', 'tray'),
                  icon: Icon(Icons.keyboard_arrow_up_rounded, color: c.accent),
                ),
                TextButton.icon(
                  onPressed: manager,
                  icon: Icon(Icons.monitor_heart_outlined, color: c.accent),
                  label: Text(
                    tr('Диспетчер задач', 'Task Manager', 'Диспетчер завдань'),
                    style: TextStyle(color: c.text),
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
