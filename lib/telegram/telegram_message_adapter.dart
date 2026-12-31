import '../models/message.dart';
import 'telegram_client.dart';

class TelegramSenderProfile {
  final String name;
  final String? avatarPath;

  const TelegramSenderProfile({required this.name, this.avatarPath});
}

class TelegramAdaptedMessage {
  final Message message;
  final String? avatarPath;
  final bool isOutgoing;
  final bool senderIsChat;
  final List<String> imagePaths;

  const TelegramAdaptedMessage({
    required this.message,
    this.avatarPath,
    required this.isOutgoing,
    required this.senderIsChat,
    this.imagePaths = const [],
  });
}

/// Maps Telegram's message content variants to the app's existing Message model.
/// Telegram file IDs are resolved through TDLib's local file cache; no Telegram
/// identifier or file path is sent to the Messenger backend.
class TelegramMessageAdapter {
  final TelegramClient client;
  final Map<String, TelegramSenderProfile> _profiles = {};

  TelegramMessageAdapter(this.client);

  Future<TelegramAdaptedMessage> adapt(Map<String, dynamic> raw) async {
    final sender = _map(raw['senderId'] ?? raw['sender_id']);
    final senderType = sender['@type']?.toString() ?? '';
    final senderId = _int(
          sender['userId'] ??
              sender['chatId'] ??
              sender['user_id'] ??
              sender['chat_id'],
        ) ??
        0;
    final profile = await _profile(senderType, senderId);
    final content = _map(raw['content']);
    final type = content['@type']?.toString() ?? '';
    final caption = _formattedText(content['caption']);
    final body = _formattedText(content['text']);
    final media = await _adaptMedia(type, content);
    final contentText = body.isNotEmpty
        ? body
        : caption.isNotEmpty
        ? caption
        : _contentDescription(type, content);

    final date = _int(raw['date']) ?? 0;
    final outgoing =
        raw['isOutgoing'] == true || raw['is_outgoing'] == true;
    final reply = _map(raw['replyTo'] ?? raw['reply_to']);
    final replyMessage = _map(reply['message']);
    final forward = _map(raw['forwardInfo'] ?? raw['forward_info']);
    final forwardOrigin = _map(
      forward['origin'] ?? forward['from'] ?? forward['sender'],
    );
    final forwardName = _forwardName(forwardOrigin);
    final message = Message(
      id: _int(raw['id']) ?? 0,
      chatId: _int(raw['chatId'] ?? raw['chat_id']) ?? 0,
      senderId: senderId,
      senderNickname: profile.name,
      text: contentText,
      mediaUrl: media.imagePaths.isEmpty ? null : media.imagePaths.first,
      mediaUrls: media.imagePaths,
      mediaItems: media.items,
      audioUrl: media.audioPath,
      audioDuration: media.audioDuration,
      videoNoteUrl: media.videoNotePath,
      videoNoteDuration: media.videoNoteDuration,
      videoUrl: media.videoPath,
      videoName: media.videoName,
      videoSize: media.videoSize,
      videoThumbnailUrl: media.videoThumbnailPath,
      musicUrl: media.musicPath,
      musicName: media.musicName,
      musicSize: media.musicSize,
      createdAt: DateTime.fromMillisecondsSinceEpoch(date * 1000),
      replyToId: _int(reply['messageId'] ?? reply['message_id']),
      replyToNickname: _replySenderName(replyMessage),
      replyToText: _replyPreview(replyMessage),
      editedAt: _date(raw['editDate'] ?? raw['edit_date']),
      forwardedFromNickname: forwardName,
      isPinned: raw['isPinned'] == true || raw['is_pinned'] == true,
      status: outgoing ? 'sent' : 'read',
    );

    return TelegramAdaptedMessage(
      message: message,
      avatarPath: profile.avatarPath,
      isOutgoing: outgoing,
      senderIsChat: senderType == 'messageSenderChat',
      imagePaths: media.imagePaths,
    );
  }

  Future<_AdaptedMedia> _adaptMedia(
    String type,
    Map<String, dynamic> content,
  ) async {
    final images = <String>[];
    final items = <MessageMediaItem>[];
    String? audioPath;
    int? audioDuration;
    String? videoNotePath;
    int? videoNoteDuration;
    String? videoPath;
    String? videoName;
    int? videoSize;
    String? videoThumbnailPath;
    String? musicPath;
    String? musicName;
    int? musicSize;

    Future<String?> download(dynamic file) async {
      final id = _int(_map(file)['id']);
      return id == null ? null : client.downloadTelegramFile(id);
    }

    switch (type) {
      case 'messagePhoto':
        final photo = _map(content['photo']);
        final sizes = photo['sizes'];
        if (sizes is List) {
          for (final size in sizes) {
            final path = await download(_map(size)['photo']);
            if (path != null && !images.contains(path)) images.add(path);
          }
        }
        if (images.isNotEmpty) {
          items.addAll(
            images.map((path) => MessageMediaItem(type: 'image', url: path)),
          );
        }
      case 'messageVideo':
        final video = _map(content['video']);
        videoPath = await download(video['video']);
        videoName = _string(video['fileName'] ?? video['file_name']);
        videoSize = _int(_map(video['video'])['size']);
        videoThumbnailPath = await download(
          _map(video['thumbnail'])['file'],
        );
        if (videoPath != null) {
          items.add(MessageMediaItem(
            type: 'video',
            url: videoPath,
            thumbnailUrl: videoThumbnailPath,
            name: videoName,
            size: videoSize,
          ));
        }
      case 'messageVoiceNote':
        final voice = _map(content['voiceNote'] ?? content['voice_note']);
        audioPath = await download(voice['voice']);
        audioDuration = _int(voice['duration']);
        if (audioPath != null) {
          items.add(MessageMediaItem(type: 'voice', url: audioPath));
        }
      case 'messageAudio':
        final audio = _map(content['audio']);
        musicPath = await download(audio['audio']);
        musicName = _string(audio['fileName'] ?? audio['file_name']) ??
            _string(audio['title']);
        musicSize = _int(_map(audio['audio'])['size']);
        if (musicPath != null) {
          items.add(MessageMediaItem(
            type: 'audio',
            url: musicPath,
            name: musicName,
            size: musicSize,
          ));
        }
      case 'messageVideoNote':
        final note = _map(content['videoNote'] ?? content['video_note']);
        videoNotePath = await download(note['video']);
        videoNoteDuration = _int(note['duration']);
        if (videoNotePath != null) {
          items.add(MessageMediaItem(type: 'video_note', url: videoNotePath));
        }
      case 'messageAnimation':
        final animation = _map(content['animation']);
        videoPath = await download(animation['animation']);
        videoName = _string(animation['fileName'] ?? animation['file_name']);
        videoThumbnailPath = await download(
          _map(animation['thumbnail'])['file'],
        );
        if (videoPath != null) {
          items.add(MessageMediaItem(
            type: 'animation',
            url: videoPath,
            thumbnailUrl: videoThumbnailPath,
            name: videoName,
          ));
        }
      case 'messageDocument':
        final document = _map(content['document']);
        final path = await download(document['document']);
        final name = _string(document['fileName'] ?? document['file_name']);
        final size = _int(_map(document['document'])['size']);
        if (path != null) {
          items.add(MessageMediaItem(
            type: 'document',
            url: path,
            name: name,
            size: size,
          ));
        }
      case 'messageSticker':
        final sticker = _map(content['sticker']);
        final path = await download(sticker['sticker']);
        if (path != null) {
          items.add(MessageMediaItem(type: 'sticker', url: path));
        }
    }

    return _AdaptedMedia(
      imagePaths: images,
      items: items,
      audioPath: audioPath,
      audioDuration: audioDuration,
      videoNotePath: videoNotePath,
      videoNoteDuration: videoNoteDuration,
      videoPath: videoPath,
      videoName: videoName,
      videoSize: videoSize,
      videoThumbnailPath: videoThumbnailPath,
      musicPath: musicPath,
      musicName: musicName,
      musicSize: musicSize,
    );
  }

  Future<TelegramSenderProfile> _profile(String type, int id) async {
    final key = '$type:$id';
    final cached = _profiles[key];
    if (cached != null) return cached;

    try {
      if (type == 'messageSenderUser' && id > 0) {
        final user = await client.getTelegramUser(id);
        final first = (user['firstName'] ?? user['first_name'] ?? '').toString();
        final last = (user['lastName'] ?? user['last_name'] ?? '').toString();
        final photo = _map(user['profilePhoto'] ?? user['profile_photo']);
        final avatarId = _int(_map(photo['small'])['id']);
        final avatar = avatarId == null
            ? null
            : await client.downloadTelegramFile(avatarId);
        final name = '$first $last'.trim();
        return _profiles[key] = TelegramSenderProfile(
          name: name.isEmpty ? 'Пользователь' : name,
          avatarPath: avatar,
        );
      }
      if (type == 'messageSenderChat' && id != 0) {
        final chat = await client.getTelegramChat(id);
        final photo = _map(chat['photo']);
        final avatarId = _int(_map(photo['small'])['id']);
        final avatar = avatarId == null
            ? null
            : await client.downloadTelegramFile(avatarId);
        return _profiles[key] = TelegramSenderProfile(
          name: chat['title']?.toString() ?? 'Канал',
          avatarPath: avatar,
        );
      }
    } catch (_) {
      // A deleted or inaccessible sender must not prevent message rendering.
    }
    return _profiles[key] = TelegramSenderProfile(
      name: type == 'messageSenderChat' ? 'Канал' : 'Пользователь',
    );
  }

  static String _contentDescription(
    String type,
    Map<String, dynamic> content,
  ) {
    return switch (type) {
      'messagePhoto' => 'Фото',
      'messageVideo' => 'Видео',
      'messageVoiceNote' => 'Голосовое сообщение',
      'messageAudio' => 'Аудио',
      'messageDocument' => _string(
            _map(content['document'])['fileName'] ??
                _map(content['document'])['file_name'],
          ) ??
          'Файл',
      'messageSticker' => 'Стикер',
      'messageAnimation' => 'GIF',
      'messageVideoNote' => 'Видеосообщение',
      'messageLocation' => 'Геопозиция',
      'messageVenue' => 'Место',
      'messageContact' => 'Контакт',
      'messagePoll' => _string(_map(content['poll'])['question']) ?? 'Опрос',
      'messageChecklist' => 'Список задач',
      'messageStory' => 'История',
      'messageUnsupported' => 'Неподдерживаемое сообщение Telegram',
      _ => 'Сообщение',
    };
  }

  static String _formattedText(Map<String, dynamic> value) =>
      value['text']?.toString() ?? '';

  static String? _replySenderName(Map<String, dynamic> message) {
    final sender = _map(message['senderId'] ?? message['sender_id']);
    final type = sender['@type']?.toString() ?? '';
    if (type == 'messageSenderChat') return 'Чат Telegram';
    return null;
  }

  static String? _replyPreview(Map<String, dynamic> message) {
    final content = _map(message['content']);
    final type = content['@type']?.toString() ?? '';
    final text = _formattedText(_map(content['text']));
    if (text.isNotEmpty) return text;
    return _contentDescription(type, content);
  }

  static String? _forwardName(Map<String, dynamic> origin) {
    final type = origin['@type']?.toString() ?? '';
    if (type == 'messageForwardOriginUser') return 'Пользователь Telegram';
    if (type == 'messageForwardOriginChat') return 'Чат Telegram';
    if (type == 'messageForwardOriginChannel') return 'Канал Telegram';
    return null;
  }

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  static DateTime? _date(dynamic value) {
    final seconds = _int(value);
    return seconds == null || seconds <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  }

  static String? _string(dynamic value) {
    final result = value?.toString().trim();
    return result == null || result.isEmpty ? null : result;
  }

  static int? _int(dynamic value) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }
}

class _AdaptedMedia {
  final List<String> imagePaths;
  final List<MessageMediaItem> items;
  final String? audioPath;
  final int? audioDuration;
  final String? videoNotePath;
  final int? videoNoteDuration;
  final String? videoPath;
  final String? videoName;
  final int? videoSize;
  final String? videoThumbnailPath;
  final String? musicPath;
  final String? musicName;
  final int? musicSize;

  const _AdaptedMedia({
    required this.imagePaths,
    required this.items,
    this.audioPath,
    this.audioDuration,
    this.videoNotePath,
    this.videoNoteDuration,
    this.videoPath,
    this.videoName,
    this.videoSize,
    this.videoThumbnailPath,
    this.musicPath,
    this.musicName,
    this.musicSize,
  });
}
