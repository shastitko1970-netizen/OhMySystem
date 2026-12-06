import 'projects.dart';
import 'l10n.dart';
import 'agents.dart';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_board.dart';
import 'widget_tiles.dart';
import 'notebook.dart';
import 'desktop.dart';
import 'clipboard_history.dart';
import 'clipboard_panel.dart';
import 'pocket.dart';
import 'preferences.dart';
import 'oms_theme.dart';
import 'session_board.dart';

class WorkspacePanel extends StatefulWidget {
  const WorkspacePanel({
    super.key,
    required this.colors,
    required this.journal,
    required this.pocket,
    required this.section,
    required this.preferences,
    required this.configure,
    required this.tilesData,
    required this.shortcut,
    required this.chooseShortcut,
    required this.clips,
    required this.clipRequest,
    required this.onClose,
    this.onSettings,
  });
  final IslandColors colors;
  final IslandPreferences preferences;
  final ValueChanged<IslandPreferences> configure;
  final TileData Function() tilesData;
  final ValueNotifier<String> shortcut;
  final Future<bool> Function(String) chooseShortcut;
  final SessionJournal journal;
  final Pocket pocket;
  final ValueNotifier<int> section, clipRequest;
  final ClipboardHistory clips;
  final VoidCallback onClose;
  final VoidCallback? onSettings;
  @override
  State<WorkspacePanel> createState() => _WorkspacePanelState();
}

class _WorkspacePanelState extends State<WorkspacePanel> {
  bool hotkey = false;
  String issue = '';
  final visited = <int>{};
  int sessionRevision = 0;
  @override
  void initState() {
    super.initState();
    visited.add(widget.section.value);
    widget.section.addListener(changed);
    checkShortcut();
  }

  Future<void> checkShortcut() async {
    try {
      final ck = await Desktop.channel.invokeMethod<String>('clipboardHotkey');
      if (mounted && ck != null) widget.shortcut.value = ck;
      final ready = await workspaceChannel.invokeMethod<bool>('hotkeyReady');
      if (mounted && ready == true) setState(() => hotkey = true);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  void changed() {
    if (widget.section.value == 0 && widget.journal.requested != null)
      sessionRevision++;
    FocusManager.instance.primaryFocus?.unfocus(
      disposition: UnfocusDisposition.previouslyFocusedChild,
    );
    setState(() => visited.add(widget.section.value));
  }

  @override
  void dispose() {
    widget.section.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final index = widget.section.value;
    final speed = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 245);
    const icons = [
      Icons.terminal_rounded,
      Icons.folder_open_rounded,
      Icons.edit_note_rounded,
      Icons.content_paste_rounded,
      Icons.dashboard_rounded,
      Icons.workspaces_outline,
    ];
    final labels = [
      tr('Сессии', 'Sessions'),
      tr('Файлы', 'Files'),
      tr('Заметки', 'Notes'),
      tr('Буфер', 'Clipboard'),
      tr('Виджеты', 'Widgets'),
      tr('Проекты', 'Projects', 'Проєкти'),
    ];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
            widget.section.value = 0,
        const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
            widget.section.value = 1,
        const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
            widget.section.value = 2,
        const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
            widget.section.value = 3,
        const SingleActivator(LogicalKeyboardKey.digit6, control: true): () =>
            widget.section.value = 5,
        const SingleActivator(LogicalKeyboardKey.digit5, control: true): () =>
            widget.section.value = 4,
      },
      child: Focus(
        autofocus: true,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.12,
          child: Material(
            color: c.background,
            textStyle: TextStyle(
              fontFamily: 'Segoe UI',
              color: c.text,
              fontSize: 14,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                children: [
                  SizedBox(
                    height: 34,
                    child: Row(
                      children: [
                        TextButton.icon(
                          onPressed: widget.onClose,
                          icon: Icon(
                            Icons.arrow_back_rounded,
                            color: c.accent,
                            size: 18,
                          ),
                          label: Text(
                            tr('К островку', 'Back to island'),
                            style: TextStyle(
                              color: c.text,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (index == 3) ...[
                          if (issue.isNotEmpty)
                            Text(
                              issue,
                              style: TextStyle(color: c.accent, fontSize: 11),
                            ),
                          ValueListenableBuilder<String>(
                            valueListenable: widget.shortcut,
                            builder: (_, key, _) => PopupMenuButton<String>(
                              tooltip: tr(
                                'Клавиши буфера',
                                'Clipboard shortcuts',
                              ),
                              color: c.panel,
                              initialValue:
                                  widget.preferences.clipboardShortcut,
                              onSelected: (v) async {
                                final ok = await widget.chooseShortcut(v);
                                if (mounted)
                                  setState(
                                    () => issue = ok
                                        ? ''
                                        : tr('Занято · ', 'In use · '),
                                  );
                              },
                              itemBuilder: (_) => [
                                for (final s in [
                                  'auto',
                                  'Ctrl+Alt+B',
                                  'Ctrl+Shift+V',
                                  'Ctrl+Alt+Shift+V',
                                ])
                                  PopupMenuItem(
                                    value: s,
                                    child: Text(
                                      s == 'auto'
                                          ? tr(
                                              'Авто · Ctrl+Alt+V',
                                              'Auto · Ctrl+Alt+V',
                                            )
                                          : s == 'Ctrl+Shift+V'
                                          ? tr(
                                              'Ctrl+Shift+V · заменит вставку без стиля',
                                              'Ctrl+Shift+V · overrides plain paste',
                                            )
                                          : s,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: c.text,
                                      ),
                                    ),
                                  ),
                              ],
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.keyboard_rounded,
                                    size: 16,
                                    color: c.accent,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    key.isEmpty
                                        ? tr(
                                            'Назначить клавиши',
                                            'Set shortcut',
                                          )
                                        : key,
                                    style: TextStyle(
                                      color: c.text,
                                      fontSize: 12,
                                    ),
                                  ),
                                  Icon(
                                    Icons.expand_more_rounded,
                                    color: c.muted,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ] else
                          Text(
                            hotkey
                                ? 'Ctrl + Alt + I'
                                : tr('Рабочая панель', 'Workspace'),
                            style: TextStyle(color: c.muted, fontSize: 12),
                          ),
                        if (widget.onSettings != null)
                          IconButton(
                            tooltip: tr(
                              'Настройки Oh My System',
                              'Oh My System settings',
                            ),
                            onPressed: widget.onSettings,
                            icon: Icon(
                              Icons.settings_rounded,
                              size: 18,
                              color: c.accent,
                            ),
                          ),
                        const SizedBox(width: 6),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 36,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: OmsTheme(c).card,
                      borderRadius: OmsTheme.cardRadius,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedAlign(
                          duration: speed,
                          curve: Curves.easeOutCubic,
                          alignment: Alignment(
                            [4, 0, 1, 2, 3, 5].indexOf(index) * 2 / 5 - 1.0,
                            0,
                          ),
                          child: FractionallySizedBox(
                            widthFactor: 1 / 6,
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: OmsTheme(c).selected,
                                borderRadius: OmsTheme.controlRadius,
                              ),
                            ),
                          ),
                        ),
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            widget.pocket,
                            widget.journal,
                          ]),
                          builder: (_, _) => Row(
                            children: [
                              for (final i in const [4, 0, 1, 2, 3, 5])
                                Expanded(
                                  child: Semantics(
                                    selected: index == i,
                                    button: true,
                                    child: InkWell(
                                      borderRadius: OmsTheme.controlRadius,
                                      overlayColor: OmsTheme(c).overlay(c.text),
                                      onTap: () => widget.section.value = i,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              icons[i],
                                              size: 17,
                                              color: index == i
                                                  ? c.accent
                                                  : c.muted,
                                            ),
                                            const SizedBox(width: 7),
                                            AnimatedDefaultTextStyle(
                                              duration: speed,
                                              style: TextStyle(
                                                fontFamily: 'Segoe UI',
                                                fontWeight: FontWeight.w600,
                                                fontSize: 13,
                                                color: index == i
                                                    ? c.text
                                                    : c.muted,
                                              ),
                                              child: Tooltip(
                                                message: 'Ctrl+${i + 1}',
                                                child: Text(labels[i]),
                                              ),
                                            ),
                                            if ((i == 0 &&
                                                    widget.journal.activeCount >
                                                        0) ||
                                                (i == 1 &&
                                                    widget
                                                        .pocket
                                                        .items
                                                        .isNotEmpty))
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 6,
                                                ),
                                                child: Text(
                                                  (i == 0
                                                          ? widget
                                                                .journal
                                                                .activeCount
                                                          : widget
                                                                .pocket
                                                                .items
                                                                .length)
                                                      .toString(),
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: c.accent,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 9),
                  Expanded(
                    child: IndexedStack(
                      index: index,
                      sizing: StackFit.expand,
                      children: [
                        for (int i = 0; i < 6; i++)
                          TickerMode(
                            enabled: index == i,
                            child: ExcludeFocus(
                              excluding: index != i,
                              child: AnimatedSlide(
                                duration: speed,
                                offset: i == index
                                    ? Offset.zero
                                    : Offset(i < index ? -.05 : .05, 0),
                                curve: Curves.easeOutCubic,
                                child: AnimatedOpacity(
                                  duration: speed,
                                  opacity: i == index ? 1 : 0,
                                  child: !visited.contains(i)
                                      ? const SizedBox.shrink()
                                      : switch (i) {
                                          0 => SessionBoard(
                                            key: ValueKey(sessionRevision),
                                            journal: widget.journal,
                                            colors: c,
                                          ),
                                          1 => PocketPanel(
                                            codex:
                                                widget.preferences.agent ==
                                                Assistant.codex,
                                            pocket: widget.pocket,
                                            colors: c,
                                          ),
                                          2 => Notebook(colors: c),
                                          5 => Projects(
                                            onSession: () =>
                                                widget.section.value = 0,
                                            colors: c,
                                            journal: widget.journal,
                                          ),
                                          4 => ListenableBuilder(
                                            listenable: Listenable.merge([
                                              widget.journal,
                                              widget.pocket,
                                              widget.clips,
                                            ]),
                                            builder: (_, _) => WidgetBoard(
                                              colors: c,
                                              tiles: widget.preferences.tiles,
                                              pins: widget.preferences.pins,
                                              pin: (k) => widget.configure(
                                                widget.preferences.pin(k),
                                              ),
                                              data: widget.tilesData(),
                                              active: index == 4,
                                              change: (tiles) =>
                                                  widget.configure(
                                                    widget.preferences.copyWith(
                                                      tiles: tiles,
                                                    ),
                                                  ),
                                            ),
                                          ),
                                          _ => ClipboardPanel(
                                            history: widget.clips,
                                            colors: c,
                                            active: index == 3,
                                            request: widget.clipRequest,
                                            onPasted: widget.onClose,
                                          ),
                                        },
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
