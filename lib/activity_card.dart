import 'package:material_ui/material_ui.dart';

import 'codex_events.dart';
import 'codex_thread.dart';
import 'preferences.dart';

class ActivityCard extends StatefulWidget {
  const ActivityCard({
    super.key,
    required this.active,
    this.colors = const IslandColors(),
    required this.details,
    required this.history,
    required this.now,
    required this.accent,
    required this.source,
    this.threadFor,
  });

  final Map<String, DateTime> active;
  final Map<String, CodexEvent> details;
  final Map<String, List<CodexEvent>> history;
  final DateTime now;
  final Color accent;
  final IslandColors colors;
  final Widget source;
  final String? Function(String? id)? threadFor;

  @override
  State<ActivityCard> createState() => _ActivityCardState();
}

class _ActivityCardState extends State<ActivityCard> {
  Color get muted => widget.colors.muted;
  String? selected;
  // Unpinned tasks follow live updates. Keep the event, not its index, so
  // trimming the beginning of a bounded history doesn't move the reader.
  final _pinned = <String, CodexEvent>{};

  int _position(String id, List<CodexEvent> steps) {
    final pin = _pinned[id];
    if (pin == null) return steps.length - 1;
    final exact = steps.indexOf(pin);
    if (exact >= 0) return exact;
    final equivalent = steps.indexWhere(
      (e) =>
          e.at == pin.at &&
          e.progress == pin.progress &&
          e.action == pin.action,
    );
    return equivalent < 0 ? 0 : equivalent;
  }

  @override
  void didUpdateWidget(ActivityCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active.containsKey(selected)) selected = null;
    _pinned.removeWhere(
      (id, _) =>
          !widget.active.containsKey(id) ||
          (widget.history[id]?.length ?? 0) < 2,
    );
    for (final id in _pinned.keys.toList()) {
      final steps = widget.history[id]!;
      _pinned[id] = steps[_position(id, steps)];
    }
  }

  void _showStep(String id, int index) {
    final steps = widget.history[id];
    if (steps == null || index < 0 || index >= steps.length) return;
    setState(() {
      if (index == steps.length - 1) {
        _pinned.remove(id);
      } else {
        _pinned[id] = steps[index];
      }
    });
  }

  Widget _arrow(String label, IconData icon, VoidCallback? onTap) => Semantics(
    label: label,
    button: true,
    enabled: onTap != null,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(9),
      child: SizedBox(
        width: 30,
        height: 25,
        child: Icon(
          icon,
          size: 17,
          color: onTap == null ? muted.withValues(alpha: 0.45) : widget.accent,
        ),
      ),
    ),
  );

  Widget _steps(String id, int index, int count) {
    final live = index == count - 1;
    return Material(
      color: widget.accent.withValues(alpha: 0.09),
      borderRadius: BorderRadius.circular(9),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _arrow(
            'Предыдущий шаг',
            Icons.arrow_back_rounded,
            index > 0 ? () => _showStep(id, index - 1) : null,
          ),
          Semantics(
            label: live ? 'Последний шаг' : 'К последнему шагу',
            button: !live,
            child: InkWell(
              onTap: live ? null : () => _showStep(id, count - 1),
              child: SizedBox(
                width: 46,
                height: 25,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${index + 1}/$count',
                    style: TextStyle(
                      color: live ? widget.accent : widget.colors.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ),
          _arrow(
            'Следующий шаг',
            Icons.arrow_forward_rounded,
            live ? null : () => _showStep(id, index + 1),
          ),
        ],
      ),
    );
  }

  Widget _message(
    BuildContext context,
    String id,
    CodexEvent? event,
    String progress,
  ) {
    final body = SingleChildScrollView(
      key: ValueKey((id, event?.at, progress)),
      primary: false,
      padding: const EdgeInsets.only(right: 8),
      child: Text(
        progress.isEmpty ? 'Жду обновления от Codex…' : progress,
        style: TextStyle(
          fontSize: 13,
          height: 1.25,
          color: progress.isEmpty ? muted : widget.colors.text,
        ),
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return body;
    return ClipRect(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 190),
        reverseDuration: const Duration(milliseconds: 125),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          fit: StackFit.expand,
          children: [
            for (final old in previous) IgnorePointer(child: old),
            ?current,
          ],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.14),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: body,
      ),
    );
  }

  int _seconds(DateTime at) {
    final seconds = widget.now.difference(at).inSeconds;
    return seconds < 0 ? 0 : seconds;
  }

  String _elapsed(DateTime start) {
    final seconds = _seconds(start);
    String digits(int n) => n.toString().padLeft(2, '0');
    final hours = seconds ~/ 3600;
    final prefix = hours > 0 ? '$hours:' : '';
    return '$prefix${digits(seconds ~/ 60 % 60)}:${digits(seconds % 60)}';
  }

  String _age(DateTime at) {
    final seconds = _seconds(at);
    if (seconds < 5) return 'только что';
    if (seconds < 60) return '$seconds с назад';
    if (seconds < 3600) return '${seconds ~/ 60} мин назад';
    return '${seconds ~/ 3600} ч назад';
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.active.keys.toList(growable: false);
    if (ids.isEmpty) return const SizedBox.shrink();
    final id = widget.active.containsKey(selected) ? selected! : ids.first;
    final index = ids.indexOf(id);
    final steps = widget.history[id] ?? const <CodexEvent>[];
    final step = _position(id, steps);
    final event = steps.isEmpty ? widget.details[id] : steps[step];
    final progress = event?.progress?.trim() ?? '';
    final project =
        (event?.project ?? widget.details[id]?.project)?.trim() ?? '';
    final thread =
        widget.threadFor?.call(id) ??
        event?.threadId ??
        widget.details[id]?.threadId;
    final at = event?.at;
    final accent = widget.accent;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.12,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 24,
            child: Row(
              children: [
                Icon(Icons.terminal_rounded, color: accent, size: 19),
                const SizedBox(width: 7),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Codex работает',
                      style: TextStyle(
                        color: widget.colors.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (thread != null)
                  CodexThreadButton(threadId: thread, color: accent),
                if (ids.length > 1) ...[
                  const SizedBox(width: 6),
                  Semantics(
                    label: 'Следующая задача',
                    button: true,
                    child: Material(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => setState(
                          () => selected = ids[(index + 1) % ids.length],
                        ),
                        child: SizedBox(
                          width: 60,
                          height: 24,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${index + 1}/${ids.length}',
                                  style: TextStyle(color: accent, fontSize: 12),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 78),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _elapsed(widget.active[id]!),
                      style: TextStyle(
                        fontSize: 14,
                        color: accent,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 21,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    project.isEmpty ? 'Codex Desktop' : project,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (at != null && progress.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(_age(at), style: TextStyle(color: muted, fontSize: 11)),
                ],
              ],
            ),
          ),
          Expanded(child: _message(context, id, event, progress)),
          const SizedBox(height: 3),
          SizedBox(
            height: 25,
            child: Row(
              children: [
                if (steps.length > 1) ...[
                  _steps(id, step, steps.length),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    ids.length > 1 && steps.length <= 1
                        ? 'Активных запросов: ${ids.length}'
                        : (step == steps.length - 1 &&
                                      widget.details[id]?.action != progress
                                  ? widget.details[id]?.action
                                  : null) ??
                              (steps.length > 1
                                  ? (step == steps.length - 1
                                        ? 'Сейчас'
                                        : 'История')
                                  : 'Задача в работе'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 96,
                  child: FittedBox(
                    alignment: Alignment.centerRight,
                    fit: BoxFit.scaleDown,
                    child: widget.source,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
