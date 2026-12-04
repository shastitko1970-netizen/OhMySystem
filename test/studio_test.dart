import 'dart:io';

import 'package:flutter/services.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/ai_panel.dart';
import '../lib/ai_actions.dart';
import '../lib/voice_options.dart';
import '../lib/l10n.dart';

class Demo extends OmsAi {
  @override
  Future<bool> connected() async => true;
  @override
  Future<Map<String, List<String>>> models() async => {
    'gpt-6.2-sol': ['low', 'high'],
    'gpt-6.2-astra': ['high', 'max'],
  };
}

void main() {
  test('templates and voice commands preserve ordinary speech', () {
    const options = VoiceOptions(dictionary: r'@отчёт = Итоги\nПланы');
    expect(options.apply('Отчёт.'), 'Итоги\nПланы');
    expect(options.apply('мой отчёт'), 'мой отчёт');
    expect(voiceEdit('Сделай списком.', 'a,b'), '• a\n• b');
    expect(voiceEdit('uppercase', 'hello'), 'HELLO');
    expect(voiceEdit('hello', 'world'), isNull);
    expect(
      OmsAi.decodeModels(
        '{"models":[{"visibility":"list","slug":"demo","supported_reasoning_levels":[{"effort":"high"}]},{"visibility":"hide","slug":"hidden"}]}',
      ),
      {
        'demo': ['high'],
      },
    );
  });
  for (final width in [696, 460]) {
    testWidgets('AI workspace $width', (t) async {
      if (Platform.environment['OMS_RENDER'] == '1') await loadFonts(t);
      final old = uiLanguage;
      uiLanguage = 'ru';
      addTearDown(() => uiLanguage = old);
      await t.binding.setSurfaceSize(Size(width.toDouble(), 456));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Segoe UI'),
          home: RepaintBoundary(
            key: key,
            child: ActionPanel(
              client: Demo(),
              dir: Directory('test'),
              source: '',
              scope: 'all',
              saved: false,
              close: () {},
              search: (_, _) {},
              transcript: () async => 'Привет',
            ),
          ),
        ),
      );
      await t.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      });
      await t.pumpAndSettle();
      expect(find.textContaining('ChatGPT'), findsWidgets);
      await t.tap(find.byIcon(Icons.mic_none_rounded));
      await t.pumpAndSettle();
      expect(find.text('Привет'), findsOneWidget);
      for (final view in ['main', 'settings']) {
        if (view == 'settings') {
          await t.tap(find.byIcon(Icons.tune_rounded));
          await t.pumpAndSettle();
          expect(find.byType(DropdownButton<String>), findsNWidgets(2));
        }
        if (Platform.environment['OMS_RENDER'] == '1' && width == 696)
          await t.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage();
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('.tools/studio-$view.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
      }
    });
  }
}

Future<void> loadFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    final root = Platform.environment['FLUTTER_ROOT'] ?? 'C:/dev/flutter';
    for (final font in {
      'Segoe UI': 'C:/Windows/Fonts/segoeui.ttf',
      'Consolas': 'C:/Windows/Fonts/consola.ttf',
      'MaterialIcons':
          '$root/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
    }.entries) {
      final bytes = File(font.value).readAsBytesSync();
      await (FontLoader(
        font.key,
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
}
