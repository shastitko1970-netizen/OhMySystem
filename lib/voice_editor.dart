import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';

import 'l10n.dart';

String keyName(String key) => switch (key) {
  'Mouse4' => tr('Мышь 4', 'Mouse 4'),
  'Mouse5' => tr('Мышь 5', 'Mouse 5'),
  '' => tr('Выкл.', 'Off'),
  _ => key,
};

class ShortcutEditor extends StatefulWidget {
  const ShortcutEditor({
    super.key,
    required this.value,
    required this.other,
    required this.onSave,
    required this.defaultKey,
    required this.accent,
  });
  final String value, other, defaultKey;
  final ValueChanged<String> onSave;
  final Color accent;
  @override
  State<ShortcutEditor> createState() => _ShortcutState();
}

class _ShortcutState extends State<ShortcutEditor> {
  bool edit = false;
  String hint = '';
  final focus = FocusNode();
  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void assign(String key) {
    if (key.isNotEmpty && key == widget.other) {
      setState(
        () => hint = tr(
          'Уже назначено другому действию',
          'Already assigned to the other action',
        ),
      );
      return;
    }
    setState(() {
      edit = false;
      hint = '';
    });
    focus.unfocus();
    widget.onSave(key);
  }

  KeyEventResult listen(FocusNode node, KeyEvent e) {
    if (!edit || e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      setState(() => edit = false);
      return KeyEventResult.handled;
    }
    final keyboard = HardwareKeyboard.instance;
    final mods = [
      if (keyboard.isControlPressed) 'Ctrl',
      if (keyboard.isAltPressed) 'Alt',
      if (keyboard.isShiftPressed) 'Shift',
      if (keyboard.isMetaPressed) 'Win',
    ];
    final code = e.physicalKey.usbHidUsage;
    final name = code >= 0x70004 && code <= 0x7001d
        ? String.fromCharCode(65 + code - 0x70004)
        : k == LogicalKeyboardKey.space
        ? 'Space'
        : k.keyLabel.replaceAll(' ', '');
    if (RegExp(r'^(Control|Shift|Alt|Meta)').hasMatch(name))
      return KeyEventResult.handled;
    if (RegExp(r'^(F1[3-9]|F2[0-4]|Pause|ScrollLock)$').hasMatch(name) ||
        (mods.isNotEmpty &&
            RegExp(
              r'^([A-Z0-9]|Space|Enter|Tab|Insert|Home|End|PageUp|PageDown|F[1-9]|F10|F11)$',
            ).hasMatch(name))) {
      assign([...mods, name].join('+'));
    } else {
      setState(
        () => hint = tr(
          'Добавьте Ctrl, Alt или Shift к клавише',
          'Use a key with Ctrl, Alt or Shift',
        ),
      );
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    Widget pill(String title, VoidCallback onTap, {bool chosen = false}) =>
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: chosen
                ? widget.accent
                : DefaultTextStyle.of(context).style.color,
            backgroundColor: widget.accent.withValues(
              alpha: chosen ? .16 : .06,
            ),
            minimumSize: const Size(35, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 10),
          ),
          onPressed: onTap,
          child: Text(title, style: const TextStyle(fontSize: 12)),
        );
    return Focus(
      focusNode: focus,
      onKeyEvent: listen,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (!edit) return;
          if (e.buttons == kBackMouseButton) assign('Mouse4');
          if (e.buttons == kForwardMouseButton) assign('Mouse5');
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: [
                pill(
                  edit
                      ? tr('Нажмите клавиши…', 'Press keys…')
                      : keyName(widget.value),
                  () {
                    setState(() {
                      edit = !edit;
                      hint = '';
                    });
                    if (edit) focus.requestFocus();
                  },
                  chosen: true,
                ),
                for (final key in ['Mouse4', 'Mouse5'])
                  pill(
                    keyName(key),
                    () => assign(key),
                    chosen: widget.value == key,
                  ),
                if (edit) ...[
                  pill(widget.defaultKey, () => assign(widget.defaultKey)),
                  pill(keyName(''), () => assign('')),
                ],
              ],
            ),
            if (edit)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text(
                  hint.isNotEmpty
                      ? hint
                      : tr(
                          'Нажмите сочетание или боковую кнопку в этой области. Esc — отмена.',
                          'Press a shortcut or side button here. Esc cancels.',
                        ),
                  style: TextStyle(fontSize: 12, color: widget.accent),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class VoiceDictionary extends StatefulWidget {
  const VoiceDictionary({
    super.key,
    required this.initial,
    required this.onSave,
  });
  final String initial;
  final ValueChanged<String> onSave;
  @override
  State<VoiceDictionary> createState() => _DictionaryState();
}

class _DictionaryState extends State<VoiceDictionary> {
  late final field = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      TextField(
        controller: field,
        maxLength: 3000,
        minLines: 2,
        maxLines: 5,
        style: const TextStyle(fontSize: 13),
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          hintText: tr(
            'оу май систем = Oh My System\nтайни аср = TinyASR',
            'oh my system = Oh My System\ntiny asr = TinyASR',
          ),
          filled: true,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      TextButton(
        onPressed: field.text == widget.initial
            ? null
            : () => widget.onSave(field.text),
        child: Text(tr('Сохранить словарь', 'Save dictionary')),
      ),
    ],
  );
}
