import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:tdlib/tdlib.dart' as td;

import '../../telegram/telegram_client.dart';

class TelegramScreen extends StatefulWidget {
  const TelegramScreen({super.key});

  @override
  State<TelegramScreen> createState() => _TelegramScreenState();
}

class _TelegramScreenState extends State<TelegramScreen> {
  late final TelegramClient _telegram;
  StreamSubscription<td.AuthorizationState>? _authSubscription;
  StreamSubscription<td.Update>? _updatesSubscription;
  td.AuthorizationState? _authorizationState;
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _lastNameController = TextEditingController();

  bool _initializing = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _chats = const [];

  @override
  void initState() {
    super.initState();
    _telegram = context.read<TelegramClient>();
    _authSubscription = _telegram.authorizationStates.listen(_onAuthorization);
    _start();
  }

  Future<void> _start() async {
    try {
      await _telegram.initialize();
      if (!mounted) return;
      _updatesSubscription = _telegram.updates.listen(_onUpdate);
      setState(() {
        _authorizationState = _telegram.authorizationState;
        _initializing = false;
      });
      if (_telegram.isAuthorized) await _loadChats();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _error = _friendlyError(error);
      });
    }
  }

  void _onAuthorization(td.AuthorizationState state) {
    if (!mounted) return;
    setState(() {
      _authorizationState = state;
      _error = null;
    });
    if (state is td.AuthorizationStateReady) {
      _loadChats();
    }
  }

  void _onUpdate(td.Update update) {
    final type = update.toJson()['@type']?.toString() ?? '';
    if (type == 'updateNewChat' ||
        type == 'updateChatLastMessage' ||
        type == 'updateChatPosition' ||
        type == 'updateChatTitle' ||
        type == 'updateChatPhoto') {
      _loadChats();
    }
  }

  Future<void> _loadChats() async {
    if (!_telegram.isAuthorized) return;
    try {
      final chats = await _telegram.loadChats();
      if (!mounted) return;
      setState(() => _chats = chats);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _friendlyError(error));
    }
  }

  Future<void> _submitAuth() async {
    final state = _authorizationState;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (state is td.AuthorizationStateWaitPhoneNumber) {
        await _telegram.submitPhoneNumber(_phoneController.text);
      } else if (state is td.AuthorizationStateWaitCode) {
        await _telegram.submitAuthenticationCode(_codeController.text);
      } else if (state is td.AuthorizationStateWaitPassword) {
        await _telegram.submitPassword(_passwordController.text);
      } else {
        throw StateError('Это состояние авторизации пока не поддерживается экраном.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _friendlyError(Object error) {
    final value = error.toString();
    return value.replaceFirst('Exception: ', '').replaceFirst('Bad state: ', '');
  }

  String _authTitle() {
    final state = _authorizationState;
    if (state is td.AuthorizationStateWaitPhoneNumber) return 'Номер телефона';
    if (state is td.AuthorizationStateWaitCode) return 'Код подтверждения';
    if (state is td.AuthorizationStateWaitPassword) return 'Облачный пароль';
    if (state is td.AuthorizationStateWaitRegistration) return 'Регистрация Telegram';
    if (state is td.AuthorizationStateWaitTdlibParameters) return 'Подключение к Telegram';
    return 'Авторизация Telegram';
  }

  String _authHint() {
    final state = _authorizationState;
    if (state is td.AuthorizationStateWaitPhoneNumber) {
      return 'Введите номер телефона в международном формате.';
    }
    if (state is td.AuthorizationStateWaitCode) {
      return 'Введите код, который Telegram отправил в активную сессию или другим доступным способом.';
    }
    if (state is td.AuthorizationStateWaitPassword) {
      return 'Введите пароль двухэтапной проверки Telegram.';
    }
    if (state is td.AuthorizationStateWaitRegistration) {
      return 'Этот номер ещё не зарегистрирован в Telegram. Регистрация через приложение будет добавлена отдельно.';
    }
    return 'TDLib запускается и подготавливает защищённую базу данных.';
  }

  TextEditingController? _activeController() {
    final state = _authorizationState;
    if (state is td.AuthorizationStateWaitPhoneNumber) return _phoneController;
    if (state is td.AuthorizationStateWaitCode) return _codeController;
    if (state is td.AuthorizationStateWaitPassword) return _passwordController;
    return null;
  }

  String _activeLabel() {
    final state = _authorizationState;
    if (state is td.AuthorizationStateWaitPhoneNumber) return 'Номер телефона';
    if (state is td.AuthorizationStateWaitCode) return 'Код из Telegram';
    return 'Облачный пароль';
  }

  TextInputType _activeKeyboard() {
    final state = _authorizationState;
    if (state is td.AuthorizationStateWaitPhoneNumber) return TextInputType.phone;
    if (state is td.AuthorizationStateWaitCode) return TextInputType.number;
    return TextInputType.visiblePassword;
  }

  String _lastMessageText(Map<String, dynamic>? message) {
    if (message == null) return 'Нет сообщений';
    final content = message['content'];
    if (content is Map && content['text'] is Map) {
      return (content['text'] as Map)['text']?.toString() ?? 'Сообщение';
    }
    final type = content is Map ? content['@type']?.toString() : null;
    if (type == 'messagePhoto') return 'Фото';
    if (type == 'messageVideo') return 'Видео';
    if (type == 'messageVoiceNote') return 'Голосовое сообщение';
    if (type == 'messageAudio') return 'Аудио';
    if (type == 'messageDocument') return 'Файл';
    return 'Сообщение';
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _updatesSubscription?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _firstNameController.dispose();
    _lastNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ready = _authorizationState is td.AuthorizationStateReady;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Telegram'),
        actions: [
          if (ready)
            IconButton(
              tooltip: 'Обновить чаты',
              onPressed: _loadChats,
              icon: const Icon(Icons.refresh_rounded),
            ),
        ],
      ),
      body: _initializing
          ? const Center(child: CircularProgressIndicator())
          : ready
              ? _buildConnected()
              : _buildAuthorization(),
    );
  }

  Widget _buildAuthorization() {
    final state = _authorizationState;
    final controller = _activeController();
    final supported = controller != null;
    final configured = _telegram.config.isConfigured;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.send_rounded, size: 58, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 18),
              Text(
                configured ? _authTitle() : 'Нужны API credentials',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 10),
              Text(
                configured
                    ? _authHint()
                    : 'Перед запуском укажи TELEGRAM_API_ID и TELEGRAM_API_HASH через --dart-define. Получить их можно на my.telegram.org.',
                textAlign: TextAlign.center,
              ),
              if (supported) ...[
                const SizedBox(height: 22),
                TextField(
                  controller: controller,
                  autofocus: true,
                  obscureText: state is td.AuthorizationStateWaitPassword,
                  keyboardType: _activeKeyboard(),
                  decoration: InputDecoration(
                    labelText: _activeLabel(),
                    border: const OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _submitAuth(),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _busy ? null : _submitAuth,
                  child: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Продолжить'),
                ),
              ],
              if (state is td.AuthorizationStateWaitRegistration) ...[
                const SizedBox(height: 16),
                const Text(
                  'Сейчас доступен вход в существующий аккаунт. Создание нового Telegram-аккаунта в этой первой версии не включено.',
                  textAlign: TextAlign.center,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildConnected() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_rounded,
                size: 52, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text('Telegram подключён',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text(
              'Telegram-чаты отображаются в общем списке «Чаты» вместе с переписками Messenger.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Вернуться к чатам'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChats() {
    return RefreshIndicator(
      onRefresh: _loadChats,
      child: _chats.isEmpty
          ? ListView(
              children: const [
                SizedBox(height: 180),
                Center(child: Text('Пока нет загруженных чатов')),
              ],
            )
          : ListView.separated(
              itemCount: _chats.length,
              separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
              itemBuilder: (context, index) {
                final chat = _chats[index];
                final title = chat['title']?.toString() ?? 'Telegram';
                final id = (chat['id'] as num?)?.toInt();
                final unread = ((chat['unreadCount'] ?? chat['unread_count']) as num?)?.toInt() ?? 0;
                final lastValue = chat['lastMessage'] ?? chat['last_message'];
                final last = lastValue is Map
                    ? Map<String, dynamic>.from(lastValue)
                    : null;
                if (id == null) return const SizedBox.shrink();
                return ListTile(
                  leading: CircleAvatar(
                    child: Text(title.isEmpty ? 'T' : title.substring(0, 1).toUpperCase()),
                  ),
                  title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    _lastMessageText(last),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: unread > 0
                      ? CircleAvatar(
                          radius: 11,
                          child: Text('$unread', style: const TextStyle(fontSize: 10)),
                        )
                      : null,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TelegramChatScreen(chatId: id, title: title),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

class TelegramChatScreen extends StatefulWidget {
  final int chatId;
  final String title;

  const TelegramChatScreen({
    super.key,
    required this.chatId,
    required this.title,
  });

  @override
  State<TelegramChatScreen> createState() => _TelegramChatScreenState();
}

class _TelegramChatScreenState extends State<TelegramChatScreen> {
  late final TelegramClient _telegram;
  final _messageController = TextEditingController();
  final _scrollController = ScrollController();
  StreamSubscription<td.Update>? _updatesSubscription;
  List<Map<String, dynamic>> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _telegram = context.read<TelegramClient>();
    _updatesSubscription = _telegram.updates.listen(_onUpdate);
    _loadHistory();
  }

  void _onUpdate(td.Update update) {
    final data = update.toJson();
    if (data['@type'] == 'updateNewMessage' &&
        (((data['message'] as Map?)?['chatId'] ??
                (data['message'] as Map?)?['chat_id']) == widget.chatId)) {
      _loadHistory();
    }
  }

  Future<void> _loadHistory() async {
    try {
      final messages = await _telegram.loadChatHistory(widget.chatId);
      if (!mounted) return;
      setState(() {
        _messages = messages.reversed.toList();
        _loading = false;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  String _messageText(Map<String, dynamic> message) {
    final content = message['content'];
    if (content is Map && content['text'] is Map) {
      return (content['text'] as Map)['text']?.toString() ?? '';
    }
    final type = content is Map ? content['@type']?.toString() : '';
    switch (type) {
      case 'messagePhoto': return 'Фото';
      case 'messageVideo': return 'Видео';
      case 'messageVoiceNote': return 'Голосовое сообщение';
      case 'messageAudio': return 'Аудио';
      case 'messageDocument': return 'Файл';
      case 'messageSticker': return 'Стикер';
      default: return 'Сообщение';
    }
  }

  Future<void> _send() async {
    final text = _messageController.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await _telegram.sendTextMessage(widget.chatId, text);
      _messageController.clear();
      await _loadHistory();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  void dispose() {
    _updatesSubscription?.cancel();
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          if (_error != null)
            MaterialBanner(
              content: Text(_error!),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _error = null),
                  child: const Text('Закрыть'),
                ),
              ],
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(12),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      final outgoing = (message['isOutgoing'] ?? message['is_outgoing']) == true;
                      return Align(
                        alignment: outgoing
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 320),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                          decoration: BoxDecoration(
                            color: outgoing
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Theme.of(context).colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(_messageText(message)),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _messageController,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Сообщение',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: _sending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
