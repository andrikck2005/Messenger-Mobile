/// Identifies which backend owns a chat ID.
///
/// Native Messenger IDs and Telegram TDLib IDs are separate namespaces. Keep
/// the source next to every ID so the two backends can never be confused.
enum ChatSource {
  messenger,
  telegram,
}

/// Telegram chat categories supported by the current Messenger UI.
///
/// Telegram may internally promote a basic group to a supergroup. That is
/// represented as [group] here; channels remain distinct.
enum TelegramChatKind {
  private,
  group,
  channel,
  secret,
  unsupported;

  static TelegramChatKind fromTdlib(
    Map<String, dynamic> chatType, {
    bool? supergroupIsChannel,
  }) {
    switch (chatType['@type']) {
      case 'chatTypePrivate':
        return TelegramChatKind.private;
      case 'chatTypeBasicGroup':
        return TelegramChatKind.group;
      case 'chatTypeSupergroup':
        if (supergroupIsChannel == null) {
          return TelegramChatKind.unsupported;
        }
        return supergroupIsChannel
            ? TelegramChatKind.channel
            : TelegramChatKind.group;
      case 'chatTypeSecret':
        return TelegramChatKind.secret;
      default:
        return TelegramChatKind.unsupported;
    }
  }
}

/// A chat identifier scoped to its data source.
///
/// TDLib chat IDs are 64-bit identifiers and must not be sent to the
/// Messenger API. Use this reference instead of passing a bare ID between
/// source-aware parts of the application.
class ChatReference {
  final ChatSource source;
  final int id;

  const ChatReference({
    required this.source,
    required this.id,
  });

  @override
  bool operator ==(Object other) =>
      other is ChatReference && other.source == source && other.id == id;

  @override
  int get hashCode => Object.hash(source, id);
}
