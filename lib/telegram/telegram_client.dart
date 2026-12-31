import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:tdlib/tdlib.dart' as td;

import 'telegram_client_config.dart';

/// Owns the process-wide TDLib runtime and one Telegram account client.
///
/// This layer is deliberately independent from the Messenger API and AppState.
/// Telegram chat IDs and updates must never be passed to the native backend.
class TelegramClient {
  final TelegramClientConfig config;
  final FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  td.Tdlib? _runtime;
  td.TdClient? _client;
  StreamSubscription<td.AuthorizationState>? _authorizationSubscription;
  final StreamController<td.AuthorizationState> _authorizationController =
      StreamController<td.AuthorizationState>.broadcast();
  final StreamController<Object> _errorController =
      StreamController<Object>.broadcast();

  Future<void>? _initializing;
  bool _parametersSubmitted = false;
  td.AuthorizationState? _lastAuthorizationState;

  TelegramClient({required this.config});

  Stream<td.AuthorizationState> get authorizationStates =>
      _authorizationController.stream;

  Stream<td.Update> get updates =>
      _client?.updates ?? const Stream<td.Update>.empty();

  Stream<Object> get errors => _errorController.stream;

  td.AuthorizationState? get authorizationState => _lastAuthorizationState;

  bool get isInitialized => _client != null;
  bool get isAuthorized =>
      _client?.authorizationState is td.AuthorizationStateReady;

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    if (!config.isConfigured) {
      throw StateError(
        'Telegram API credentials are missing. Configure '
        'TELEGRAM_API_ID and TELEGRAM_API_HASH at build time.',
      );
    }

    final supportDirectory = await getApplicationSupportDirectory();
    final telegramDirectory = Directory(
      '${supportDirectory.path}/telegram',
    );
    final databaseDirectory = Directory(
      '${telegramDirectory.path}/database',
    );
    final filesDirectory = Directory(
      '${telegramDirectory.path}/files',
    );
    await databaseDirectory.create(recursive: true);
    await filesDirectory.create(recursive: true);

    final encryptionKey = await _databaseEncryptionKey();
    _runtime = await td.Tdlib.start();
    _client = _runtime!.createClient();

    _authorizationSubscription = _client!.authorizationStates.listen(
      (state) {
        _lastAuthorizationState = state;
        _authorizationController.add(state);
        if (state is td.AuthorizationStateWaitTdlibParameters &&
            !_parametersSubmitted) {
          _parametersSubmitted = true;
          unawaited(_configure(
            databaseDirectory: databaseDirectory.path,
            filesDirectory: filesDirectory.path,
            encryptionKey: encryptionKey,
          ));
        }
      },
      onError: _errorController.add,
    );
  }

  Future<void> _configure({
    required String databaseDirectory,
    required String filesDirectory,
    required String encryptionKey,
  }) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      await _client!.invoke(
        td.SetTdlibParameters(
          useTestDc: false,
          databaseDirectory: databaseDirectory,
          filesDirectory: filesDirectory,
          databaseEncryptionKey: encryptionKey,
          useFileDatabase: true,
          useChatInfoDatabase: true,
          useMessageDatabase: true,
          // Secret chats are intentionally outside the first integration
          // scope; cloud chats, groups and channels remain available.
          useSecretChats: false,
          apiId: config.apiId,
          apiHash: config.apiHash,
          systemLanguageCode: Platform.localeName.replaceAll('_', '-'),
          deviceModel: Platform.operatingSystem,
          systemVersion: Platform.operatingSystemVersion,
          applicationVersion: packageInfo.version,
        ),
      );
    } catch (error) {
      _errorController.add(error);
    }
  }

  /// Loads the first page of Telegram's main chat list.
  /// Chat IDs remain scoped to TDLib and are never sent to the Messenger API.
  Future<List<Map<String, dynamic>>> loadChats({int limit = 50}) async {
    final client = _requireAuthorizedClient();
    final result = await client.api.getChats(limit: limit);
    final chats = <Map<String, dynamic>>[];
    for (final chatId in result.chatIds) {
      final chat = await client.api.getChat(chatId: chatId);
      final data = chat.toJson();
      final type = data['type'];
      if (type is Map && type['@type'] == 'chatTypeSupergroup') {
        final supergroupId =
            (type['supergroupId'] ?? type['supergroup_id']) as num?;
        if (supergroupId != null) {
          final supergroup = await client.api.getSupergroup(
            supergroupId: supergroupId.toInt(),
          );
          data['supergroupIsChannel'] = supergroup.isChannel;
        }
      }
      chats.add(data);
    }
    return chats;
  }

  /// Downloads a Telegram photo into TDLib's local file cache.
  Future<String?> downloadTelegramFile(int fileId) async {
    try {
      final file = await _requireAuthorizedClient().api.downloadFile(
        fileId: fileId,
        priority: 32,
        offset: 0,
        limit: 0,
        synchronous: true,
      );
      final local = file.toJson()['local'];
      if (local is Map) {
        final path = local['path']?.toString();
        final completed = local['isDownloadingCompleted'] == true ||
            local['is_downloading_completed'] == true;
        if (completed && path != null && path.isNotEmpty) return path;
      }
    } catch (error) {
      _errorController.add(error);
    }
    return null;
  }

  /// Loads recent messages for a Telegram chat, newest first as returned by TDLib.
  Future<List<Map<String, dynamic>>> loadChatHistory(int chatId, {int limit = 50, int fromMessageId = 0}) async {
    final client = _requireAuthorizedClient(); final messages = <Map<String, dynamic>>[];
    var cursor = fromMessageId; final target = limit.clamp(1, 1000);
    // TDLib can return a partial page; continue from the oldest returned message.
    while (messages.length < target) {
      final result = await client.api.getChatHistory(chatId: chatId, fromMessageId: cursor, offset: 0, limit: (target - messages.length).clamp(1, 100), onlyLocal: false);
      final batch = result.messages.map((item) => item.toJson()).toList(); if (batch.isEmpty) break;
      var added = 0;
      for (final item in batch) { final id = (item['id'] as num?)?.toInt(); if (id == null || messages.any((x) => x['id'] == id)) continue; messages.add(item); added++; }
      final oldestId = (batch.last['id'] as num?)?.toInt(); if (added == 0 || oldestId == null || oldestId == cursor) break; cursor = oldestId;
    }
    return messages;
  }
  Future<Map<String, dynamic>> getTelegramUser(int userId) async => (await _requireAuthorizedClient().api.getUser(userId: userId)).toJson();
  Future<Map<String, dynamic>> getTelegramUserFullInfo(int userId) async => (await _requireAuthorizedClient().api.getUserFullInfo(userId: userId)).toJson();
  Future<Map<String, dynamic>> getTelegramChat(int chatId) async => (await _requireAuthorizedClient().api.getChat(chatId: chatId)).toJson();
  Future<bool> isTelegramChannel(int chatId) async {
    final chat = await _requireAuthorizedClient().api.getChat(chatId: chatId); final type = chat.toJson()['type'];
    if (type is! Map || type['@type'] != 'chatTypeSupergroup') return false;
    final id = (type['supergroupId'] ?? type['supergroup_id']) as num?; if (id == null) return false;
    return (await _requireAuthorizedClient().api.getSupergroup(supergroupId: id.toInt())).isChannel;
  }
  Future<void> openChat(int chatId) async {
    await _requireAuthorizedClient().api.openChat(chatId: chatId);
  }
  Future<void> closeChat(int chatId) async {
    try {
      await _requireAuthorizedClient().api.closeChat(chatId: chatId);
    } catch (_) {}
  }
  Future<bool> isTelegramGroup(int chatId) async {
    final chat = await _requireAuthorizedClient().api.getChat(chatId: chatId);
    final type = chat.toJson()['type'];
    if (type is! Map) return false;
    if (type['@type'] == 'chatTypeBasicGroup') return true;
    if (type['@type'] != 'chatTypeSupergroup') return false;
    final id = (type['supergroupId'] ?? type['supergroup_id']) as num?;
    if (id == null) return false;
    return !(await _requireAuthorizedClient().api.getSupergroup(
      supergroupId: id.toInt(),
    )).isChannel;
  }

  /// Sends a text message, optionally replying to another message in the chat.
  Future<Map<String, dynamic>> sendTextMessage(
    int chatId,
    String text, {
    int? replyToMessageId,
  }) async {
    final value = text.trim();
    if (value.isEmpty) {
      throw ArgumentError.value(text, 'text', 'must not be empty');
    }
    final client = _requireAuthorizedClient();
    final replyTo = replyToMessageId == null
        ? null
        : td.InputMessageReplyToMessage(
            messageId: replyToMessageId,
            checklistTaskId: 0,
            pollOptionId: '',
          );
    final message = await client.api.sendMessage(
      chatId: chatId,
      replyTo: replyTo,
      inputMessageContent: td.InputMessageText(
        text: td.FormattedText(text: value, entities: const []),
        clearDraft: true,
      ),
    );
    return message.toJson();
  }

  td.FormattedText? _caption(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty ? null : td.FormattedText(text: text, entities: const []);
  }

  void _validateLocalFile(String filePath) {
    final path = filePath.trim();
    if (path.isEmpty || !File(path).existsSync()) {
      throw ArgumentError.value(filePath, 'filePath', 'file does not exist');
    }
  }

  Future<Map<String, dynamic>> _sendMedia(
    int chatId,
    td.InputMessageContent content,
  ) async {
    final message = await _requireAuthorizedClient().api.sendMessage(
      chatId: chatId,
      inputMessageContent: content,
    );
    return message.toJson();
  }

  /// Sends an image using Telegram's photo message type.
  Future<Map<String, dynamic>> sendTelegramPhoto(
    int chatId,
    String filePath, {
    String? caption,
  }) async {
    _validateLocalFile(filePath);
    return _sendMedia(
      chatId,
      td.InputMessagePhoto(
        photo: td.InputPhoto(
          photo: td.InputFileLocal(path: filePath.trim()),
          thumbnail: null,
          addedStickerFileIds: const [],
          width: 0,
          height: 0,
        ),
        caption: _caption(caption),
        showCaptionAboveMedia: false,
        selfDestructType: null,
        hasSpoiler: false,
      ),
    );
  }

  /// Sends a video using Telegram's native video message type.
  Future<Map<String, dynamic>> sendTelegramVideo(
    int chatId,
    String filePath, {
    String? caption,
  }) async {
    _validateLocalFile(filePath);
    return _sendMedia(
      chatId,
      td.InputMessageVideo(
        video: td.InputVideo(
          video: td.InputFileLocal(path: filePath.trim()),
          startTimestamp: 0,
          duration: 0,
          width: 0,
          height: 0,
          supportsStreaming: true,
        ),
        caption: _caption(caption),
        showCaptionAboveMedia: false,
        selfDestructType: null,
        hasSpoiler: false,
      ),
    );
  }

  /// Sends a music/audio file using Telegram's audio message type.
  Future<Map<String, dynamic>> sendTelegramAudio(
    int chatId,
    String filePath, {
    String? title,
    String performer = '',
    String? caption,
  }) async {
    _validateLocalFile(filePath);
    final fileName = filePath.split(Platform.pathSeparator).last;
    final inferredTitle = fileName.contains('.')
        ? fileName.substring(0, fileName.lastIndexOf('.'))
        : fileName;
    return _sendMedia(
      chatId,
      td.InputMessageAudio(
        audio: td.InputAudio(
          audio: td.InputFileLocal(path: filePath.trim()),
          albumCoverThumbnail: null,
          duration: 0,
          title: (title?.trim().isNotEmpty ?? false) ? title!.trim() : inferredTitle,
        performer: performer.trim(),
        ),
        caption: _caption(caption),
      ),
    );
  }

  /// Sends an audio recording as a Telegram voice note.
  /// Telegram accepts Opus/OGG, MP3 and M4A voice-note files.
  Future<Map<String, dynamic>> sendTelegramVoiceNote(
    int chatId,
    String filePath, {
    int durationSeconds = 0,
    String waveform = '',
    String? caption,
  }) async {
    _validateLocalFile(filePath);
    return _sendMedia(
      chatId,
      td.InputMessageVoiceNote(
        voiceNote: td.InputVoiceNote(
          voiceNote: td.InputFileLocal(path: filePath.trim()),
          duration: durationSeconds,
          waveform: waveform,
        ),
        caption: _caption(caption),
      ),
    );
  }

  /// Sends any other local file as a Telegram document.
  Future<Map<String, dynamic>> sendTelegramDocument(
    int chatId,
    String filePath, {
    String? caption,
  }) async {
    _validateLocalFile(filePath);
    return _sendMedia(
      chatId,
      td.InputMessageDocument(
        document: td.InputDocument(
          document: td.InputFileLocal(path: filePath.trim()),
          thumbnail: null,
          disableContentTypeDetection: false,
        ),
        caption: _caption(caption),
      ),
    );
  }

  /// Edits a text message. TDLib enforces ownership and chat permissions.
  Future<Map<String, dynamic>> editTextMessage(
    int chatId,
    int messageId,
    String text,
  ) async {
    final value = text.trim();
    if (value.isEmpty) {
      throw ArgumentError.value(text, 'text', 'must not be empty');
    }
    final message = await _requireAuthorizedClient().api.editMessageText(
      chatId: chatId,
      messageId: messageId,
      inputMessageContent: td.InputMessageText(
        text: td.FormattedText(text: value, entities: const []),
        clearDraft: false,
      ),
    );
    return message.toJson();
  }

  /// Deletes messages according to Telegram's own permission checks.
  Future<void> deleteTelegramMessages(
    int chatId,
    List<int> messageIds, {
    bool revoke = true,
  }) async {
    if (messageIds.isEmpty) return;
    await _requireAuthorizedClient().api.deleteMessages(
      chatId: chatId,
      messageIds: messageIds,
      revoke: revoke,
    );
  }

  /// Forwards messages between Telegram chats using TDLib.
  ///
  /// TDLib requires message IDs in strictly increasing order and limits each
  /// request to 100 messages. The original sender is preserved by default.
  Future<List<Map<String, dynamic>>> forwardTelegramMessages({
    required int fromChatId,
    required int toChatId,
    required List<int> messageIds,
    bool sendCopy = false,
    bool removeCaption = false,
  }) async {
    final ids = messageIds.toSet().toList()..sort();
    if (ids.isEmpty) return const [];
    if (ids.length > 100) {
      throw ArgumentError.value(
        ids.length,
        'messageIds',
        'at most 100 messages can be forwarded at once',
      );
    }
    final result = await _requireAuthorizedClient().api.forwardMessages(
      chatId: toChatId,
      fromChatId: fromChatId,
      messageIds: ids,
      sendCopy: sendCopy,
      removeCaption: removeCaption,
    );
    return result.messages
        .map((message) => message.toJson())
        .toList(growable: false);
  }

  /// Adds a standard emoji reaction to a Telegram message.
  Future<void> addTelegramReaction(
    int chatId,
    int messageId,
    String emoji,
  ) async {
    final value = emoji.trim();
    if (value.isEmpty) {
      throw ArgumentError.value(emoji, 'emoji', 'must not be empty');
    }
    await _requireAuthorizedClient().api.addMessageReaction(
      chatId: chatId,
      messageId: messageId,
      reactionType: td.ReactionTypeEmoji(emoji: value),
      isBig: false,
      updateRecentReactions: true,
    );
  }

  /// Removes the current account's selected standard emoji reaction.
  Future<void> removeTelegramReaction(
    int chatId,
    int messageId,
    String emoji,
  ) async {
    final value = emoji.trim();
    if (value.isEmpty) {
      throw ArgumentError.value(emoji, 'emoji', 'must not be empty');
    }
    await _requireAuthorizedClient().api.removeMessageReaction(
      chatId: chatId,
      messageId: messageId,
      reactionType: td.ReactionTypeEmoji(emoji: value),
    );
  }

  td.TdClient _requireAuthorizedClient() {
    final client = _requireClient();
    if (client.authorizationState is! td.AuthorizationStateReady) {
      throw StateError('Telegram account is not authorized yet.');
    }
    return client;
  }

  Future<String> _databaseEncryptionKey() async {
    const storageKey = 'telegram_tdlib_database_encryption_key';
    final stored = await _secureStorage.read(key: storageKey);
    if (stored != null && stored.isNotEmpty) return stored;

    final random = Random.secure();
    final generated = List<String>.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      growable: false,
    ).join();
    await _secureStorage.write(key: storageKey, value: generated);
    return generated;
  }

  Future<void> submitPhoneNumber(String phoneNumber) async {
    final client = _requireClient();
    await client.invoke(
      td.SetAuthenticationPhoneNumber(phoneNumber: phoneNumber.trim()),
    );
  }

  Future<void> submitAuthenticationCode(String code) async {
    final client = _requireClient();
    await client.invoke(td.CheckAuthenticationCode(code: code.trim()));
  }

  Future<void> submitPassword(String password) async {
    final client = _requireClient();
    await client.invoke(td.CheckAuthenticationPassword(password: password));
  }

  td.TdClient _requireClient() {
    final client = _client;
    if (client == null) {
      throw StateError('Telegram TDLib client is not initialized.');
    }
    return client;
  }

  Future<void> dispose() async {
    await _authorizationSubscription?.cancel();
    _authorizationSubscription = null;
    _lastAuthorizationState = null;

    final client = _client;
    _client = null;
    if (client != null && !client.isClosed) {
      await client.close();
    }

    final runtime = _runtime;
    _runtime = null;
    if (runtime != null) {
      await runtime.close();
    }

    await _authorizationController.close();
    await _errorController.close();
  }
}
