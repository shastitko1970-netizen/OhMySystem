import 'package:flutter_test/flutter_test.dart';
import 'package:island_bot/telegram.dart';
import 'package:island_bot/telegram_panel.dart';
import 'package:island_bot/preferences.dart';
import 'package:material_ui/material_ui.dart';

class Sim extends TelegramService {
  final sent = <Map>[];
  @override
  Future<Map> call(String type, [Map args = const {}]) async {
    if (type == 'sendMessage') {
      sent.add(args);
      return {
        'id': 77,
        'sending_state': {'@type': 'messageSendingStatePending'},
      };
    }
    if (type == 'getChatHistory')
      return {
        'messages': [message(args['chat_id'], 1), message(args['chat_id'], 2)],
      };
    return {};
  }
}

Map message(int chat, int id) => {
  'id': id,
  'chat_id': chat,
  'date': DateTime.now().millisecondsSinceEpoch ~/ 1000,
  'is_outgoing': false,
  'content': {
    '@type': 'messageText',
    'text': {'text': 'message $chat $id'},
  },
};
Sim setup() {
  final s = Sim()
    ..state = 'Ready'
    ..online = true;
  for (final n in [1, 2]) {
    s.update({
      '@type': 'updateNewChat',
      'chat': {'id': n, 'title': 'Chat $n', 'unread_count': n},
    });
  }
  return s;
}

void main() {
  test('alerts require selected chats, deduplicate by chat and support mute and deletion', () async {
    final s = setup();
    s.selected.add(1);
    void incoming(int chat, int id) =>
        s.update({'@type': 'updateNewMessage', 'message': message(chat, id)});
    incoming(2, 5);
    expect(s.alertChat, isNull);
    incoming(1, 5);
    incoming(1, 5);
    expect(s.alertSerial, 1);
    expect((await s.handle(['poll', 0, -1]))['chats'].first['last'], '');
    s.selected.add(2);
    expect(s.unread, 3);
    incoming(2, 6);
    expect(s.alertChat, 2);
    s.update({
      '@type': 'updateDeleteMessages',
      'chat_id': 2,
      'is_permanent': true,
      'message_ids': [6],
    });
    expect(s.alertChat, isNull);
    s.config['until'] = DateTime.now().millisecondsSinceEpoch + 60000;
    incoming(1, 7);
    expect(s.alertChat, isNull);
    s.dismiss();
  });
  test('offline and duplicate replies are blocked, correct reply and recipient confirmed', () async {
    final s = setup();
    await s.history(1);
    s.online = false;
    await expectLater(s.reply(1, 2, 'hello', 'a'), throwsStateError);
    s.online = true;
    await s.reply(1, 2, 'hello', 'a');
    await expectLater(s.reply(1, 2, 'hello', 'b'), throwsStateError);
    s.update({
      '@type': 'updateMessageSendSucceeded',
      'message': message(1, 88),
      'old_message_id': 77,
    });
    expect(s.sending[1], 'sent');
    await expectLater(s.reply(1, 2, 'hello', 'a'), throwsStateError);
    expect(s.sent.single['chat_id'], 1);
    expect(s.sent.single['reply_to']['message_id'], 2);
  });
  testWidgets(
    'Launcher reads thread and requires a separate confirmation before reply',
    (t) async {
      final s = setup();
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 500,
              height: 440,
              child: TelegramPanel(
                const IslandColors(),
                () {},
                remote: s.handle,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Chat 1'));
      await t.pumpAndSettle();
      expect(find.text('message 1 2'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'check');
      await t.pump();
      await t.tap(find.byIcon(Icons.send_rounded).last);
      await t.pumpAndSettle();
      expect(s.sent, isEmpty);
      expect(find.textContaining('· Chat 1'), findsOneWidget);
      await t.tap(find.byType(FilledButton));
      await t.pumpAndSettle();
      expect(s.sent, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
}
