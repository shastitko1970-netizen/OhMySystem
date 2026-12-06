import 'l10n.dart';

import 'package:material_ui/material_ui.dart';

import 'media_panel.dart';
import 'preferences.dart';
import 'oms_theme.dart';

/// A shortcut to an activity left running on another tab.
class ActivityChip extends StatelessWidget {
  const ActivityChip({
    super.key,
    required this.colors,
    required this.label,
    required this.text,
    required this.icon,
    required this.onTap,
  });
  final IslandColors colors;
  final String label, text;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    value: text,
    excludeSemantics: true,
    onTap: onTap,
    child: Material(
      color: OmsTheme(colors).selected,
      borderRadius: OmsTheme.controlRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: OmsTheme.controlRadius,
        overlayColor: OmsTheme(colors).overlay(colors.text),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 15, color: colors.accent),
                  const SizedBox(width: 5),
                  Text(
                    text,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Shared media session, so compact controls never race a second poller.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({
    super.key,
    required this.controller,
    required this.colors,
    required this.onOpen,
    required this.compact,
  });
  final MediaController controller;
  final IslandColors colors;
  final VoidCallback onOpen;
  final bool compact;

  Widget action(String method, IconData icon, String label) {
    final enabled =
        controller.track?[method == 'toggle' ? 'canToggle' : 'canNext'] == true;
    return Semantics(
      label: label,
      button: true,
      enabled: enabled,
      child: InkWell(
        key: ValueKey('mini-$method'),
        borderRadius: BorderRadius.circular(16),
        onTap: enabled ? () => controller.request(method) : null,
        child: SizedBox.square(
          dimension: 32,
          child: Icon(
            icon,
            size: 20,
            color: enabled ? colors.text : colors.muted.withValues(alpha: .45),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = controller.track;
    if (track == null) return const SizedBox.shrink();
    final playing = track['playing'] == true;
    final name = track['title'];
    final title = name is String && name.trim().isNotEmpty
        ? name.trim()
        : tr('Плеер', 'Player');
    final duration = track['duration'];
    final position = track['position'];
    final fraction =
        duration is num &&
            duration.isFinite &&
            duration > 0 &&
            position is num &&
            position.isFinite
        ? (position / duration).clamp(0.0, 1.0)
        : null;
    return Material(
      color: compact ? Colors.transparent : OmsTheme(colors).card,
      borderRadius: OmsTheme.cardRadius,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              label: tr('Открыть плеер', 'Open player'),
              value: title,
              button: true,
              child: InkWell(
                key: const ValueKey('mini-open'),
                borderRadius: BorderRadius.circular(16),
                onTap: onOpen,
                child: Row(
                  children: [
                    const SizedBox(width: 5),
                    SizedBox.square(
                      dimension: 24,
                      child: Stack(
                        children: [
                          MediaArtwork(
                            track: track,
                            accent: colors.accent,
                            size: 24,
                          ),
                          if (fraction != null)
                            Positioned(
                              bottom: 0,
                              left: 1,
                              right: 1,
                              child: LinearProgressIndicator(
                                minHeight: 2,
                                value: fraction,
                                backgroundColor: Colors.black45,
                                color: colors.accent,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: colors.text,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          action(
            'toggle',
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            playing
                ? tr('Приостановить музыку', 'Pause music')
                : tr('Продолжить музыку', 'Resume music'),
          ),
          if (track['canNext'] == true)
            action(
              'next',
              Icons.skip_next_rounded,
              tr('Следующий трек', 'Next track'),
            ),
        ],
      ),
    );
  }
}
