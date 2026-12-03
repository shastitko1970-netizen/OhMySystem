import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'notebook.dart';
import 'desktop.dart';
import 'clipboard_history.dart';
import 'clipboard_panel.dart';
import 'pocket.dart';
import 'preferences.dart';
import 'session_board.dart';

class WorkspacePanel extends StatefulWidget {
  const WorkspacePanel({
    super.key,
    required this.colors,
    required this.journal,
    required this.pocket,
    required this.section,
    required this.clips,
    required this.clipRequest,
    required this.onClose,
  });
  final IslandColors colors;
  final SessionJournal journal;
  final Pocket pocket;
  final ValueNotifier<int> section, clipRequest;
  final ClipboardHistory clips;
  final VoidCallback onClose;
  @override
  State<WorkspacePanel> createState() => _WorkspacePanelState();
}

class _WorkspacePanelState extends State<WorkspacePanel> {
  bool hotkey = false;
  String clipHotkey = '';
  final visited = <int>{};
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
      if (mounted && ck != null) setState(() => clipHotkey = ck);
      final ready = await workspaceChannel.invokeMethod<bool>('hotkeyReady');
      if (mounted && ready == true) setState(() => hotkey = true);
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  void changed() {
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
    ];
    const labels = ['Сессии', 'Файлы', 'Заметки', 'Буфер'];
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
                            'К островку',
                            style: TextStyle(
                              color: c.text,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          index == 3 && clipHotkey.isNotEmpty
                              ? clipHotkey
                              : hotkey
                              ? 'Ctrl + Alt + I'
                              : 'Рабочая панель',
                          style: TextStyle(color: c.muted, fontSize: 12),
                        ),
                        const SizedBox(width: 10),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    height: 36,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: c.panel,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        AnimatedAlign(
                          duration: speed,
                          curve: Curves.easeOutCubic,
                          alignment: Alignment(index * 2 / 3 - 1.0, 0),
                          child: FractionallySizedBox(
                            widthFactor: 1 / 4,
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: c.accent.withValues(alpha: .16),
                                borderRadius: BorderRadius.circular(15),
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
                              for (int i = 0; i < 4; i++)
                                Expanded(
                                  child: Semantics(
                                    selected: index == i,
                                    button: true,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(16),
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
                                              child: Text(labels[i]),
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
                        for (int i = 0; i < 4; i++)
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
                                            journal: widget.journal,
                                            colors: c,
                                          ),
                                          1 => PocketPanel(
                                            pocket: widget.pocket,
                                            colors: c,
                                          ),
                                          2 => Notebook(colors: c),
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
