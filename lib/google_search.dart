import 'optical.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'google_api.dart';
import 'launcher.dart';
import 'l10n.dart';
import 'preferences.dart';
import 'codex_thread.dart';

GooglePart? googleCommand(String id) =>
    GooglePart.values.where((p) => id == 'service:${p.name}').firstOrNull;

Future<Object?> googleLookup(GoogleApi api, List args) async {
  final part = GooglePart.values.byName(args[0]);
  if (!api.has(part)) return null;
  final q = args[1] as String;
  if (args.length == 3) {
    if (part != GooglePart.gmail || !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(q))
      return null;
    final data = await api.request(part, '/gmail/v1/users/me/threads/$q', {
      'format': 'full',
      'fields': 'messages(payload,snippet)',
    });
    return [
      for (final m in data['messages'])
        '${mailHeader(m, "From")}\n${plainMail(m["payload"]).trim().isEmpty ? m["snippet"] : plainMail(m["payload"])}',
    ].join('\n\n').takeText(60000);
  }
  final account = api.account;
  final rows = await api.list(part, q);
  if (api.account != account || !api.has(part)) return null;
  return rows.map((m) {
    final msg = part == GooglePart.gmail ? m['messages'].last : null;
    final raw =
        m['start']?['dateTime'] ??
        m['start']?['date'] ??
        m['modifiedTime'] ??
        '';
    final date =
        DateTime.tryParse(raw)?.toLocal().toString().split('.').first ?? raw;
    return {
      'id': m['id'],
      'title': msg != null
          ? mailHeader(msg, 'Subject')
          : m['name'] ?? m['summary'] ?? '—',
      'sub': msg != null ? mailHeader(msg, 'From') : date,
      'body': msg != null
          ? msg['snippet'] ?? ''
          : [
              m['location'],
              m['description'],
              m['webViewLink'],
            ].whereType<String>().join('\n').takeText(4000),
      'url': msg != null
          ? 'https://mail.google.com/mail/u/?authuser=${Uri.encodeQueryComponent(account)}#all/${m["id"]}'
          : m['htmlLink'] ?? m['webViewLink'] ?? '',
    };
  }).toList();
}

extension on String {
  String takeText(int n) => length <= n ? this : substring(0, n);
}

class GoogleSearch extends StatefulWidget {
  const GoogleSearch(
    this.initial,
    this.c,
    this.back,
    this.settings, {
    this.command,
    super.key,
  });
  final ValueChanged<String>? command;
  final GooglePart initial;
  final IslandColors c;
  final VoidCallback back;
  final ValueChanged<GooglePart> settings;
  @override
  State<GoogleSearch> createState() => _GoogleSearchState();
}

class _GoogleSearchState extends State<GoogleSearch> {
  late GooglePart part = widget.initial;
  final input = TextEditingController(),
      focus = FocusNode(),
      scroll = ScrollController();
  Timer? delay;
  int serial = 0, index = 0;
  bool loading = true, error = false;
  List<Map> rows = [];
  String? full;
  Map? get row => rows.elementAtOrNull(index);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    serial++;
    delay?.cancel();
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void load({bool typing = false}) {
    final n = ++serial;
    delay?.cancel();
    setState(() {
      index = 0;
      rows = [];
      full = null;
      loading = true;
      error = false;
    });
    delay = Timer(Duration(milliseconds: typing ? 380 : 0), () async {
      try {
        final data = await LauncherController.channel.invokeListMethod<dynamic>(
          'google',
          [part.name, input.text.trim()],
        );
        if (!mounted || n != serial) return;
        setState(() {
          error = data == null;
          rows = data?.cast<Map>() ?? [];
          loading = false;
        });
      } catch (_) {
        if (mounted && n == serial)
          setState(() {
            error = true;
            loading = false;
          });
      }
    });
  }

  void change(GooglePart p) {
    part = p;
    input.clear();
    load();
    focus.requestFocus();
  }

  void select(int i) {
    if (rows.isEmpty) return;
    serial++;
    setState(() {
      index = i % rows.length;
      full = null;
      loading = false;
      error = false;
    });
    focus.requestFocus();
    if (scroll.hasClients) {
      final s = scroll.position;
      scroll.jumpTo(
        (index * 56.0 - s.viewportDimension / 2 + 28).clamp(
          0.0,
          s.maxScrollExtent,
        ),
      );
    }
  }

  Future<void> open({bool web = false}) async {
    final item = row;
    if (item == null || loading) return;
    final n = ++serial;
    try {
      if (part == GooglePart.gmail && !web) {
        setState(() {
          loading = true;
          error = false;
        });
        final result = await LauncherController.channel.invokeMethod<String>(
          'google',
          [part.name, item['id'], true],
        );
        if (n != serial || !mounted) return;
        setState(() {
          full = result;
          loading = false;
          error = result == null;
        });
      } else {
        final uri = Uri.parse(item['url']);
        if (uri.scheme != 'https' ||
            !uri.host.endsWith('.google.com') ||
            uri.userInfo.isNotEmpty)
          throw const FormatException();
        await openCodexWebLink(uri);
      }
    } catch (_) {
      if (mounted && n == serial)
        setState(() {
          error = true;
          loading = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final hint = switch (part) {
      GooglePart.gmail => tr(
        'Непрочитанные · поиск по почте',
        'Unread · search mail',
        'Непрочитані · пошук пошти',
      ),
      GooglePart.drive => tr(
        'Недавние · поиск по имени',
        'Recent · search by name',
        'Нещодавні · пошук за назвою',
      ),
      GooglePart.calendar => tr(
        'Ближайшие · поиск событий',
        'Upcoming · search events',
        'Найближчі · пошук подій',
      ),
    };
    return OpticalSurface(c,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): widget.back,
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              select(index + 1),
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              select(index - 1),
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () =>
              open(web: true),
          for (final p in GooglePart.values)
            SingleActivator(
              [
                LogicalKeyboardKey.digit1,
                LogicalKeyboardKey.digit2,
                LogicalKeyboardKey.digit3,
              ][p.index],
              control: true,
            ): () =>
                change(p),
        },
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: widget.back,
                  icon: Icon(Icons.arrow_back, color: c.text),
                ),
                for (final p in GooglePart.values)
                  TextButton(
                    onPressed: () => change(p),
                    style: TextButton.styleFrom(
                      backgroundColor: p == part
                          ? c.accent.withValues(alpha: .14)
                          : null,
                      foregroundColor: p == part ? c.accent : c.muted,
                    ),
                    child: Text(p.title),
                  ),
                const Spacer(),
                IconButton(
                  onPressed: () => load(),
                  icon: Icon(Icons.refresh, color: c.muted),
                ),
                IconButton(
                  onPressed: () => widget.settings(part),
                  icon: Icon(Icons.tune, color: c.muted),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TextField(
                controller: input,
                focusNode: focus,
                autofocus: true,
                onChanged: (_) => load(typing: true),
                onSubmitted: (_) {
                  focus.requestFocus();
                  open();
                },
                style: TextStyle(color: c.text),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: hint,
                  hintStyle: TextStyle(color: c.muted),
                  border: InputBorder.none,
                ),
              ),
            ),
            if (loading)
              LinearProgressIndicator(minHeight: 2, color: c.accent)
            else
              const Divider(height: 2),
            if (error)
              TextButton(
                onPressed: () => widget.settings(part),
                child: Text(
                  tr(
                    'Ошибка загрузки · проверить подключение Google',
                    'Load failed · check Google connection',
                    'Помилка завантаження · перевірити підключення Google',
                  ),
                ),
              ),
            Expanded(
              child: rows.isEmpty
                  ? Center(
                      child: Text(
                        loading || error
                            ? ''
                            : tr(
                                'Нет результатов',
                                'No results',
                                'Немає результатів',
                              ),
                        style: TextStyle(color: c.muted),
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: ListView.builder(
                            controller: scroll,
                            itemExtent: 56,
                            itemCount: rows.length,
                            itemBuilder: (_, i) => InkWell(
                              onTap: () => select(i),
                              onDoubleTap: () => open(),
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: i == index
                                      ? c.accent.withValues(alpha: .13)
                                      : null,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rows[i]['title'],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.text,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      rows[i]['sub'],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.muted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: SingleChildScrollView(
                            key: ValueKey(row!['id']),
                            padding: const EdgeInsets.all(16),
                            child: SelectableText(
                              '${row!["title"]}\n${row!["sub"]}\n\n${full ?? row!["body"]}',
                              style: TextStyle(color: c.text, height: 1.45),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
            const Divider(height: 1),
            Row(
              children: [
                const SizedBox(width: 12),
                Text(
                  'Ctrl 1–3   ·   ↑ ↓   ·   Esc',
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
                const Spacer(),
                if (widget.command != null && row != null)
                  IconButton(
                    tooltip: tr(
                      'В конструктор команд',
                      'Use in command builder',
                      'У конструктор команд',
                    ),
                    icon: Icon(
                      Icons.auto_awesome_outlined,
                      color: c.accent,
                      size: 18,
                    ),
                    onPressed: () => widget.command!(
                      '${row!["title"]}\n${row!["sub"]}\n\n${full ?? row!["body"]}',
                    ),
                  ),
                if (part == GooglePart.gmail)
                  TextButton(
                    onPressed: row == null ? null : () => open(),
                    child: Text(tr('Читать ↵', 'Read ↵', 'Читати ↵')),
                  ),
                TextButton(
                  onPressed: row == null ? null : () => open(web: true),
                  child: Text(tr('В браузере ↗', 'Browser ↗', 'У браузері ↗')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
