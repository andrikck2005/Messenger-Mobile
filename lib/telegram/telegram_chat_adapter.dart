import '../models/chat.dart';
import 'telegram_client.dart';

/// Converts TDLib chat payloads to the app's existing Chat model.
class TelegramChatAdapter {
  final TelegramClient client;
  const TelegramChatAdapter(this.client);

  Future<List<Chat>> adaptChats(List<Map<String, dynamic>> values) async {
    final result = <Chat>[];
    for (final value in values) {
      final type = _map(value['type']);
      final kind = switch (type['@type']) {
        'chatTypePrivate' => 'private',
        'chatTypeBasicGroup' => 'group',
        'chatTypeSupergroup' =>
          value['supergroupIsChannel'] == true ? 'channel' : 'group',
        _ => 'unsupported',
      };
      if (kind == 'unsupported') continue;
      final id = _int(value['id']);
      if (id == null) continue;
      final last = _map(value['lastMessage'] ?? value['last_message']);
      final content = _map(last['content']);
      final formatted = _map(content['text']);
      final date = _int(last['date']);
      final unread = _int(value['unreadCount'] ?? value['unread_count']) ?? 0;
      final title = value['title']?.toString().trim();
      final photo = _map(value['photo']);
      final smallPhoto = _map(photo['small']);
      final photoId = _int(smallPhoto['id']);
      String? avatarPath;
      if (photoId != null) avatarPath = await client.downloadTelegramFile(photoId);
      final positions = value['positions'];
      final pinned = positions is List &&
          positions.whereType<Map>().any((item) =>
              item['isPinned'] == true || item['is_pinned'] == true);
      final peerId = kind == 'private'
          ? _int(type['userId'] ?? type['user_id'])
          : null;
      final notification = _map(
        value['notificationSettings'] ?? value['notification_settings'],
      );
      final muteFor =
          _int(notification['muteFor'] ?? notification['mute_for']) ?? 0;
      result.add(Chat(
        id: id,
        source: 'telegram',
        title: title == null || title.isEmpty ? 'Telegram' : title,
        avatarUrl: avatarPath,
        lastMessage: _messagePreview(content, formatted),
        lastMessageAt: date == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(date * 1000),
        peerId: peerId,
        unreadCount: unread,
        chatType: kind,
        membersCount: _int(value['memberCount'] ?? value['member_count']),
        isPinned: pinned,
        isMuted: muteFor > 0,
      ));
    }
    return result;
  }

  static String? _messagePreview(
    Map<String, dynamic> content,
    Map<String, dynamic> formatted,
  ) {
    final type = content['@type']?.toString() ?? '';
    final text = formatted['text']?.toString();
    if (text != null && text.isNotEmpty) return text;
    return switch (type) {
      'messagePhoto' => 'Фото',
      'messageVideo' => 'Видео',
      'messageVoiceNote' => 'Голосовое сообщение',
      'messageAudio' => 'Аудио',
      'messageDocument' => 'Файл',
      'messageSticker' => 'Стикер',
      'messageAnimation' => 'GIF',
      'messageVideoNote' => 'Видеосообщение',
      _ => null,
    };
  }

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  static int? _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}
