import 'window_switcher.dart';
import 'telegram.dart';
import 'telegram_panel.dart';
import 'live_drop.dart';
import 'voice.dart';
import 'ai_actions.dart';
import 'voice_strip.dart';
import 'launcher.dart';
import 'connections.dart';
import 'launcher_custom.dart';
import 'launcher_layout.dart';
import 'aside_cli.dart';
import 'palette.dart';
import 'palette_process.dart';
import 'agents.dart';
import 'l10n.dart';

import 'dart:async';
import 'dart:io' show Process, Platform, pid;

import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';

import 'spotify_panel.dart';
import 'island_storage.dart';
import 'notebook.dart';
import 'system_events.dart';
import 'settings_panel.dart';
import 'codex_markdown.dart';
import 'codex_thread.dart';
import 'workspace.dart';
import 'google_panel.dart';
import 'google_api.dart';
import 'google_search.dart';
import 'widget_layout.dart';
import 'widget_tiles.dart';
import 'history_store.dart';
import 'clipboard_history.dart';
import 'session_board.dart';
import 'pocket.dart';
import 'codex_activity.dart';
import 'activity_card.dart';
import 'island_tabs.dart';
import 'appearance.dart';
import 'preferences.dart';
import 'oms_theme.dart';
import 'codex_events.dart';
import 'desktop.dart';
import 'focus_timer.dart';
import 'mascot.dart';
import 'agent_quota.dart';
import 'media_panel.dart';
import 'live_activities.dart';

@pragma('vm:entry-point')
void launcherMain() => startPalette();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache
    ..maximumSizeBytes = 24 * 1024 * 1024
    ..maximumSize = 128;
  final loadPreferences = IslandPreferences.load();
  await IslandStorage.instance.initialize();
  final preferences = await loadPreferences;
  runApp(
    IslandApp(
      events: codexEvents(),
      activity: desktopActivity,
      preferences: preferences,
      save: (value) => value.save(),
    ),
  );
}

class IslandApp extends StatelessWidget {
  const IslandApp({
    super.key,
    required this.events,
    this.preferences = const IslandPreferences(),
    this.activity,
    this.launchThread = openCodexThread,
    this.gameCheck = gameInForeground,
    this.save,
  });
  final IslandPreferences preferences;
  final Future<void> Function(IslandPreferences)? save;
  final Stream<CodexEvent> events;
  final Future<void> Function(Uri) launchThread;
  final bool Function() gameCheck;
  final Stream<CodexEvent> Function()? activity;
  @override
  Widget build(BuildContext context) => MaterialApp(
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('en'), Locale('uk'), Locale('ru')],
    debugShowCheckedModeBanner: false,
    theme: OmsTheme(preferences.colors).build(),
    home: Island(
      events: events,
      activity: activity,
      launchThread: launchThread,
      gameCheck: gameCheck,
      preferences: preferences,
      save: save,
    ),
  );
}

class Island extends StatefulWidget {
  const Island({
    super.key,
    required this.events,
    required this.preferences,
    this.activity,
    this.launchThread = openCodexThread,
    this.gameCheck = gameInForeground,
    required this.save,
  });
  final IslandPreferences preferences;
  final Future<void> Function(IslandPreferences)? save;
  final Stream<CodexEvent> events;
  final Future<void> Function(Uri) launchThread;
  final bool Function() gameCheck;
  final Stream<CodexEvent> Function()? activity;
  @override
  State<Island> createState() => _IslandState();
}

class _IslandState extends State<Island> with TickerProviderStateMixin {
  late final motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 390),
    reverseDuration: const Duration(milliseconds: 320),
  );
  late final progress = CurvedAnimation(
    parent: motion,
    curve: const Cubic(0.36, 0.02, 0.21, 1),
  );
  late final sleep = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 820),
    reverseDuration: const Duration(milliseconds: 510),
  );
  late final sheet = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 340),
  );
  late final notice = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    reverseDuration: const Duration(milliseconds: 360),
  );
  AnimationController _liveMotion() => AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  late final musicMotion = _liveMotion();
  late final focusMotion = _liveMotion();
  late final shelfMotion = _liveMotion();
  late final movement = Listenable.merge([
    progress,
    hud,
    sleep,
    notice,
    musicMotion,
    focusMotion,
    shelfMotion,
  ]);
  final playback = MediaController();
  bool get focusLive =>
      timer.running || timer.remaining != Duration(minutes: timer.minutes);
  bool get showFocus => (codex || media) && focusLive;
  bool get showMusic => !media && playback.track != null;
  bool get showTask =>
      !codex &&
      (busy || unread) &&
      (media ||
          focusLive ||
          showMusic ||
          journal.threadFor(currentTask) != null);
  double get musicWidth =>
      Curves.easeInOutCubic.transform(musicMotion.value) * 104;
  double get focusWidth =>
      Curves.easeInOutCubic.transform(focusMotion.value) * 76;
  double get pinWidth => 36.0 * prefs.pins.length;
  // Keep controls full size whenever there is room. At the smallest
  // desktop width the activity scales as one unit so side pins stay usable.
  double islandWidth = 500;
  bool get hasSidePins =>
      prefs.horizontal && prefs.pins.isNotEmpty && islandWidth >= 500;
  double get coreWidth =>
      (islandWidth - (hasSidePins ? 120 : 0)).clamp(380.0, 500.0);
  double get portraitWidth => 64 + (coreWidth - 380) * (56 / 120);
  double get sideWidth => hasSidePins
      ? pinnedSideWidth(prefs.pins.length, islandWidth - coreWidth + 380)
      : 0;
  double get expandedWidth => coreWidth + sideWidth;
  double faceX(double width) =>
      width / 2 -
      40 +
      idleInset * .30 * (1 - progress.value) -
      extraWidth / 2 +
      (40 - expandedWidth / 2 + (portraitWidth + 8) / 2 +
          (prefs.pinsOnLeft ? sideWidth : 0)) * progress.value;
  double get faceY => 20 + 80 * progress.value;
  double get pinnedHeight => prefs.pins.isEmpty || sideWidth > 0
      ? 0
      : prefs.pins.length == 3
      ? 118
      : 158;
  double get messageWidth =>
      (panelWidth - 156 - pinWidth - musicWidth - focusWidth).clamp(0.0, 264.0);
  // Keep the compact clock and mascot close without moving the hit targets.
  double get idleInset =>
      !busy &&
          !unread &&
          !telegramPeekVisible &&
          !timer.running &&
          !timer.done &&
          powerDue == null &&
          googleReminder.value.isEmpty &&
          banner == 0 &&
          musicWidth == 0 &&
          focusWidth == 0 &&
          pinWidth == 0
      ? 20
      : 0;
  double get extraWidth => telegramPeekVisible
      ? (islandWidth - 156).clamp(0.0, 202.0) * (1 - progress.value)
      : (musicWidth + focusWidth + pinWidth) * (1 - progress.value) +
            messageWidth * banner;
  double get shelfHeight =>
      Curves.easeInOutCubic.transform(shelfMotion.value) * 44;

  void syncActivities() {
    void target(AnimationController c, bool visible) {
      if (reduced) {
        if (c.value != (visible ? 1 : 0)) c.value = visible ? 1 : 0;
      } else if (visible != c.isForwardOrCompleted) {
        if (visible) {
          c.forward();
        } else {
          c.reverse();
        }
      }
    }

    target(musicMotion, playback.track != null);
    target(focusMotion, (busy || unread) && focusLive);
    target(shelfMotion, showFocus || showMusic || showTask);
  }

  void changeActivities(VoidCallback update) {
    setState(update);
    syncActivities();
  }

  void selectActivity(int i) {
    if (!expanded) toggle();
    changeActivities(() {
      media = i == 2;
      codex = i == 1;
      if (codex) unread = false;
    });
  }

  (Object?, Object?, Object?)? lastTrack;
  (Object?, Object?, Object?, Object?, Object?, bool)? _mediaSnapshot;
  bool game = false;
  bool get gameDrop => prefs.gameDrop || prefs.autoGameDrop && game;
  bool get video => playback.track?['video'] == true;
  int tgSerial = 0, tgCount = 0, tgStart = 0;
  int? tgMessage;
  bool tgAlert = false;
  bool get telegramPeekVisible => tgAlert && prefs.telegramPeek && !gameDrop;
  String tgPreview = '';
  void openTelegram([int id = 0, int? message]) {
    tgStart = id;
    tgMessage = message;
    telegram.dismiss();
    openSettings(10);
  }

  void telegramChanged() {
    if (!mounted) return;
    final fresh = tgSerial != telegram.alertSerial;
    final alert = telegram.alertChat != null;
    final count = telegram.unread;
    final item = telegram.chats[telegram.alertChat];
    final preview = alert && telegram.reveal
        ? '${item?["title"] ?? "Telegram"} · ${telegramText(telegram.alertItem)}'
        : tr('Новое сообщение', 'New message', 'Нове повідомлення');
    if (!fresh && tgAlert == alert && tgCount == count && preview == tgPreview)
      return;
    setState(() {
      tgSerial = telegram.alertSerial;
      tgAlert = alert;
      tgCount = count;
      tgPreview = preview;
      if (fresh) {
        react(MascotEvent.telegram);
        if (telegramPeekVisible && !editor && !expanded) peek();
      }
    });
    resize();
  }

  bool get playing => playback.track?['playing'] == true;
  void playbackChanged() {
    if (!mounted) return;
    final track = playback.track;
    // Progress and transport state have their own listeners in the player.
    final snapshot = (
      track?['sessionId'],
      track?['artist'],
      track?['title'],
      track?['artworkId'],
      track?['playing'],
      playback.error,
    );
    if (snapshot == _mediaSnapshot) return;
    _mediaSnapshot = snapshot;
    final current = track != null && playing
        ? (track['sessionId'], track['artist'], track['title'])
        : null;
    changeActivities(() {
      // Position, artwork and an occasional failed poll are not new songs.
      if (playback.error || current == lastTrack) return;
      if (current != null) {
        if (!expanded && sleep.isDismissed && lastTrack == null) arm();
        if (prefs.trackPeek &&
            lastTrack != null &&
            !expanded &&
            !editor &&
            sleep.isCompleted) {
          peek();
        }
        react(video ? MascotEvent.video : MascotEvent.track);
      } else if (track != null) {
        react(MascotEvent.pause);
      }
      lastTrack = current;
    });
  }

  double get sheetT => Curves.easeInOutCubicEmphasized.transform(sheet.value);
  double get banner =>
      Curves.easeInOutCubicEmphasized.transform(notice.value) *
      (1 - progress.value);
  Timer? hideComment;
  String snippet = '';
  final history = <String, List<CodexEvent>>{};
  List<CodexEvent> lastSteps = [];
  bool get reduced => MediaQuery.disableAnimationsOf(context);
  String? snippetId;
  bool doneNotice = false;
  void showComment(String message, String id, {bool done = false}) {
    if (!prefs.agentPeek || gameDrop) return;
    if (!done && doneNotice && !notice.isDismissed) return;
    if (!expanded && !editor) {
      peek();
    }
    snippetId = id;
    doneNotice = done;
    if (done) hideHud();
    snippet = message;
    hideComment?.cancel();
    if (reduced) {
      notice.value = 1;
    } else {
      notice.forward();
    }
    hideComment = Timer(const Duration(seconds: 7), () {
      if (reduced) {
        notice.value = 0;
      } else {
        notice.reverse();
      }
    });
  }

  void clearNotice() {
    hideComment?.cancel();
    if (notice.value > 0 || notice.isAnimating) {
      if (reduced) {
        notice.value = 0;
      } else {
        notice.reverse();
      }
    }
  }

  late IslandPreferences prefs = widget.preferences;
  late ThemeData surfaceTheme = OmsTheme(prefs.colors).build();
  OmsTheme get ui => OmsTheme(prefs.colors);
  Color get accent => prefs.colors.accent;
  Color get muted => prefs.colors.muted;
  Color get ink => prefs.colors.text;
  Color get onAccent =>
      accent.computeLuminance() > 0.179 ? Colors.black : Colors.white;
  final journal = SessionJournal();
  final pocket = Pocket();
  final shortcut = ValueNotifier<String>('');
  double panelWidth = 500;
  double get sheetWidth => settings
      ? 500
      : searching
      ? panelWidth.clamp(500.0, 680.0)
      : panelWidth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    islandWidth = MediaQuery.sizeOf(context).width.clamp(380.0, 816.0);
    panelWidth = islandWidth.clamp(500.0, 816.0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) resize();
    });
  }

  Future<bool> chooseShortcut(String binding, {bool persist = true}) async {
    try {
      final actual = await Desktop.channel.invokeMethod<String>(
        'setClipboardHotkey',
        binding,
      );
      if (!mounted || actual == null) return false;
      shortcut.value = actual;
      if (binding != 'auto' &&
          binding != 'Ctrl+Alt+V' &&
          actual.replaceAll(' ', '') != binding)
        return false;
      if (persist) configure(prefs.copyWith(clipboardShortcut: binding));
      return actual.isNotEmpty;
    } on Exception {
      return false;
    }
  }

  void openTile(TileKind kind) {
    if (kind == TileKind.dictation) {
      if (voice.active || voice.last.isEmpty) {
        openSettings(6);
      } else {
        unawaited(
          showSheet(false).then((_) {
            if (mounted && !voice.active) showVoiceReview();
          }),
        );
      }
      return;
    }
    if (kind == TileKind.projects) {
      section.value = 5;
      openWorkspace();
      return;
    }
    if (kind == TileKind.telegram) {
      openTelegram();
      return;
    }
    if (kind == TileKind.gmail ||
        kind == TileKind.drive ||
        kind == TileKind.agenda) {
      selectedGoogle = kind == TileKind.gmail
          ? GooglePart.gmail
          : kind == TileKind.drive
          ? GooglePart.drive
          : GooglePart.calendar;
      openSettings(9);
      return;
    }
    if (isUtilityTile(kind)) {
      openUtilityTile(kind);
      return;
    }
    if (kind == TileKind.music) {
      showSheet(true);
    } else if (kind == TileKind.focus) {
      showSheet(false).then((_) {
        if (mounted) selectActivity(0);
      });
    } else if (kind == TileKind.calendar || kind == TileKind.clock) {
      return;
    } else {
      section.value = switch (kind) {
        TileKind.files => 1,
        TileKind.notes => 2,
        TileKind.clipboard => 3,
        _ => 0,
      };
    }
  }

  late final clips = ClipboardHistory(
    store: widget.save == null ? null : HistoryStore('clipboard'),
    onPersistent: (value) {
      if (mounted) configure(prefs.copyWith(clipboardPersistent: value));
    },
    onOpen: () {
      if (!mounted) return;
      section.value = 3;
      openWorkspace();
      clipRequest.value++;
    },
    onEnabled: (enabled) {
      if (mounted) configure(prefs.copyWith(clipboardEnabled: enabled));
    },
  );
  final clipRequest = ValueNotifier<int>(0);
  final section = ValueNotifier<int>(0);
  bool deskOpen = false;
  String? completedId;
  bool hub = false, searching = false, pickingApp = false;
  int settingsPage = 0;
  final launcher = LauncherController();

  bool paletteShown = false, voiceNavigation = false;
  void openIsland({bool toggleIfOpen = false}) {
    final wasInLauncher = paletteShown;
    detached.close();
    if (editor) {
      unawaited(showSheet(false));
    } else if (!expanded || toggleIfOpen && !wasInLauncher) {
      toggle();
    }
  }
  void updateVoiceNavigation() {
    final navigating = voice.active && (paletteShown || editor);
    if (navigating == voiceNavigation) return;
    voiceNavigation = navigating;
    unawaited(voice.action(navigating ? 'navigate' : 'resumeKeys'));
  }

  final _paletteAiJobs = <int, OmsAi>{};

  Future<dynamic> handlePalette(MethodCall call) async {
    if (!mounted) return null;
    if (const {
      'apps',
      'running',
      'trayApps',
      'trayAppOpen',
      'windowAction',
      'phoneStatus',
      'icon',
      'files',
      'reveal',
      'launch',
    }.contains(call.method)) {
      return LauncherController.channel.invokeMethod<Object?>(
        call.method,
        call.arguments,
      );
    }
    if (call.method == 'presented' || call.method == 'dismissed') {
      paletteShown = call.method == 'presented';
      if (!paletteShown) {
        for (final job in _paletteAiJobs.values) {
          job.cancel();
        }
        _paletteAiJobs.clear();
      }
      updateVoiceNavigation();
      return true;
    }
    if (call.method.startsWith('ai')) {
      try {
        switch (call.method) {
          case 'aiAccount':
            return await OmsAi().account();
          case 'aiLogin':
            return await OmsAi().login();
          case 'aiModels':
            return await OmsAi().models();
          case 'aiCancel':
            _paletteAiJobs.remove(call.arguments)?.cancel();
            return true;
          case 'aiRun':
            if (call.arguments case [
              int id,
              String prompt,
              String model,
              String effort,
              String instructions,
            ]) {
              final job = OmsAi(instructions: instructions);
              _paletteAiJobs[id] = job;
              try {
                return await job.run(prompt, model: model, effort: effort);
              } finally {
                if (_paletteAiJobs[id] == job) _paletteAiJobs.remove(id);
              }
            }
            return null;
        }
      } catch (_) {
        return null;
      }
    }
    if (call.method == 'voiceQuery') return voice.search();
    if (call.method == 'openIsland') {
      openIsland();
      return true;
    }
    if (call.method == 'stopQuery' && voice.searching) {
      await voice.action('stop');
      return true;
    }
    if (call.method == 'cancelQuery') {
      voice.cancelSearch();
      return true;
    }
    if (call.method == 'trayBattery') {
      return SystemMonitor.channel.invokeMethod<Object?>('batteryReading');
    }
    if (call.method == 'launcherLayout' && call.arguments is Map) {
      configure(
        prefs.copyWith(launcherLayout: LauncherLayout.read(call.arguments)),
      );
      await writes;
      return true;
    }
    if (call.method == 'asideSearch') {
      return const AsideCli().search((call.arguments as String).trim());
    }
    if (call.method == 'asideHistory') {
      return (await const AsideCli().history(call.arguments as String))
          .characters
          .take(8000)
          .toString();
    }
    if (call.method == 'favorites') {
      final items = (call.arguments as List)
          .whereType<String>()
          .where((id) => id.isNotEmpty && id.length <= 2048)
          .toSet()
          .take(24)
          .toList();
      configure(prefs.copyWith(favorites: items));
      await writes;
      return true;
    }
    if (call.method == 'google')
      return googleLookup(await googleApi(), call.arguments as List);
    if (call.method == 'telegram')
      return telegram.handle(call.arguments as List);
    if (call.method == 'recipe') {
      final args = call.arguments as List;
      if (args.first == 'voice') return voice.original;
      if (args.first == 'thread')
        return journal.threadFor(journal.latestFor(Assistant.codex)?.id);
      if (args.first == 'note' &&
          args.last is String &&
          (args.last as String).trim().isNotEmpty) {
        await const NotebookStore().addVoice(args.last);
        return 'ok';
      }
      throw ArgumentError();
    }
    if (call.method == 'voiceOriginal') return voice.original;
    if (call.method == 'private' || call.method == 'copyPrivate') {
      final copy = call.method == 'copyPrivate';
      final id = call.arguments as String;
      final q = id.trim().toLowerCase();
      if (q.length < 2) return [];
      final permissions = await LauncherCustom.permissions();
      if (!mounted) return [];
      final rows = <List<String>>[];
      if (permissions.notes && (!copy || id.startsWith('note:'))) {
        for (final n in await const NotebookStore().load()) {
          if (rows.length >= 6) break;
          if (copy
              ? 'note:' + n.id == id
              : [
                  n.heading,
                  n.body,
                  n.link,
                ].any((s) => s.toLowerCase().contains(q))) {
            rows.add([
              'note:' + n.id,
              n.heading,
              n.isLink
                  ? n.link
                  : n.body.isEmpty
                  ? n.title
                  : n.body,
            ]);
          }
        }
      }
      if (mounted && permissions.clipboard && clips.enabled && !clips.paused) {
        final list = copy
            ? clips.items.where((e) => 'clip:' + e.id == id)
            : clips.search(q);
        for (final clip in list.where((e) => e.text.isNotEmpty).take(6)) {
          rows.add(['clip:' + clip.id, clip.title, clip.text]);
        }
      }
      if (copy) {
        if (rows.isEmpty) return false;
        await Clipboard.setData(ClipboardData(text: rows.first.last));
        return true;
      }
      return [
        for (final r in rows)
          [
            r[0],
            r[1].characters.take(95).toString(),
            r[2].characters.take(1200).toString(),
          ],
      ];
    }
    if (call.method == 'command') {
      final id = call.arguments as String;
      if (id.startsWith('power:')) return powerCommand(id);
      if (id == 'spotifyApp') return launcher.launch('spotifyDesktop');
      final e = commands(
        agentName,
        journal.latestFor(prefs.agent) != null,
      ).where((e) => e.id == id).firstOrNull;
      if (e == null) return false;
      if (id != "service:telegram" &&
          ConnectionService.fromId(id) != null &&
          !GooglePart.values.any((p) => id == 'service:${p.name}'))
        return runCommand(e);
      await Desktop.channel.invokeMethod<void>('restoreModule');
      if (!mounted) return false;
      if (!expanded) toggle();
      return runCommand(e);
    }
    return null;
  }

  late final detached = PaletteProcess(handlePalette);
  Future<void> openLauncher({
    bool pick = false,
    bool? attached,
    String? voiceSelection,
    bool tray = false,
  }) async {
    if (!pick) {
      try {
        final warm = detached.warm;
        final shown = warm || await Desktop.channel.invokeMethod<bool>('palette', 0) == true;
        if (shown &&
            expanded &&
            !editor &&
            (attached ?? prefs.launcherAttached))
          toggle(automatic: true);
        if (shown)
          await detached.toggle([
            uiLanguage,
            agentName,
            journal.latestFor(prefs.agent) != null,
            prefs.colors.toJson(),
            prefs.launcherSize,
            prefs.favorites,
            prefs.phoneCard,
            attached ?? prefs.launcherAttached,
            timer.running ? timer.deadline!.millisecondsSinceEpoch : null,
            timer.done
                ? tr('Готово', 'Done', 'Готово')
                : (timer.remaining != Duration(minutes: timer.minutes)
                      ? '${tr("Пауза", "Paused", "Пауза")} · ${timer.label}'
                      : tr('Не запущен', 'Not running', 'Не запущено')),
            prefs.launcherLayout.toJson(),
            pid,
            voiceSelection,
            {
              'edgeSize': tray && prefs.launcherEdgeSize == 0
                  ? 2
                  : prefs.launcherEdgeSize,
              'voiceOffset': voice.active && !voice.searching ? 54 : 0,
              'tray': tray,
            },
          ], rememberTarget: warm);
        if (shown) return;
      } on Exception {
        // Keep the embedded launcher available if the detached host cannot start.
      }
    }
    if (!mounted) return;
    if (searching && !pick) {
      closeLauncher();
      return;
    }
    pickingApp = pick;
    if (!expanded) toggle();
    showSheet(true, search: true);
  }

  void closeLauncher() {
    if (pickingApp) {
      openSettings(8);
      return;
    }
    showSheet(false).then((_) {
      if (mounted && expanded && !editor) toggle(automatic: true);
    });
  }

  Future<bool> runCommand(LauncherEntry e) async {
    if (pickingApp) {
      configure(prefs.copyWith(copilotApp: e.id));
      openSettings(8);
      return true;
    }
    if (e.id.startsWith('power:')) {
      if (searching) closeLauncher();
      return powerCommand(e.id);
    }
    final service = ConnectionService.fromId(e.id);
    if (service == ConnectionService.telegram) {
      openTelegram();
      return true;
    }
    if (service != null) {
      final google = GooglePart.values
          .where((p) => p.name == service.name)
          .firstOrNull;
      if (google != null) {
        selectedGoogle = google;
        launcher.remember(e.id);
        openSettings(9);
        return true;
      }
      try {
        await openCodexWebLink(service.landing);
        if (mounted) {
          launcher.remember(e.id);
          if (searching) closeLauncher();
        }
        return true;
      } on Exception {
        return false;
      }
    }
    if (e.group != CommandGroup.island) {
      if (!await launcher.launch(e.id)) return false;
      if (!mounted) return true;
      launcher.remember(e.id);
      if (searching) closeLauncher();
      return true;
    }
    launcher.remember(e.id);
    const sections = {
      'projects': 5,
      'sessions': 0,
      'files': 1,
      'notes': 2,
      'clipboard': 3,
      'widgets': 4,
    };
    if (sections[e.id] case final int index) {
      section.value = index;
      openWorkspace();
      if (index == 3) clipRequest.value++;
    } else if (e.id == 'switcher') {
      openSettings(11);
    } else if (e.id == 'spotify') {
      showSheet(true);
    } else if (e.id == 'spotifyApp') {
      return launcher.launch('spotifyDesktop');
    } else if (e.id == 'appearance') {
      showSheet(true, appearance: true);
    } else if (e.id == 'latest') {
      reviewTask(journal.latestFor(prefs.agent)?.id ?? currentTask ?? '');
    } else if (e.id == 'connections') {
      openSettings(9);
    } else if (e.id == 'voiceReview') {
      if (voice.active || voice.last.isEmpty) return false;
      if (editor) await showSheet(false);
      if (mounted && !voice.active) showVoiceReview();
    } else if (e.id == 'preferences' ||
        e.id == 'voice' ||
        e.id == 'shortcuts' ||
        e.id == 'updates') {
      openSettings(switch (e.id) {
        'voice' => 6,
        'shortcuts' => 8,
        'updates' => 7,
        _ => 8,
      });
    } else {
      await showSheet(false);
      if (!mounted || editor) return true;
      selectActivity(e.id == 'player' ? 2 : 0);
      if (e.id.startsWith('timer') && !timer.running) {
        final minutes = int.parse(e.id.substring(5));
        changeActivities(() {
          timer.reset(minutes);
          timer.toggle(DateTime.now());
          react(MascotEvent.focusStart);
        });
      }
    }
    return true;
  }

  bool get editor => searching || hub || spotify || settings || deskOpen;
  void openWorkspace() {
    if (!expanded) toggle();
    if (!deskOpen || sheet.status == AnimationStatus.reverse) {
      showSheet(true, workspace: true);
    } else {
      unawaited(Desktop.interactive(true));
    }
  }

  bool settings = false, hovering = false, settling = false;
  Future<void> writes = Future.value();
  Timer? powerTick;
  int? powerDue;
  bool powerBusy = false;
  String get countdown {
    final n = powerDue!;
    return '${n ~/ 60}:${(n % 60).toString().padLeft(2, '0')}';
  }

  Future<bool> powerCommand(String id) async {
    if (powerBusy) return false;
    final channel = LauncherController.channel;
    final minutes = int.tryParse(id.split(':').last);
    final entry =
        minutes != null &&
            minutes >= 1 &&
            minutes <= 1440 &&
            id == 'power:timer:$minutes'
        ? powerTimer(minutes)
        : commands(
            agentName,
            false,
          ).where((e) => e.id == id && id.startsWith('power:')).firstOrNull;
    if (entry == null) return false;
    powerBusy = true;
    try {
      if (id == 'power:cancel') {
        final active = powerDue != null;
        stopPower();
        await channel.invokeMethod(
          'powerInfo',
          active
              ? tr('Таймер отменён', 'Timer cancelled', 'Таймер скасовано')
              : tr(
                  'Нет активного таймера OMS',
                  'No active OMS timer',
                  'Немає активного таймера OMS',
                ),
        );
        return true;
      }
      final hint = minutes != null
          ? tr(
              'Заменит текущий таймер. Выход из OMS отменит отсчёт.',
              'Replaces any timer. Quitting OMS cancels it.',
              'Замінить таймер. Вихід з OMS скасує відлік.',
            )
          : tr(
              'Сохраните документы перед продолжением.',
              'Save your work before continuing.',
              'Збережіть документи перед продовженням.',
            );
      if (await channel.invokeMethod<bool>(
                'powerConfirm',
                '${entry.title}?\n\n$hint',
              ) !=
              true ||
          !mounted)
        return true;
      if (minutes == null) return await performPower(id);
      stopPower();
      if (expanded) toggle();
      setState(() => powerDue = minutes * 60);
      wake();
      powerTick = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (timer.tick < minutes * 60) {
          setState(() => powerDue = minutes * 60 - timer.tick);
          return;
        }
        stopPower();
        unawaited(performPower('power:off'));
      });
      return true;
    } finally {
      powerBusy = false;
    }
  }

  void stopPower() {
    powerTick?.cancel();
    setState(() => powerDue = null);
    wake();
  }

  Future<bool> performPower(String id) async {
    final channel = LauncherController.channel;
    try {
      final args = const {
        'power:off': ['/s', '/t', '0'],
        'power:restart': ['/r', '/t', '0'],
        'power:logout': ['/l'],
        'power:hibernate': ['/h'],
      }[id];
      if (args != null) {
        final r = await Process.run(
          '${Platform.environment["SystemRoot"]}\\System32\\shutdown.exe',
          args,
        );
        if (r.exitCode == 0) return true;
      } else if (await channel.invokeMethod<bool>('powerLocal', id) == true)
        return true;
    } on Exception {
      /* Show a localized failure below. */
    }
    await channel.invokeMethod(
      'powerInfo',
      tr(
        'Windows не выполнила команду. Проверьте параметры питания.',
        'Windows could not complete the command. Check power settings.',
        'Windows не виконала команду. Перевірте параметри живлення.',
      ),
    );
    return false;
  }

  Timer? idle;
  bool autoCollapsed = false, media = false, spotify = false;
  MascotSignal? mascotSignal;
  MascotEvent? deferredReaction;
  Timer? deferredReactionExpiry;
  int pocketCount = 0;

  // Transient sheets hide the face. Keep one salient reaction for the return
  // transition rather than replaying a queue of stale gestures.
  void react(MascotEvent event) {
    if (!editor) {
      mascotSignal = MascotSignal(event);
      return;
    }
    if (event.priority >= (deferredReaction?.priority ?? 0)) {
      deferredReaction = event;
      deferredReactionExpiry?.cancel();
      deferredReactionExpiry = Timer(const Duration(seconds: 8), () {
        if (deferredReaction != MascotEvent.started || !busy)
          deferredReaction = null;
      });
    }
  }

  void pocketChanged() {
    final next = pocket.items.length;
    if (next > pocketCount) setState(() => react(MascotEvent.file));
    pocketCount = next;
  }

  void wakeFromPointer() {
    if (drop > 0 && (!prefs.dropHover || gameDrop)) return;
    if (sleep.value > 0 && sleep.status != AnimationStatus.reverse) {
      setState(() => react(MascotEvent.wake));
    }
    wake();
  }

  StreamSubscription<CodexEvent>? activity;
  final metadataIds = <String>{}, hooks = <String>{}, finished = <String>{};
  bool statusOnly = false;
  String get agentName => prefs.agent.label;
  bool get external => prefs.agent != Assistant.codex;
  final lastSignal = ValueNotifier<DateTime?>(null);
  final background =
      <
        Assistant,
        ({AgentFeed? feed, StreamSubscription<CodexEvent> subscription})
      >{};
  void syncBackground({bool stop = false}) {
    final wanted = <Assistant>{
      if (!stop && widget.save != null) ...prefs.backgroundAgents,
    }..remove(prefs.agent);
    for (final a in background.keys.toList()) {
      if (wanted.contains(a)) continue;
      final reader = background.remove(a)!;
      reader.feed?.close();
      unawaited(reader.subscription.cancel());
      if (!stop) journal.detachAgent(a);
    }
    for (final a in wanted) {
      if (background.containsKey(a)) continue;
      final feed = a == Assistant.codex ? null : AgentFeed(a);
      final events =
          feed?.listen() ??
          (prefs.desktopStatus ? widget.activity?.call() : null);
      if (events == null) continue;
      background[a] = (
        feed: feed,
        subscription: events.listen((e) {
          if (mounted &&
              prefs.backgroundAgents.contains(a) &&
              prefs.agent != a &&
              e.quota == null &&
              Assistant.forTask(e.id) == a)
            journal.record(e);
        }),
      );
    }
  }

  AgentFeed? agentFeed;
  void monitor() {
    agentFeed?.close();
    agentFeed = null;
    activity?.cancel();
    activity = null;
    lastSignal.value = null;
    if (external) {
      if (widget.save != null)
        activity = (agentFeed = AgentFeed(
          prefs.agent,
        )).listen().listen(onCodex);
      return;
    }
    if (prefs.desktopStatus) {
      activity = widget.activity?.call().listen(onCodex);
    } else {
      active.removeWhere(
        (id, _) => metadataIds.contains(id) && !hooks.contains(id),
      );
      metadataIds.clear();
      journal.clear();
      summaries.clear();
      history.clear();
      lastSteps = [];
      snippet = "";
      clearNotice();
    }
  }

  Future<void> showSheet(
    bool open, {
    bool appearance = false,
    bool workspace = false,
    bool general = false,
    bool search = false,
    bool preview = false,
  }) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (open) {
      idle?.cancel();
      setState(() {
        mascotSignal = null;
        deskOpen = workspace;
        hub = general;
        searching = search;
        spotify = !search && !appearance && !workspace && !general;
        settings = appearance;
      });
      watchOutside();
      hideHud();
      unawaited(Desktop.interactive(true));
      if (reduced) {
        sheet.value = 1;
      } else {
        sheet.forward();
      }
      resize();
      return;
    }
    if (sheet.status == AnimationStatus.reverse) return;
    unawaited(Desktop.interactive(false));
    if (spotify) {
      changeActivities(() {
        media = false;
        codex = busy || unread;
        unread = false;
      });
    }
    if (reduced) {
      sheet.value = 0;
    } else {
      try {
        await sheet.reverse().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      settings = false;
      deskOpen = false;
      hub = false;
      searching = false;
      spotify = false;
      if (deferredReaction case final event?) {
        react(event);
        deferredReaction = null;
        deferredReactionExpiry?.cancel();
      }
    });
    watchOutside();
    resize();
    if (preview) {
      await settle();
    } else {
      arm();
    }
  }

  DateTime? receivedAt;
  void panelActivity() {
    if (expanded) arm();
  }

  double get drop => Curves.easeInOutCubic.transform(sleep.value);

  AgentQuota? quota;
  late final voice = VoiceController(
    clips,
    formatStore: HistoryStore('voice-format', maxBytes: 32 * 1024),
  );

  void configure(IslandPreferences value) {
    if (value.accent != prefs.accent ||
        value.customColors != prefs.customColors) {
      surfaceTheme = OmsTheme(value.colors).build();
    }
    final batteryChanged =
        value.dropBattery != prefs.dropBattery ||
        value.dropInfo != prefs.dropInfo;
    final oldGameDrop = gameDrop;
    final clearAgentPeek = prefs.agentPeek && !value.agentPeek;
    if (value.launcherReady != prefs.launcherReady) {
      detached.keepReady(value.launcherReady);
    }
    if (value.launcherWin != prefs.launcherWin ||
        value.islandHotkey != prefs.islandHotkey ||
        value.copilotApp != prefs.copilotApp)
      unawaited(launcher.configure(value));
    if (value.voiceBar != prefs.voiceBar || value.voice != prefs.voice)
      unawaited(voice.configure(value.voice, value.voiceBar));
    if (!value.desktopStatus || value.agent != prefs.agent) quota = null;
    final switched = prefs.agent != value.agent;
    final languageChanged = value.language != prefs.language;
    if (value.language != prefs.language) {
      uiLanguage = value.language;
      unawaited(SystemMonitor.setLanguage(uiLanguage));
    }
    final eventChange = prefs.events != value.events;
    final pinChange = prefs.pins != value.pins;
    final previous = prefs.agent;
    setState(() => prefs = value);
    final gameChanged = oldGameDrop != gameDrop;
    if (batteryChanged || gameChanged) watchDropBattery();
    if (clearAgentPeek) clearNotice();
    if (gameChanged) updateGameDrop();
    syncBackground();
    if (switched) {
      journal.detachAgent(previous);
      active.clear();
      summaries.clear();
      history.clear();
      metadataIds.clear();
      hooks.clear();
      lastSteps = [];
      completedId = null;
      reply = null;
      receivedAt = null;
      unread = false;
      interrupted = false;
      stale = false;
      statusOnly = false;
      clearNotice();
      if (external || prefs.desktopStatus)
        monitor();
      else {
        agentFeed?.close();
        agentFeed = null;
        activity?.cancel();
        activity = null;
        lastSignal.value = null;
      }
      syncActivities();
    }
    if (languageChanged && !switched && !external && prefs.desktopStatus)
      monitor();
    if (pinChange) loadPinnedNote();
    if (eventChange) {
      unawaited(systemMonitor.configure(value.events));
      watchOutside();
      if (value.events.disabled.contains(signal?.kind)) hideHud();
    }
    resize();
    arm();
    final save = widget.save;
    if (save != null) writes = writes.then((_) => save(value));
  }

  bool peeking = false;
  void updateGameDrop() {
    if (gameDrop) {
      hideHud();
      clearNotice();
      if (!editor && !expanded && !voice.active && powerDue == null)
        unawaited(settle());
    }
    arm();
    resize();
  }

  void peek() {
    if (gameDrop && !expanded && !editor && powerDue == null) return;
    peeking = true;
    wake();
  }

  void arm() {
    idle?.cancel();
    if (editor) return;
    if (expanded) return;
    if (gameDrop && powerDue == null) {
      if (!sleep.isForwardOrCompleted) {
        idle = Timer(const Duration(seconds: 6), settle);
      }
      return;
    }
    if (peeking && (!busy || prefs.quietAgent) && prefs.idleSeconds > 0) {
      if (!hovering) idle = Timer(const Duration(seconds: 6), settle);
    } else if ((!busy || prefs.quietAgent) &&
        motion.isDismissed &&
        (!hovering || autoCollapsed) &&
        prefs.idleSeconds > 0) {
      idle = Timer(Duration(seconds: prefs.idleSeconds), settle);
    }
  }

  Future<void> settle() async {
    peeking = false;
    idle?.cancel();
    settling = true;
    if (expanded) {
      setState(() {
        expanded = false;
        settings = false;
      });
      watchOutside();
      if (MediaQuery.disableAnimationsOf(context)) {
        motion.value = 0;
      } else {
        try {
          await motion.reverse().orCancel;
        } on TickerCanceled {
          return;
        }
      }
    }
    if (!mounted || !settling || expanded) return;
    if (powerDue != null) {
      wake();
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      sleep.value = 1;
    } else {
      sleep.forward();
    }
  }

  void wake() {
    if (gameDrop && !expanded && !editor && powerDue == null) {
      arm();
      return;
    }
    settling = false;
    if (sleep.value > 0 || sleep.isAnimating) {
      if (MediaQuery.disableAnimationsOf(context)) {
        sleep.value = 0;
      } else if (sleep.status != AnimationStatus.reverse) {
        sleep.reverse();
      }
    }
    arm();
  }

  final timer = FocusTimer();
  late final StreamSubscription<CodexEvent> subscription;
  late final Timer tick;
  DateTime now = DateTime.now();
  final gaze = ValueNotifier<Offset>(Offset.zero);
  bool expanded = false, codex = false, unread = false;
  String? reply;
  final active = <String, DateTime>{};
  final summaries = <String, CodexEvent>{};
  bool interrupted = false, stale = false, readerOffline = false;
  bool get busy => active.isNotEmpty;
  String get elapsed {
    final seconds = now
        .difference(active.values.reduce((a, b) => a.isBefore(b) ? a : b))
        .inSeconds
        .clamp(0, 3599);
    return clockLabel(seconds ~/ 60, seconds % 60);
  }

  void onCodex(CodexEvent event) {
    if (!mounted ||
        (event.metadata && !prefs.desktopStatus) ||
        Assistant.forTask(event.id) != prefs.agent)
      return;
    if (event.quota case final sample?) {
      if (prefs.desktopStatus &&
          !external &&
          (quota == null || sample.at.isAfter(quota!.at))) {
        setState(() => quota = sample);
      }
      return;
    }
    lastSignal.value = DateTime.now();
    final id = event.id;
    final hadThread = journal.threadFor(id) != null;
    journal.record(event);
    if (event.changes.isNotEmpty &&
        !finished.contains(id) &&
        (event.at == null ||
            DateTime.now().difference(event.at!).inSeconds < 10)) {
      setState(() => react(MascotEvent.review));
    }
    if (finished.contains(id)) {
      // A Stop hook can arrive just before Desktop supplies the chat UUID.
      if (!hadThread && completedId == id && journal.threadFor(id) != null) {
        changeActivities(() {
          if (!expanded &&
              unread &&
              !interrupted &&
              prefs.events.notifyDone &&
              receivedAt != null &&
              DateTime.now().difference(receivedAt!).inSeconds < 10 &&
              (event.at == null ||
                  DateTime.now().difference(event.at!).inSeconds < 10)) {
            showComment(
              external
                  ? tr(
                      '$agentName · Задача завершена',
                      '$agentName · Task complete',
                      '$agentName · Завдання завершено',
                    )
                  : tr(
                      '$agentName · Задача завершена ↗',
                      '$agentName · Task complete ↗',
                      '$agentName · Завдання завершено ↗',
                    ),
              id,
              done: true,
            );
          }
        });
      }
      if (completedId == id &&
          event.phase == CodexPhase.completed &&
          event.text.trim().isNotEmpty &&
          (!event.metadata ||
              reply == null ||
              reply ==
                  tr(
                    '$agentName завершил ответ. Текст недоступен.',
                    '$agentName finished. Reply unavailable.',
                    '$agentName завершив роботу. Відповідь недоступна.',
                  ))) {
        setState(() {
          reply = event.text;
          statusOnly = false;
        });
      }
      return;
    }
    if (event.phase == CodexPhase.progress) {
      if (event.action == 'attention') {
        if (!active.containsKey(id)) return;
        wake();
        hideHud();
        setState(() {
          react(MascotEvent.attention);
          if (!expanded)
            showComment(
              tr(
                '$agentName ждёт ответа',
                '$agentName needs you',
                '$agentName очікує на вас',
              ),
              id,
              done: true,
            );
        });
      }
      if (active.containsKey(id))
        setState(() {
          summaries[id] = event;
          final message = event.progress;
          if (message == null || message.isEmpty) return;
          final steps = history.putIfAbsent(id, () => []);
          // Tool status must not immediately replace the public message being read.
          if (!event.comment && steps.any((e) => e.comment)) return;
          if (event.comment && steps.isNotEmpty && !steps.first.comment)
            steps.clear();
          if (steps.isEmpty || steps.last.progress != message) {
            steps.add(event);
            if (steps.length > 24) steps.removeAt(0);
            if (event.comment &&
                (event.at == null ||
                    DateTime.now().difference(event.at!).inSeconds < 10)) {
              react(MascotEvent.progress);
              if (!expanded) showComment(message, id);
            }
          }
        });
      return;
    }
    if (event.phase == CodexPhase.started) {
      if (event.metadata || external) summaries[id] = event;
      (event.metadata ? metadataIds : hooks).add(id);
      if (active.containsKey(id)) {
        if (event.at != null) active[id] = event.at!;
        return;
      }
    } else {
      final steps = history.remove(id);
      lastSteps = steps ?? [];
      completedId = id;
      clearNotice();
      summaries.remove(id);
      hooks.remove(id);
      metadataIds.remove(id);
      finished.add(id);
      if (finished.length > 512) finished.remove(finished.first);
    }
    changeActivities(() {
      now = DateTime.now();
      stale = false;
      switch (event.phase) {
        case CodexPhase.progress:
          return;
        case CodexPhase.started:
          react(MascotEvent.started);
          if (!busy) {
            completedId = null;
            unread = false;
            interrupted = false;
            reply = null;
            receivedAt = null;
            lastSteps = [];
          }
          active[id] = event.at ?? now;
          statusOnly = false;
        case CodexPhase.interrupted:
          react(MascotEvent.interrupted);
          active.remove(event.id);
          receivedAt = now;
          if (active.isEmpty) {
            interrupted = true;
            completedId = id;
            unread = false;
            if (!expanded && !editor && prefs.events.notifyDone) {
              showComment(
                tr(
                  '$agentName · Прервано',
                  '$agentName · Interrupted',
                  '$agentName · Перервано',
                ),
                id,
                done: true,
              );
            }
          }
        case CodexPhase.completed:
          react(MascotEvent.completed);
          if (!expanded &&
              prefs.events.notifyDone &&
              (external || journal.threadFor(id) != null) &&
              (event.at == null || now.difference(event.at!).inSeconds < 10)) {
            showComment(
              external
                  ? tr(
                      '$agentName · Задача завершена',
                      '$agentName · Task complete',
                      '$agentName · Завдання завершено',
                    )
                  : tr(
                      '$agentName · Задача завершена ↗',
                      '$agentName · Task complete ↗',
                      '$agentName · Завдання завершено ↗',
                    ),
              id,
              done: true,
            );
          }
          active.remove(event.id);
          interrupted = false;
          receivedAt = now;
          reply = event.text.trim().isEmpty ? null : event.text;
          statusOnly = (external || event.metadata) && reply == null;
          if (!event.metadata && !external)
            reply ??= tr(
              '$agentName завершил ответ. Текст недоступен.',
              '$agentName finished. Reply unavailable.',
              '$agentName завершив роботу. Відповідь недоступна.',
            );
          unread = !expanded || !codex || editor || media;
      }
      if (event.phase != CodexPhase.started || !prefs.quietAgent) {
        if (!editor && !expanded) {
          peek();
        } else {
          wake();
        }
      }
      if (!expanded) {
        settings = false;
        media = false;
        codex = true;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    uiLanguage = prefs.language;
    googleReminder.addListener(calendarChanged);
    telegram.addListener(telegramChanged);
    if (!Platform.environment.containsKey('FLUTTER_TEST'))
      unawaited(telegram.start());
    unawaited(startReminders());
    unawaited(notionSync.start());
    launcher.start(
      prefs,
      openLauncher,
      onIsland: () => openIsland(toggleIfOpen: true),
      onVoiceAction: (selection) =>
          openLauncher(attached: false, voiceSelection: selection),
    );
    if (prefs.launcherReady) detached.keepReady(true);

    voice.onEscape = () {
      if (!mounted || paletteShown || editor) return;
      if (expanded) {
        voice.keepRecording();
        toggle();
      } else {
        voice.requestDiscard();
      }
    };
    voice.addListener(voiceChanged);
    voice.start(prefs.voice, prefs.voiceBar);
    unawaited(SystemMonitor.setLanguage(uiLanguage));
    movement.addListener(resize);
    systemMonitor.start(prefs.events);
    watchDropBattery();
    IslandStorage.instance.addListener(loadPinnedNote);
    loadPinnedNote();
    unawaited(
      clips.start(
        prefs.clipboardEnabled,
        persistent: prefs.clipboardPersistent,
      ),
    );
    if (widget.save != null) {
      unawaited(pocket.restore());
      unawaited(journal.restore());
      unawaited(chooseShortcut(prefs.clipboardShortcut, persist: false));
    }
    playback.addListener(playbackChanged);
    pocket.addListener(pocketChanged);
    sheet.addListener(resize);
    motion.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && !settling && !expanded) arm();
    });
    workspaceChannel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'openWorkspace') openWorkspace();
      if (call.method == 'filesDropped' && call.arguments is List) {
        section.value = 1;
        openWorkspace();
        await pocket.add((call.arguments as List).whereType<String>());
      }
    });
    Desktop.channel.setMethodCallHandler((call) async {
      if (mounted && call.method == 'workspaceSection') {
        final i = call.arguments;
        if (i is int &&
            i >= 0 &&
            i < 6 &&
            ModalRoute.of(context)?.isCurrent != false) {
          section.value = i;
          openWorkspace();
        }
        return;
      }
      if (mounted && call.method == 'openNotes') {
        section.value = 2;
        openWorkspace();
        return;
      }
      if (mounted && call.method == 'outsideClick') {
        await dismissOutside();
        return;
      }
      if (mounted && call.method == 'openSettings') {
        openSettings();
        return;
      }
      if (call.method == 'willClose') {
        await voice.flush();
        await Future.wait([
          clips.flush(),
          journal.flush(),
          pocket.flush(),
          writes,
        ]);
        return;
      }
      if (mounted &&
          call.method == 'clipboardHotkeyChanged' &&
          call.arguments is String)
        shortcut.value = call.arguments as String;
      if (mounted &&
          call.method == 'nearby' &&
          !hovering &&
          !editor &&
          sleep.value == 0 &&
          !reduced) {
        final args = call.arguments;
        if (args is List &&
            args.length == 2 &&
            args[0] is int &&
            args[1] is int) {
          gaze.value = Offset(args[0] / 16, args[1] / 16);
        }
      }
      if (mounted && call.method == 'wake') {
        hovering = false;
        wakeFromPointer();
      }
    });
    peeking = true;
    arm();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        resize();
        playback.start();
      }
    });
    if (prefs.desktopStatus || external) monitor();
    syncBackground();
    subscription = widget.events.listen(
      (e) {
        if (external &&
            prefs.backgroundAgents.contains(Assistant.codex) &&
            e.quota == null) {
          journal.record(e);
        } else {
          onCodex(e);
        }
      },
      onDone: () {
        if (mounted) setState(() => readerOffline = true);
      },
    );
    tick = Timer.periodic(const Duration(seconds: 1), (poll) {
      final next = DateTime.now();
      if ((!reduced || prefs.autoGameDrop) && poll.tick.isEven) {
        final playingGame = widget.gameCheck();
        if (playingGame != game) {
          final wasQuiet = gameDrop;
          setState(() {
            game = playingGame;
            if (game && !reduced && (!gameDrop || expanded))
              react(MascotEvent.game);
          });
          if (wasQuiet != gameDrop) {
            watchDropBattery();
            updateGameDrop();
          }
        }
      }
      if (!busy &&
          !timer.running &&
          next.minute == now.minute &&
          next.hour == now.hour)
        return;
      changeActivities(() {
        now = next;
        if (busy) {
          active.removeWhere((id, start) {
            if (now.difference(summaries[id]?.at ?? start) <
                const Duration(minutes: 30))
              return false;
            journal.expire(id);
            history.remove(id);
            metadataIds.remove(id);
            summaries.remove(id);
            hooks.remove(id);
            return true;
          });
          if (!busy) {
            stale = true;
            arm();
          }
        }
        if (timer.update(now)) {
          react(MascotEvent.focusDone);
          wake();
          if (!busy && !unread && !expanded) {
            codex = false;
            media = false;
          }
        }
      });
    });
  }

  (double, double, double, int)? lastShape;
  Timer? voiceTimeout;
  bool voiceVisible = false, showOriginal = false;
  String voicePhase = 'idle';
  void voiceChanged() {
    if (!mounted || voicePhase == voice.phase) return;
    voicePhase = voice.phase;
    detached.offsetForVoice(voice.active && !voice.searching ? 54 : 0);
    updateVoiceNavigation();
    voiceTimeout?.cancel();
    setState(() {
      if (!voice.searching) {
        final reaction = switch (voice.phase) {
          'recording' => MascotEvent.voiceListening,
          'done' || 'saved' || 'pastedOnly' || 'note' => MascotEvent.voiceDone,
          'retry' => MascotEvent.voiceReview,
          _ => null,
        };
        if (reaction != null) react(reaction);
      }
      showOriginal = false;
      voiceVisible =
          !voice.searching &&
          (voice.active ||
              voice.needsRecovery ||
              prefs.voiceBar && !{'idle', 'cancelled'}.contains(voice.phase));
    });
    resize();
    if (voiceVisible && !voice.active) {
      voiceTimeout = Timer(
        Duration(
          seconds: voice.phase == 'retry' || voice.phase == 'saved' ? 6 : 2,
        ),
        hideVoice,
      );
    }
  }

  void hideVoice() {
    if (!mounted || voice.active) return;
    voiceTimeout?.cancel();
    setState(() {
      voiceVisible = false;
      showOriginal = false;
    });
    resize();
  }

  void showVoiceReview() {
    voiceTimeout?.cancel();
    setState(() {
      voiceVisible = true;
      showOriginal = true;
    });
    resize();
  }

  double get voiceHeight => !voiceVisible
      ? 0
      : showOriginal
      ? 178
      : voice.active
      ? 54
      : 62;
  bool get voiceOnly =>
      voiceVisible && (showOriginal || (!expanded && !editor));
  void toggleUnderVoice() {
    if (editor) {
      unawaited(dismissVoicePanel());
    } else {
      toggle();
      resize();
    }
  }

  Future<void> dismissVoicePanel() async {
    await showSheet(false);
    if (mounted && expanded) toggle();
  }

  void resize() {
    if (voiceOnly) {
      final shape = (
        showOriginal
            ? 416.0
            : voice.active
            ? 380.0
            : 354.0,
        voiceHeight,
        0.0,
        0,
      );
      if (shape != lastShape) {
        lastShape = shape;
        Desktop.shape(shape.$1, shape.$2, drop: 0, style: 0);
      }
      return;
    }
    final t = editor ? sheetT : 0.0;
    final d = drop;
    final infoDrop = prefs.dropInfo && !gameDrop;
    final dropWidth = gameDrop
        ? 46.0
        : infoDrop
        ? (dropContentWidth + (prefs.dropStyle == 1 ? 66 : 28)).clamp(
            prefs.dropMinWidth.toDouble(),
            450.0,
          )
        : dropMediaVisible || dropTelegramVisible
        ? 76.0
        : 46.0;
    final dropHeight = gameDrop
        ? 14.0
        : infoDrop
        ? 25.0
        : dropMediaVisible || dropTelegramVisible
        ? 22.0
        : 14.0;
    // Draw in the sides first, then let the bead settle against the edge.
    final squeeze = Curves.easeOut.transform(d);
    final stretch = 4 * d * (1 - d);
    final normal =
        (156 +
        (expandedWidth - 156) * progress.value +
        (dropWidth - 156) * squeeze +
        (extraWidth - idleInset * (1 - progress.value)) * (1 - squeeze));
    final baseWidth =
        (normal + (336 - normal) * hudT * (1 - progress.value) * (1 - d)) *
            (1 - t) +
        sheetWidth * t;
    final shape = (
      voiceVisible ? baseWidth.clamp(380.0, 816.0) : baseWidth,
      voiceHeight +
          (40 +
                  hudT *
                      ((_hudHeight - 40) * (1 - progress.value) * (1 - d) +
                          _hudHeight * progress.value) +
                  (160 + shelfHeight + pinnedHeight) * progress.value +
                  (dropHeight - 40) * d +
                  stretch * 3) *
              (1 - t) +
          490 * t,
      d * (1 - t),
      infoDrop ? prefs.dropStyle : 0,
    );
    if (shape == lastShape) return;
    lastShape = shape;
    Desktop.shape(shape.$1, shape.$2, drop: shape.$3, style: shape.$4);
  }

  void toggle({bool automatic = false}) {
    peeking = false;
    autoCollapsed = automatic;
    changeActivities(() {
      if (!expanded) {
        settings = false;
        clearNotice();
      }
      expanded = !expanded;
      if (expanded && (unread || busy)) {
        codex = true;
        media = false;
        unread = false;
      }
    });
    watchOutside();
    wake();
    if (MediaQuery.disableAnimationsOf(context)) {
      motion.value = expanded ? 1 : 0;
    } else if (expanded) {
      motion.forward();
    } else {
      motion.reverse();
    }
  }

  @override
  void dispose() {
    deferredReactionExpiry?.cancel();
    powerTick?.cancel();
    idle?.cancel();
    watchOutside(stop: true);
    hideSignal?.cancel();
    dropBatteryPoll?.cancel();
    syncBackground(stop: true);
    telegram.removeListener(telegramChanged);
    googleReminder.removeListener(calendarChanged);
    stopReminders();
    IslandStorage.instance.removeListener(loadPinnedNote);
    systemMonitor.dispose();
    workspaceChannel.setMethodCallHandler(null);
    pocket.removeListener(pocketChanged);
    pocket.dispose();
    journal.dispose();
    section.dispose();
    detached.dispose();
    launcher.dispose();
    voiceTimeout?.cancel();
    voice.removeListener(voiceChanged);
    voice.dispose();
    clips.dispose();
    shortcut.dispose();
    clipRequest.dispose();
    Desktop.channel.setMethodCallHandler(null);
    hideComment?.cancel();
    movement.removeListener(resize);
    playback.removeListener(playbackChanged);
    playback.dispose();
    gaze.dispose();
    musicMotion.dispose();
    focusMotion.dispose();
    shelfMotion.dispose();
    hud.dispose();
    sheet.removeListener(resize);
    sheet.dispose();
    notice.dispose();
    sleep.dispose();
    agentFeed?.close();
    agentFeed = null;
    activity?.cancel();
    lastSignal.dispose();
    subscription.cancel();
    compactStates.dispose();
    tick.cancel();
    progress.dispose();
    motion.dispose();
    super.dispose();
  }

  final compactStates = WidgetStatesController();

  Widget touch(
    String title,
    VoidCallback action,
    Widget child, {
    Color? color,
    double radius = 9,
    bool edge = false,
  }) => Semantics(
    button: true,
    label: title,
    child: Material(
      color: color ?? Colors.transparent,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        onTap: action,
        borderRadius: BorderRadius.circular(radius),
        statesController: edge ? compactStates : null,
        overlayColor: edge
            ? const WidgetStatePropertyAll(Colors.transparent)
            : ui.overlay(ink),
        splashFactory: edge ? NoSplash.splashFactory : null,
        hoverColor: edge ? Colors.transparent : ink.withValues(alpha: 0.1),
        child: child,
      ),
    ),
  );

  Widget face() => SizedBox(
    width: 48,
    height: 40,
    child: TickerMode(
      enabled: !editor,
      child: ValueListenableBuilder<Offset>(
        valueListenable: gaze,
        builder: (_, look, _) => IslandMascot(
          gazeX: look.dx,
          gazeY: look.dy,
          working: busy,
          fresh: unread && !interrupted,
          playing: playing,
          video: video,
          focusing: timer.running,
          signal: mascotSignal,
          accent: accent,
          excited: expanded || unread || busy || timer.done,
          expanded: expanded,
        ),
      ),
    ),
  );

  Widget focusChip() => ActivityChip(
    key: const ValueKey('live-focus'),
    colors: prefs.colors,
    label: tr('Перейти к таймеру', 'Go to timer'),
    text: timer.done ? tr('Готово', 'Done') : timer.label,
    icon: timer.done
        ? Icons.check_rounded
        : timer.running
        ? Icons.timer_outlined
        : Icons.pause_rounded,
    onTap: () => selectActivity(0),
  );
  Widget miniPlayer(bool compact) => MiniPlayer(
    controller: playback,
    colors: prefs.colors,
    compact: compact,
    onOpen: () => selectActivity(2),
  );

  Widget slot(double width, double full, Widget child) => SizedBox(
    width: width,
    height: 32,
    child: ClipRect(
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: full,
        maxWidth: full,
        child: IgnorePointer(
          ignoring: width < full * .9,
          child: Opacity(
            opacity: width / full,
            child: Padding(
              padding: const EdgeInsets.only(left: 6),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );

  Widget activityShelf() => SizedBox(
    height: shelfHeight,
    child: ClipRect(
      child: OverflowBox(
        minHeight: 44,
        maxHeight: 44,
        alignment: Alignment.topCenter,
        child: Opacity(
          opacity: shelfHeight / 44,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Row(
              children: [
                if (showTask) ...[
                  SizedBox(
                    width: showMusic ? 86 : 116,
                    child: ActivityChip(
                      key: const ValueKey('live-codex'),
                      colors: prefs.colors,
                      label: tr(
                        'Перейти к $agentName',
                        'Go to $agentName',
                        'Перейти до $agentName',
                      ),
                      text: busy
                          ? (showMusic ? elapsed : '$agentName · $elapsed')
                          : tr('Ответ', 'Reply'),
                      icon: unread
                          ? Icons.mark_chat_unread_rounded
                          : Icons.terminal_rounded,
                      onTap: () => jump(currentTask),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (showFocus) ...[
                  SizedBox(width: 86, child: focusChip()),
                  const SizedBox(width: 8),
                ],
                if (showMusic) Expanded(child: miniPlayer(false)),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Timer? dropBatteryPoll;
  SystemSignal? dropBatteryReading;
  void watchDropBattery() {
    dropBatteryPoll?.cancel();
    if (!prefs.dropBattery || !prefs.dropInfo || gameDrop) {
      dropBatteryReading = null;
      return;
    }
    Future<void> refresh() async {
      final reading = await SystemMonitor.batteryReading();
      if (!mounted || !prefs.dropBattery || !prefs.dropInfo || gameDrop) return;
      if (reading?.level == dropBatteryReading?.level &&
          reading?.charging == dropBatteryReading?.charging &&
          reading?.ac == dropBatteryReading?.ac)
        return;
      setState(() => dropBatteryReading = reading);
      resize();
    }

    unawaited(refresh());
    dropBatteryPoll = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(refresh()),
    );
  }

  bool get dropMediaVisible => prefs.dropMedia && playing;
  bool get dropTelegramVisible => prefs.dropTelegram && tgCount > 0;

  double get dropContentWidth {
    if (prefs.dropStyle == 2) return 336;
    final limit = quota?.label(now, english: english);
    return (13.0 +
            (busy ? agentName.length * 8 + (active.length > 1 ? 34 : 8) : 0) +
            (timer.running ? 54 : 0) +
            (dropTelegramVisible ? 48 : 0) +
            (dropMediaVisible ? 26 : 0) +
            (prefs.dropClock && (timer.running || busy || limit != null)
                ? 44
                : 0) +
            (dropBatteryReading != null ? 56 : 0) +
            (unread || limit != null ? 16 : 0) +
            (limit != null
                ? limit.length * 8
                : (!timer.running && !busy ? 39 : 0)))
        .clamp(54.0, 320.0);
  }

  Widget dropStatus() {
    final limit = quota?.label(now, english: english);
    final clock = clockLabel(now.hour, now.minute);
    final battery = dropBatteryReading;
    final text = limit ?? (timer.running || busy ? '' : clock);
    final left = <Widget>[
      Container(
        width: 7,
        height: 7,
        decoration: const BoxDecoration(
          color: Color(0xfffff6e8),
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 6),
      if (busy)
        Text(
          active.length == 1
              ? '$agentName  '
              : '$agentName ×${active.length}  ',
          style: TextStyle(
            color: accent,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      if (timer.running) Text('${timer.label}  ', style: ui.readout()),
      if (dropTelegramVisible) ...[
        Icon(Icons.send_rounded, size: 12, color: accent),
        Text(' $tgCount  ', style: ui.readout(size: 11)),
      ],
      if (dropMediaVisible) ...[
        if (video)
          Icon(Icons.smart_display_rounded, color: accent, size: 16)
        else
          DropRhythm(accent),
        const SizedBox(width: 7),
      ],
    ];
    final right = <Widget>[
      if (unread || limit != null) ...[
        Icon(
          unread ? Icons.mark_email_unread_outlined : Icons.timelapse_rounded,
          size: 12,
          color: accent,
        ),
        const SizedBox(width: 4),
      ],
      if (text.isNotEmpty)
        Text(
          text,
          semanticsLabel: limit == null
              ? text
              : tr('Осталось $text', 'Remaining $text', 'Залишилося $text'),
          style: ui.readout(),
        ),
      if (prefs.dropClock && (limit != null || timer.running || busy))
        Padding(
          padding: EdgeInsets.only(left: text.isEmpty ? 0 : 8),
          child: Text(clock, style: ui.readout()),
        ),
      if (battery != null) ...[
        const SizedBox(width: 8),
        Icon(battery.icon, size: 13, color: accent),
        const SizedBox(width: 2),
        Text(
          '${battery.level}%',
          semanticsLabel:
              '${SystemKind.battery.label(english)} ${battery.level}%',
          style: ui.readout(size: 11),
        ),
      ],
    ];
    Widget fit(List<Widget> items) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, children: items),
    );
    return SizedBox(
      width: dropContentWidth,
      height: 24,
      child: prefs.dropStyle == 2
          ? Row(
              children: [
                Expanded(child: fit(left)),
                const SizedBox(width: 112),
                Expanded(child: fit(right)),
              ],
            )
          : fit([...left, ...right]),
    );
  }

  void reviewTask(String id, {bool files = false}) {
    clearNotice();
    journal.requested = id;
    journal.requestFiles = files;
    section.value = 0;
    openWorkspace();
  }

  Widget taskButton(String id) {
    final files = journal.fileCount(id);
    return touch(
      files > 0
          ? tr('Изменённые файлы', 'Changed files')
          : tr('Статистика сессии', 'Session statistics'),
      () => reviewTask(id, files: files > 0),
      SizedBox(
        width: files > 0 ? 42 : 28,
        height: 28,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              files > 0 ? Icons.difference_outlined : Icons.insights_rounded,
              size: 16,
              color: accent,
            ),
            if (files > 0)
              Text(' $files', style: TextStyle(color: accent, fontSize: 11)),
          ],
        ),
      ),
      color: accent.withValues(alpha: .10),
    );
  }

  Widget noticeContent() {
    final id = snippetId;
    final pinned = journal.isPinned(id);
    return Row(
      children: [
        if (messageWidth >= 148)
          Expanded(
            child: AnimatedSwitcher(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              child: Text(
                snippet,
                key: ValueKey(snippet),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: ink, fontSize: 12, height: 1.2),
              ),
            ),
          ),
        if (id != null && messageWidth >= 88) taskButton(id),
        if (id != null && messageWidth >= 120)
          touch(
            pinned
                ? tr('Открепить сессию', 'Unpin session')
                : tr('Закрепить сессию', 'Pin session'),
            () {
              if (journal.togglePin(id)) {
                setState(() => react(MascotEvent.focusDone));
              } else {
                reviewTask(id);
              }
            },
            SizedBox(
              width: 28,
              height: 32,
              child: Icon(
                pinned ? Icons.push_pin : Icons.push_pin_outlined,
                size: 15,
                color: pinned ? accent : muted,
              ),
            ),
          ),
        if (messageWidth >= 46)
          touch(
            tr('Скрыть уведомление', 'Dismiss notification'),
            clearNotice,
            SizedBox(
              width: 28,
              height: 32,
              child: Icon(Icons.close_rounded, size: 16, color: muted),
            ),
          ),
      ],
    );
  }

  void calendarChanged() {
    if (!mounted) return;
    setState(() {});
    if (googleReminder.value.isNotEmpty) wake();
  }

  Widget compact() => telegramPeekVisible && powerDue == null
      ? Padding(
          padding: const EdgeInsets.only(left: 50, right: 10),
          child: Row(
            children: [
              Expanded(
                child: touch(
                  'Telegram',
                  () => openTelegram(
                    telegram.alertChat ?? 0,
                    telegram.alertMessage,
                  ),
                  Row(
                    children: [
                      Icon(Icons.send_rounded, color: accent, size: 18),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Telegram  ·  ${tgCount > 0 ? tgCount : 1}',
                              style: TextStyle(
                                color: accent,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              tgPreview,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: ink, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.reply_rounded, color: ink, size: 19),
                    ],
                  ),
                  edge: true,
                ),
              ),
              touch(
                tr('Скрыть', 'Dismiss', 'Сховати'),
                telegram.dismiss,
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: Icon(Icons.close, color: muted, size: 15),
                ),
              ),
            ],
          ),
        )
      : powerDue == null && googleReminder.value.isNotEmpty
      ? Padding(
          padding: const EdgeInsets.only(left: 46, right: 6),
          child: GestureDetector(
            onTap: () {
              selectedGoogle = GooglePart.calendar;
              openSettings(9);
            },
            child: Row(
              children: [
                Icon(Icons.event, color: accent, size: 15),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    googleReminder.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: ink),
                  ),
                ),
              ],
            ),
          ),
        )
      : powerDue != null
      ? Padding(
          padding: const EdgeInsets.only(left: 48),
          child: Row(
            children: [
              Icon(Icons.power_settings_new, color: accent, size: 16),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    countdown,
                    style: TextStyle(color: accent, fontSize: 16),
                  ),
                ),
              ),
              IconButton(
                tooltip: tr(
                  'Отменить выключение',
                  'Cancel shutdown',
                  'Скасувати вимкнення',
                ),
                onPressed: stopPower,
                icon: Icon(Icons.close, color: accent, size: 16),
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 34,
                ),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        )
      : touch(
          external && compactTask != null
              ? tr('Открыть сессию', 'Open session')
              : journal.threadFor(compactTask) != null
              ? tr(
                  'Открыть чат $agentName',
                  'Open $agentName chat',
                  'Відкрити чат $agentName',
                )
              : tr('Раскрыть островок', 'Expand island'),
          external && compactTask != null
              ? () => jump(compactTask)
              : journal.threadFor(compactTask) != null
              ? () => jump(compactTask)
              : toggle,
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(width: idleInset > 0 ? 43 : 54),
              if (busy) ...[
                if (!MediaQuery.disableAnimationsOf(context))
                  SizedBox.square(
                    dimension: 13,
                    child: RepaintBoundary(child: _AgentSpin(color: accent)),
                  )
                else
                  Icon(Icons.terminal_rounded, color: accent, size: 14),
                const SizedBox(width: 5),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          active.length == 1
                              ? '$agentName'
                              : '$agentName ×${active.length}',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          elapsed,
                          style: TextStyle(
                            color: accent,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else if (unread)
                Icon(Icons.mark_chat_unread_rounded, color: accent, size: 18)
              else
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      timer.done
                          ? tr('Готово', 'Done')
                          : timer.running ||
                                timer.remaining.inSeconds != timer.minutes * 60
                          ? timer.label
                          : clockLabel(now.hour, now.minute),
                      style: TextStyle(
                        color: timer.running || timer.done ? accent : ink,
                        fontSize: timer.done ? 14 : 17,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              for (final k in prefs.pins)
                touch(
                  k == TileKind.codex ? agentName : tileLabels[k]!.$1,
                  () => openPin(k),
                  SizedBox.square(
                    dimension: 36,
                    child: Center(
                      child: k == TileKind.calendar
                          ? Text(
                              now.day.toString(),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: accent,
                              ),
                            )
                          : Icon(tileLabels[k]!.$2, size: 17, color: accent),
                    ),
                  ),
                ),
              if (focusWidth > 0) slot(focusWidth, 76, focusChip()),
              if (musicWidth > 0) slot(musicWidth, 104, miniPlayer(true)),
              if (banner > 0)
                SizedBox(
                  width: messageWidth * banner,
                  child: ClipRect(
                    child: OverflowBox(
                      minWidth: messageWidth,
                      maxWidth: messageWidth,
                      alignment: Alignment.centerLeft,
                      child: Opacity(
                        opacity: banner,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 12, right: 2),
                          child: noticeContent(),
                        ),
                      ),
                    ),
                  ),
                ),
              touch(
                tr('Раскрыть меню', 'Expand menu'),
                toggle,
                SizedBox(
                  width: 26,
                  height: 36,
                  child: ValueListenableBuilder<Set<WidgetState>>(
                    valueListenable: compactStates,
                    builder: (_, states, _) => Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: states.contains(WidgetState.focused)
                          ? accent
                          : states.contains(WidgetState.hovered)
                          ? ink
                          : muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          edge: true,
        );

  Widget focusPanel() => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  timer.label,
                  style: TextStyle(
                    fontSize: 42,
                    height: 1.15,
                    letterSpacing: -1.4,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          touch(
            tr('Сбросить', 'Reset'),
            () => changeActivities(() => timer.reset(timer.minutes)),
            SizedBox.square(
              dimension: 38,
              child: Icon(Icons.replay_rounded, color: muted, size: 22),
            ),
          ),
          const SizedBox(width: 6),
          touch(
            timer.running ? tr('Пауза', 'Pause') : tr('Пуск', 'Start'),
            () => changeActivities(() {
              timer.toggle(DateTime.now());
              if (timer.running) react(MascotEvent.focusStart);
              if (timer.done) react(MascotEvent.focusDone);
            }),
            SizedBox(
              width: 93,
              height: 38,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    timer.running
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: onAccent,
                    size: 21,
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        timer.running
                            ? tr('Пауза', 'Pause')
                            : tr('Пуск', 'Start'),
                        style: TextStyle(
                          color: onAccent,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            color: accent,
            radius: 20,
          ),
        ],
      ),
      const SizedBox(height: 10),
      LinearProgressIndicator(
        value: 1 - timer.remaining.inMilliseconds / (timer.minutes * 60000),
        color: accent,
        backgroundColor: ink.withValues(alpha: 0.12),
        minHeight: 3,
        borderRadius: BorderRadius.circular(3),
      ),
      const SizedBox(height: 11),
      Row(
        children: [
          for (final m in [5, 15, 25, 45])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: touch(
                tr('$m минут', '$m minutes', '$m хв'),
                () => changeActivities(() => timer.reset(m)),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Text(
                    '$m',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: m == timer.minutes ? accent : muted,
                    ),
                  ),
                ),
                color: m == timer.minutes
                    ? accent.withValues(alpha: 0.15)
                    : null,
              ),
            ),
          const Spacer(),
          Text(
            timer.done
                ? tr('Готово!', 'Done!')
                : timer.running
                ? tr('В фокусе', 'Focusing')
                : tr('Минуты', 'Minutes'),
            style: TextStyle(color: muted, fontSize: 13),
          ),
        ],
      ),
    ],
  );

  Widget statusSource() => external
      ? touch(
          tr('Сессии', 'Sessions'),
          () {
            section.value = 0;
            openWorkspace();
          },
          Padding(
            padding: const EdgeInsets.all(5),
            child: Text(
              tr('Сессии', 'Sessions'),
              style: TextStyle(color: accent, fontSize: 12),
            ),
          ),
        )
      : touch(
          prefs.desktopStatus
              ? tr(
                  'Все проекты Codex · отключить',
                  'All Codex projects · disable',
                )
              : tr('Включить все проекты', 'Enable all projects'),
          toggleSource,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Text(
              prefs.desktopStatus
                  ? tr('Все проекты', 'All projects')
                  : tr('Только хук', 'Hook only'),
              style: TextStyle(color: accent, fontSize: 12),
            ),
          ),
          color: accent.withValues(alpha: 0.10),
        );

  Widget codexPanel() => busy
      ? ActivityCard(
          agentName: agentName,
          active: active,
          details: summaries,
          history: history,
          now: now,
          accent: accent,
          threadFor: journal.threadFor,
          source: statusSource(),
          taskButton: taskButton,
          colors: prefs.colors,
        )
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.terminal_rounded, color: accent, size: 19),
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      readerOffline && !prefs.desktopStatus && !external
                          ? tr('Нет подключения', 'Disconnected')
                          : stale
                          ? tr('Нет обновлений', 'No updates')
                          : interrupted
                          ? tr('Остановлено', 'Stopped')
                          : reply == null
                          ? (statusOnly
                                ? tr('Задача завершена', 'Task complete')
                                : tr('Нет активных задач', 'No active tasks'))
                          : tr(
                              'Ответ $agentName',
                              '$agentName reply',
                              'Відповідь $agentName',
                            ),
                      style: TextStyle(
                        color: accent,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                if (completedId case final id?) taskButton(id),
                if (journal.threadFor(completedId) case final thread?)
                  CodexThreadButton(threadId: thread, color: accent),
                statusSource(),
                const SizedBox(width: 6),
                if (receivedAt case final time?)
                  SizedBox(
                    width: 40,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        clockLabel(time.hour, time.minute),
                        style: TextStyle(fontSize: 13, color: muted),
                      ),
                    ),
                  ),
                if (reply != null && !interrupted && !stale)
                  touch(
                    tr('Убрать ответ', 'Dismiss reply'),
                    () => setState(() => reply = null),
                    SizedBox(
                      width: 32,
                      height: 24,
                      child: Icon(Icons.close_rounded, size: 17, color: muted),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(reply),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (reply != null &&
                        !stale &&
                        !interrupted &&
                        !(readerOffline && !prefs.desktopStatus && !external))
                      GestureDetector(
                        onTap: journal.threadFor(completedId) == null
                            ? null
                            : () => jump(completedId),
                        child: CodexMarkdown(
                          text: reply!,
                          colors: prefs.colors,
                          compact: true,
                        ),
                      )
                    else
                      Text(
                        readerOffline && !prefs.desktopStatus && !external
                            ? tr(
                                'Закройте другие копии OMS и перезапустите приложение.',
                                'Close other copies of OMS and restart the app.',
                              )
                            : stale
                            ? tr(
                                'За 30 минут сигнал завершения не получен. Статус неизвестен.',
                                'No completion signal for 30 minutes. Status unknown.',
                              )
                            : interrupted
                            ? tr(
                                'Запрос прерван в $agentName.',
                                'Request interrupted in $agentName.',
                                'Запит у $agentName перервано.',
                              )
                            : reply ??
                                  (statusOnly
                                      ? tr(
                                          'Готово. Ответ можно прочитать в $agentName.',
                                          'Done. Read the reply in $agentName.',
                                          'Готово. Прочитайте відповідь у $agentName.',
                                        )
                                      : prefs.desktopStatus || external
                                      ? tr(
                                          'Здесь появятся задачи $agentName с этого компьютера.',
                                          'Local $agentName tasks will appear here.',
                                          'Тут з’являться локальні завдання $agentName.',
                                        )
                                      : tr(
                                          'Ожидаю события из проекта IslandBot.',
                                          'Waiting for events from the IslandBot project.',
                                        )),
                        style: TextStyle(fontSize: 14, height: 1.4, color: ink),
                      ),
                    if (lastSteps.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        tr('Ход работы', 'Progress'),
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      for (final (i, step) in lastSteps.indexed)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            '${i + 1}. ${step.progress}',
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );

  late final systemMonitor = SystemMonitor(showSignal);
  late final hud = _liveMotion();
  double get hudT =>
      editor || voiceVisible ? 0 : Curves.easeOutCubic.transform(hud.value);
  static const _hudHeight = 48.0;
  Timer? hideSignal;
  SystemSignal? signal;
  void hideHud() {
    hideSignal?.cancel();
    if (hud.isDismissed) return;
    if (reduced) {
      hud.value = 0;
    } else {
      hud.reverse();
    }
  }

  void showSignal(SystemSignal event) {
    if (!mounted ||
        editor ||
        (gameDrop && !expanded) ||
        (!prefs.events.wake && sleep.value > 0) ||
        (doneNotice && banner > 0))
      return;
    setState(() => signal = event);
    if (!expanded) wake();
    if (reduced) {
      hud.value = 1;
    } else {
      hud.forward();
    }
    hideSignal?.cancel();
    hideSignal = Timer(Duration(seconds: prefs.events.duration), hideHud);
  }

  Future<void> watchOutside({bool stop = false}) async {
    if (!stop) updateVoiceNavigation();
    try {
      await Desktop.channel.invokeMethod<void>(
        'watchOutside',
        !stop && (expanded || editor) && prefs.events.outside,
      );
    } on Exception {
      return;
    }
  }

  bool dismissing = false;
  Future<void> dismissOutside() async {
    if (dismissing || !prefs.events.outside || (!editor && !expanded)) return;
    dismissing = true;
    try {
      Navigator.of(context).popUntil((route) => route.isFirst);
      if (editor) await showSheet(false);
      if (mounted && expanded && !editor) toggle(automatic: true);
    } finally {
      dismissing = false;
    }
  }

  void openSettings([int page = 0]) {
    settingsPage = page;
    if (page == 6) unawaited(voice.refreshDevices());
    if (!expanded) toggle();
    showSheet(true, general: true);
  }

  void toggleSource() {
    configure(prefs.copyWith(desktopStatus: !prefs.desktopStatus));
    monitor();
    syncActivities();
    arm();
  }

  String? get currentTask => busy
      ? active.keys
                .where((id) => summaries[id]?.action == 'attention')
                .firstOrNull ??
            active.keys.last
      : completedId;
  String? get compactTask =>
      banner > 0 ? snippetId : (busy || unread ? currentTask : null);
  Future<void> jump(String? id) async {
    if (external) {
      journal.requested = id;
      section.value = 0;
      openWorkspace();
      return;
    }
    final uri = codexThreadUri(journal.threadFor(id));
    if (uri != null) {
      try {
        await widget.launchThread(uri);
        if (mounted) {
          clearNotice();
          if (id == completedId) changeActivities(() => unread = false);
          if (expanded && !editor) toggle(automatic: true);
        }
        return;
      } on Exception {
      } on StateError {}
    }
    if (mounted) selectActivity(1);
  }

  void openPin(TileKind k) {
    if (const {
      TileKind.gmail,
      TileKind.drive,
      TileKind.agenda,
      TileKind.telegram,
      TileKind.dictation,
      TileKind.projects,
    }.contains(k)) {
      openTile(k);
      return;
    }
    if (isUtilityTile(k)) {
      openUtilityTile(k);
      return;
    }
    if (k == TileKind.codex) {
      jump(currentTask ?? journal.latestFor(prefs.agent)?.id);
      return;
    }
    if (k == TileKind.focus) {
      selectActivity(0);
      return;
    }
    if (k == TileKind.music) {
      selectActivity(2);
      return;
    }
    if (k == TileKind.clock || k == TileKind.calendar) {
      if (!expanded) toggle();
      return;
    }
    openTile(k);
    openWorkspace();
  }

  TileData tileData() => TileData(
    agentName: agentName,
    now: now,
    timer: timer,
    player: playback,
    toggleTimer: () => changeActivities(() {
      timer.toggle(DateTime.now());
      if (timer.running) react(MascotEvent.focusStart);
    }),
    open: openTile,
    project: journal.latestFor(prefs.agent)?.title ?? '',
    task: busy
        ? tr('В работе · ', 'Working · ') + elapsed
        : journal.latestFor(prefs.agent)?.status ?? '',
    tasks: journal.activeCount,
    pocket: pocket.items.length,
    lastFile: pocket.items.lastOrNull?.name ?? '',
    copies: clips.items.length,
    telegramCount: tgCount,
    telegramReady: telegram.ready,
    reminder: googleReminder.value,
    recording: clips.enabled,
    voicePhase: voice.searching ? 'idle' : voice.phase,
    voiceRecent: voice.last.isNotEmpty,
    projectsCount:
        prefs.pins.contains(TileKind.projects) ||
            prefs.tiles.any((tile) => tile.kind == TileKind.projects)
        ? journal.projectCount
        : 0,
  );
  String pinnedNote = '';
  int noteRequest = 0;
  Future<void> loadPinnedNote() async {
    final id = ++noteRequest;
    if (!prefs.pins.contains(TileKind.notes)) return;
    String label = '';
    try {
      final notes = await const NotebookStore().load();
      label =
          (notes.where((n) => n.pinned).firstOrNull ?? notes.firstOrNull)
              ?.heading ??
          '';
    } catch (_) {
      label = tr('Открыть заметки', 'Open notes');
    }
    if (mounted && id == noteRequest) setState(() => pinnedNote = label);
  }

  Widget pinnedRow() => SizedBox(
    height: pinnedHeight,
    child: ListenableBuilder(
      listenable: Listenable.merge([
        journal,
        pocket,
        clips,
        IslandStorage.instance,
      ]),
      builder: (_, _) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Row(
          children: [
            for (final kind in prefs.pins)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: prefs.pins.length == 1 ? 350 : 172,
                      height: 158,
                      child: LiveTile(
                        spec:
                            prefs.tiles
                                .where((t) => t.kind == kind)
                                .firstOrNull ??
                            tileDefaults[kind]!,
                        data: tileData(),
                        note: pinnedNote,
                        onTap: () => openPin(kind),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget sidePins() => Expanded(
    child: ListenableBuilder(
      listenable: Listenable.merge([journal, pocket, clips]),
      builder: (_, _) => SidePins(
        pins: prefs.pins,
        tiles: prefs.tiles,
        data: tileData(),
        note: pinnedNote,
        open: openPin,
      ),
    ),
  );
  Widget details() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 7, 12, 12),
    child: Column(
      children: [
        Row(
          children: [
            const SizedBox(height: 40),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: IslandTabs(
                  agentName: agentName,
                  selected: media
                      ? 2
                      : codex
                      ? 1
                      : 0,
                  colors: prefs.colors,
                  busy: busy,
                  unread: unread,
                  onSelect: selectActivity,
                ),
              ),
            ),
            touch(
              tr('Открытые окна', 'Open windows', 'Відкриті вікна'),
              () => openSettings(11),
              SizedBox.square(
                dimension: 22,
                child: Icon(
                  Icons.view_carousel_outlined,
                  color: muted,
                  size: 17,
                ),
              ),
            ),
            touch(
              tr('Системный трей', 'System tray', 'Системний трей'),
              () => openLauncher(
                attached: true,
                tray: true,
              ),
              SizedBox.square(
                dimension: 25,
                child: Icon(Icons.dns_outlined, color: accent, size: 18),
              ),
            ),
            touch(
              'OMS Launcher',
              () => openLauncher(attached: true),
              SizedBox.square(
                dimension: 25,
                child: Icon(Icons.search_rounded, color: ink, size: 19),
              ),
            ),
            touch(
              tr('Настройки', 'Settings'),
              openSettings,
              SizedBox.square(
                dimension: 25,
                child: Icon(Icons.settings_outlined, color: muted, size: 19),
              ),
            ),
            touch(
              tr('Оформление', 'Appearance'),
              () => showSheet(true, appearance: true),
              SizedBox.square(
                dimension: 25,
                child: Icon(Icons.palette_outlined, color: accent, size: 19),
              ),
              color: settings ? accent.withValues(alpha: 0.13) : null,
            ),
            touch(
              tr('Рабочая панель', 'Workspace'),
              () {
                section.value = 4;
                openWorkspace();
              },
              SizedBox.square(
                dimension: 25,
                child: Icon(Icons.grid_view_rounded, color: muted, size: 20),
              ),
            ),
            if (!voice.active || voice.searching)
              touch(
                tr('Свернуть', 'Collapse'),
                toggle,
                SizedBox.square(
                  dimension: 25,
                  child: Icon(Icons.expand_less_rounded, color: ink, size: 20),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: ui.card,
              border: Border.all(color: ui.line),
              borderRadius: OmsTheme.cardRadius,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
            child: ClipRect(
              child: AnimatedSwitcher(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 290),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [
                    for (final old in previous)
                      ExcludeSemantics(child: IgnorePointer(child: old)),
                    ?current,
                  ],
                ),
                transitionBuilder: (child, value) => FadeTransition(
                  opacity: value,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, .13),
                      end: Offset.zero,
                    ).animate(value),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(
                    media
                        ? 2
                        : codex
                        ? 1
                        : 0,
                  ),
                  child: media
                      ? MediaPanel(
                          controller: playback,
                          accent: accent,
                          colors: prefs.colors,
                          openSpotify: () => showSheet(true),
                        )
                      : codex
                      ? codexPanel()
                      : focusPanel(),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) =>
      Theme(data: surfaceTheme, child: islandSurface(context));

  Widget islandSurface(BuildContext context) => Localizations.override(
    context: context,
    locale: Locale(uiLanguage),
    child: ColoredBox(
      color: prefs.colors.background,
      child: Align(
        alignment: Alignment.topCenter,
        child: AnimatedBuilder(
          animation: Listenable.merge([sheet, hud]),
          child: editor
              ? Padding(
                  padding: EdgeInsets.zero,
                  child: SizedBox(
                    width: sheetWidth,
                    height: 490,
                    child: CallbackShortcuts(
                      bindings: {
                        const SingleActivator(LogicalKeyboardKey.escape): () =>
                            searching
                            ? closeLauncher()
                            : showSheet(false, appearance: settings),
                      },
                      child: Focus(
                        autofocus: !searching,
                        child: searching
                            ? LauncherPanel(
                                controller: launcher,
                                colors: prefs.colors,
                                agent: agentName,
                                hasTask: journal.latestFor(prefs.agent) != null,
                                onPick: runCommand,
                                onClose: closeLauncher,
                                pickApp: pickingApp,
                              )
                            : deskOpen
                            ? WorkspacePanel(
                                colors: prefs.colors,
                                journal: journal,
                                preferences: prefs,
                                configure: configure,
                                shortcut: shortcut,
                                chooseShortcut: chooseShortcut,
                                onSettings: openSettings,
                                tilesData: tileData,
                                pocket: pocket,
                                section: section,
                                clips: clips,
                                clipRequest: clipRequest,
                                onClose: () => showSheet(false),
                              )
                            : hub
                            ? settingsPage == 11
                                  ? WindowSwitcher(
                                      prefs.colors,
                                      () => showSheet(false),
                                    )
                                  : settingsPage == 10
                                  ? TelegramPanel(
                                      prefs.colors,
                                      () => showSheet(false),
                                      initial: tgStart,
                                      message: tgMessage,
                                    )
                                  : SettingsPanel(
                                      key: ValueKey(settingsPage),
                                      initialPage: settingsPage,
                                      openTelegram: openTelegram,
                                      launcher: launcher,
                                      openLauncher: openLauncher,
                                      pickCopilot: () =>
                                          openLauncher(pick: true),
                                      voice: voice,
                                      prefs: prefs,
                                      change: configure,
                                      close: () => showSheet(false),
                                      look: () =>
                                          showSheet(true, appearance: true),
                                      workspace: (i) {
                                        section.value = i;
                                        openWorkspace();
                                      },
                                      spotify: () => showSheet(true),
                                      monitor: systemMonitor,
                                      lastSignal: lastSignal,
                                      toggleSource: toggleSource,
                                      clips: clips,
                                      journal: journal,
                                      pocket: pocket,
                                      shortcut: shortcut,
                                      choose: chooseShortcut,
                                    )
                            : settings
                            ? Appearance(
                                preferences: prefs,
                                change: configure,
                                preview: () {
                                  showSheet(
                                    false,
                                    appearance: true,
                                    preview: true,
                                  );
                                },
                                onClose: () =>
                                    showSheet(false, appearance: true),
                              )
                            : SpotifyPanel(
                                preferences: prefs,
                                startWithoutRepeat: prefs.startWithoutRepeat,
                                onStartWithoutRepeat: (enabled) => configure(
                                  prefs.copyWith(startWithoutRepeat: enabled),
                                ),
                                accent: accent,
                                codexStatus: busy
                                    ? '$agentName · $elapsed'
                                    : unread
                                    ? tr(
                                        '$agentName · готово',
                                        '$agentName · done',
                                        '$agentName · готово',
                                      )
                                    : null,
                                onClose: () => showSheet(false),
                              ),
                      ),
                    ),
                  ),
                )
              : null,
          builder: (context, child) {
            final t = sheetT;
            return Stack(
              alignment: Alignment.topCenter,
              children: [
                Padding(
                  padding: EdgeInsets.only(top: voiceHeight),
                  child: IgnorePointer(
                    ignoring: voiceOnly,
                    child: ExcludeSemantics(
                      excluding: voiceOnly,
                      child: Stack(
                        alignment: Alignment.topCenter,
                        children: [
                          if (t < 1)
                            IgnorePointer(
                              ignoring: editor,
                              child: ExcludeSemantics(
                                excluding: editor,
                                child: Opacity(
                                  opacity: 1 - Curves.easeOut.transform(t),
                                  // Slide the two rows together. Keep the agent mounted
                                  // so a system event never resets its timer or animation.
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      top: _hudHeight * hudT,
                                    ),
                                    child: ClipRect(
                                      child: SizedBox(
                                        width: panelWidth,
                                        height: 254 + pinnedHeight,
                                        child: LayoutBuilder(
                                          builder: (_, constraints) =>
                                              regular(constraints.maxWidth),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (child != null)
                            IgnorePointer(
                              ignoring: t < .92,
                              child: ExcludeSemantics(
                                excluding: t < .92,
                                child: Opacity(
                                  opacity: const Interval(
                                    .18,
                                    1,
                                    curve: Curves.easeOut,
                                  ).transform(t),
                                  child: Transform.scale(
                                    alignment: Alignment.topCenter,
                                    scale: .83 + .17 * t,
                                    child: child,
                                  ),
                                ),
                              ),
                            ),
                          if (signal != null && hudT > 0)
                            Positioned(
                              top: _hudHeight * (hudT - 1),
                              width: 336,
                              height: _hudHeight,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: hideHud,
                                child: EventBanner(
                                  english: english,
                                  key: ValueKey(signal!.kind),
                                  event: signal!,
                                  prefs: prefs.events,
                                  accent: accent,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (voiceVisible)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: voiceHeight,
                    child: ColoredBox(
                      color: prefs.colors.background,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: VoiceStrip(
                          key: ValueKey(voice.phase),
                          voice: voice,
                          review: showOriginal,
                          expanded: expanded || editor,
                          onToggle: toggleUnderVoice,
                          onReview: showVoiceReview,
                          onClose: hideVoice,
                          colors: prefs.colors,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );

  Widget regular(double width) => Material(
    textStyle: TextStyle(fontFamily: "Segoe UI", color: ink, fontSize: 14),
    color: prefs.colors.background,
    child: MouseRegion(
      onEnter: (_) {
        hovering = true;
        wakeFromPointer();
      },
      onExit: (_) {
        hovering = false;
        if (!settling && !expanded) arm();
        gaze.value = Offset.zero;
      },
      onHover: (e) {
        panelActivity();
        if (sleep.value > 0) wakeFromPointer();
        gaze.value = Offset(
          (e.localPosition.dx - faceX(width)) / 65,
          (e.localPosition.dy - faceY) / 35,
        );
      },
      child: Listener(
        onPointerDown: (_) => panelActivity(),
        onPointerMove: (_) => panelActivity(),
        onPointerSignal: (_) => panelActivity(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onSecondaryTap: Desktop.menu,
          child: AnimatedBuilder(
            animation: movement,
            child: face(),
            builder: (context, child) {
              final t = progress.value;
              final d = drop;
              if (d == 1 && prefs.dropInfo) resize();
              const y = 0.0;
              final faceWidth = 35 + (portraitWidth - 39) * t;
              final faceHeight = faceWidth * 40 / 48;
              final small =
                  (1 - t / 0.48).clamp(0.0, 1.0) * (1 - d * 3).clamp(0.0, 1.0);
              final large = const Interval(
                0.57,
                1,
                curve: Curves.easeInOut,
              ).transform(t);
              final visible =
                  1 -
                  const Interval(
                    0.15,
                    0.81,
                    curve: Curves.easeInOut,
                  ).transform(d);
              return Semantics(
                container: true,
                excludeSemantics: motion.isAnimating || sleep.isAnimating,
                label: motion.isAnimating || sleep.isAnimating
                    ? "Oh My System"
                    : null,
                child: Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    if (small > 0)
                      Positioned(
                        top: y - 4,
                        width: telegramPeekVisible
                            ? 156 + extraWidth
                            : 156 -
                                  idleInset +
                                  musicWidth +
                                  focusWidth +
                                  pinWidth +
                                  messageWidth * banner,
                        height: 48,
                        child: Transform.scale(
                          scale: 1 - d * 0.75,
                          alignment: Alignment.topCenter,
                          child: Opacity(opacity: small, child: compact()),
                        ),
                      ),
                    if (large > 0)
                      Positioned(
                        top: y,
                        width: expandedWidth,
                        height: 200 + shelfHeight + pinnedHeight,
                        child: IgnorePointer(
                          ignoring: t < 0.85,
                          child: Opacity(
                            opacity: large,
                            child: Transform.scale(
                              scale:
                                  0.92 +
                                  0.08 * Curves.easeOutBack.transform(large),
                              alignment: Alignment.topCenter,
                              child: RepaintBoundary(
                                child: Row(
                                  children: [
                                    if (sideWidth > 0 && prefs.pinsOnLeft) sidePins(),
                                    SizedBox(
                                      width: portraitWidth,
                                      child: Align(
                                        alignment: Alignment.topCenter,
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 9,
                                          ),
                                          child: touch(
                                            'Telegram',
                                            () => openTelegram(
                                              telegram.alertChat ?? 0,
                                              telegram.alertMessage,
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 5,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: accent.withValues(
                                                  alpha: tgCount > 0
                                                      ? .16
                                                      : .06,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.send_rounded,
                                                    size: 16,
                                                    color: tgCount > 0
                                                        ? accent
                                                        : muted,
                                                  ),
                                                  if (tgCount > 0)
                                                    Text(
                                                      tgCount > 99
                                                          ? ' 99+'
                                                          : ' $tgCount',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: accent,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      width: coreWidth - portraitWidth,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: SizedBox(
                                          width: 380,
                                          height:
                                              200 + shelfHeight + pinnedHeight,
                                          child: Column(
                                            children: [
                                              SizedBox(
                                                height: 200,
                                                child: details(),
                                              ),
                                              if (shelfHeight > 0)
                                                activityShelf(),
                                              if (pinnedHeight > 0) pinnedRow(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (sideWidth > 0 && !prefs.pinsOnLeft) sidePins(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (large > 0)
                      Positioned(
                        top: faceY + faceHeight / 2 + 3,
                        left: faceX(width) - faceWidth * .4,
                        width: faceWidth * .8,
                        height: 5,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: ink.withValues(alpha: .065 * large),
                              borderRadius: const BorderRadius.all(
                                Radius.elliptical(34, 2.5),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (visible > 0)
                      Positioned(
                        key: const ValueKey('moving-face'),
                        left: faceX(width) - faceWidth / 2 + 40 * d,
                        top: faceY - faceHeight / 2 - 24 * d,
                        width: faceWidth,
                        height: faceHeight,
                        child: Opacity(
                          opacity: visible,
                          child: Transform.scale(
                            scale: 1 - d * 0.78,
                            child: FittedBox(
                              child: Semantics(
                                button: true,
                                label: tr(
                                  'Поиграть с Little One',
                                  'Play with Little One',
                                ),
                                child: child,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (d > 0.35)
                      Positioned(
                        top: y,
                        child: Opacity(
                          opacity: ((d - 0.35) / 0.65).clamp(0.0, 1.0),
                          child: prefs.dropInfo && !gameDrop
                              ? dropStatus()
                              : !gameDrop &&
                                    (dropMediaVisible || dropTelegramVisible)
                              ? SizedBox(
                                  height: 20,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (dropTelegramVisible)
                                        Icon(
                                          Icons.send_rounded,
                                          size: 13,
                                          color: accent,
                                        ),
                                      if (dropMediaVisible) ...[
                                        const SizedBox(width: 4),
                                        if (video)
                                          Icon(
                                            Icons.smart_display_rounded,
                                            color: accent,
                                            size: 16,
                                          )
                                        else
                                          DropRhythm(accent),
                                      ],
                                    ],
                                  ),
                                )
                              : Container(
                                  width: 42,
                                  height: 14,
                                  alignment: Alignment.topCenter,
                                  decoration: BoxDecoration(
                                    gradient: RadialGradient(
                                      center: const Alignment(0, -0.9),
                                      radius: 1.3,
                                      colors: [
                                        accent.withValues(
                                          alpha: unread ? 0.55 : 0.16,
                                        ),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                  child: Container(
                                    margin: const EdgeInsets.only(top: 3),
                                    height: 3,
                                    width: unread ? 12 : 7,
                                    decoration: BoxDecoration(
                                      color: accent.withValues(
                                        alpha: unread ? 1 : 0.62,
                                      ),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    if (d > .35 && (gameDrop || !prefs.dropHover))
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: 25,
                        child: Semantics(
                          button: true,
                          label: tr(
                            'Открыть остров',
                            'Open island',
                            'Відкрити острівець',
                          ),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: toggle,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// Only this small layer changes between session ticks. A wall clock keeps
/// angular velocity constant if the desktop compositor skips a frame.
class _AgentSpin extends StatefulWidget {
  const _AgentSpin({required this.color});
  final Color color;
  @override
  State<_AgentSpin> createState() => _AgentSpinState();
}

class _AgentSpinState extends State<_AgentSpin> {
  final watch = Stopwatch();
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (enabled) {
      watch.start();
    } else {
      watch.stop();
    }
  }

  @override
  void dispose() {
    watch.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _SpinPaint(widget.color, watch, watch.isRunning),
    );
  }
}

class _SpinPaint extends CustomPainter {
  _SpinPaint(this.color, this.watch, this.running)
    : super(repaint: running ? islandAmbientFrames : null);
  final Color color;
  final Stopwatch watch;
  final bool running;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawArc(
      (Offset.zero & size).deflate(1),
      (watch.elapsedMicroseconds % 1080000) * 6.283185307179586 / 1080000,
      4.27256,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_SpinPaint old) =>
      old.color != color || old.running != running;
}
