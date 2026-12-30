import 'package:flutter_test/flutter_test.dart';
import 'package:messenger/telegram/telegram_chat_reference.dart';

void main() {
  group('TelegramChatKind.fromTdlib', () {
    test('maps private chats', () {
      expect(
        TelegramChatKind.fromTdlib(const {'@type': 'chatTypePrivate'}),
        TelegramChatKind.private,
      );
    });

    test('maps basic groups', () {
      expect(
        TelegramChatKind.fromTdlib(const {'@type': 'chatTypeBasicGroup'}),
        TelegramChatKind.group,
      );
    });

    test('maps promoted supergroups to the existing group UI', () {
      expect(
        TelegramChatKind.fromTdlib(
          const {'@type': 'chatTypeSupergroup'},
          supergroupIsChannel: false,
        ),
        TelegramChatKind.group,
      );
    });

    test('keeps channels distinct from groups', () {
      expect(
        TelegramChatKind.fromTdlib(
          const {'@type': 'chatTypeSupergroup'},
          supergroupIsChannel: true,
        ),
        TelegramChatKind.channel,
      );
    });

    test('does not guess a supergroup type without metadata', () {
      expect(
        TelegramChatKind.fromTdlib(const {'@type': 'chatTypeSupergroup'}),
        TelegramChatKind.unsupported,
      );
    });

    test('recognizes secret chats separately', () {
      expect(
        TelegramChatKind.fromTdlib(const {'@type': 'chatTypeSecret'}),
        TelegramChatKind.secret,
      );
    });
  });

  test('chat references include their source in equality', () {
    expect(
      const ChatReference(source: ChatSource.telegram, id: 42),
      const ChatReference(source: ChatSource.telegram, id: 42),
    );
    expect(
      const ChatReference(source: ChatSource.telegram, id: 42),
      isNot(const ChatReference(source: ChatSource.messenger, id: 42)),
    );
  });
}
