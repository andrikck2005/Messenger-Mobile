import 'dart:async';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:tdlib/tdlib.dart' as td;

import '../../telegram/telegram_client.dart';
import '../../telegram/telegram_message_adapter.dart';
import '../../telegram/telegram_user_adapter.dart';
import 'telegram_user_profile_screen.dart';
import '../../widgets/app_avatar.dart';
import '../../widgets/message_bubble.dart';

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

class TelegramChatScreen extends StatefulWidget { final int chatId; final String title; const TelegramChatScreen({super.key,required this.chatId,required this.title}); @override State<TelegramChatScreen> createState()=>_TelegramChatScreenState(); }
class _TelegramChatScreenState extends State<TelegramChatScreen> {
 late final TelegramClient _telegram; late final TelegramMessageAdapter _adapter; final _messageController=TextEditingController(); final _scrollController=ScrollController(); final _voiceRecorder=AudioRecorder(); StreamSubscription<td.Update>? _updatesSubscription; Timer? _voiceUiTimer; final Stopwatch _voiceStopwatch=Stopwatch(); final List<TelegramAdaptedMessage> _messages=[];
 bool _loading=true,_loadingOlder=false,_hasMore=true,_sending=false,_refreshing=false,_isChannel=false,_isGroup=false,_recordingVoice=false,_cancelVoice=false,_voicePressReleased=false; String? _error,_chatAvatar; int? _replyToMessageId; String? _replyToText; int get _oldestMessageId=>_messages.isEmpty?0:_messages.first.message.id;
 @override void initState(){super.initState();_telegram=context.read<TelegramClient>();_adapter=TelegramMessageAdapter(_telegram);_scrollController.addListener(_onScroll);_updatesSubscription=_telegram.updates.listen(_onUpdate);_openChat();_loadHistory();}
 Future<void> _openChat() async {try{await _telegram.openChat(widget.chatId);final raw=await _telegram.getTelegramChat(widget.chatId);final photo=raw['photo'];final small=photo is Map?photo['small']:null;final fid=small is Map?(small['id'] as num?)?.toInt():null;final channel=await _telegram.isTelegramChannel(widget.chatId);final group=await _telegram.isTelegramGroup(widget.chatId);final avatar=fid==null?null:await _telegram.downloadTelegramFile(fid);if(mounted)setState(() {_isChannel=channel;_isGroup=group;_chatAvatar=avatar;});}catch(_){}}
 void _onScroll(){if(_scrollController.hasClients&&_scrollController.position.pixels>=_scrollController.position.maxScrollExtent-160)_loadOlder();}
 void _onUpdate(td.Update u){final d=u.toJson();final t=d['@type']?.toString();final m=d['message'];if(t=='updateNewMessage'&&m is Map){final id=(m['chatId']??m['chat_id']) as num?;if(id?.toInt()==widget.chatId)_appendIncoming(m);}else if(t=='updateMessageContent'||t=='updateMessageEdited'||t=='updateMessageInteractionInfo'){final id=(d['chatId']??d['chat_id']) as num?;if(id?.toInt()==widget.chatId)_refreshHistory();}}
 Future<void> _appendIncoming(Map raw) async {final item=await _adapter.adapt(Map<String,dynamic>.from(raw));if(!mounted||_messages.any((e)=>e.message.id==item.message.id))return;setState(()=>_messages.add(item));}
 Future<void> _refreshHistory() async {if(_refreshing)return;_refreshing=true;try{final raw=await _telegram.loadChatHistory(widget.chatId,limit:50);final converted=await Future.wait(raw.map(_adapter.adapt));if(!mounted)return;final byId={for(final item in _messages)item.message.id:item};for(final item in converted){byId[item.message.id]=item;}final sorted=byId.values.toList()..sort((a,b)=>a.message.id.compareTo(b.message.id));setState(()=>_messages..clear()..addAll(sorted));}catch(_){}finally{_refreshing=false;}}
 Future<void> _loadHistory() async {try{final raw=await _telegram.loadChatHistory(widget.chatId,limit:50);final converted=await Future.wait(raw.map(_adapter.adapt));if(!mounted)return;setState(() {_messages..clear()..addAll(converted.reversed);_loading=false;_hasMore=raw.length>=50;_error=null;});}catch(e){if(mounted)setState(() {_loading=false;_error=e.toString();});}}
 Future<void> _loadOlder() async {if(_loadingOlder||!_hasMore||_messages.isEmpty)return;setState(()=>_loadingOlder=true);try{final raw=await _telegram.loadChatHistory(widget.chatId,limit:50,fromMessageId:_oldestMessageId);final converted=await Future.wait(raw.map(_adapter.adapt));if(!mounted)return;final known=_messages.map((x)=>x.message.id).toSet();final older=converted.reversed.where((x)=>!known.contains(x.message.id)).toList();setState(() {_messages.insertAll(0,older);_hasMore=raw.length>=50&&older.isNotEmpty;});}catch(e){if(mounted)setState(()=>_error=e.toString());}finally{if(mounted)setState(()=>_loadingOlder=false);}}
 void _openSenderProfile(TelegramAdaptedMessage item) {
  if (item.senderIsChat || item.message.senderId <= 0 || item.isOutgoing) return;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => TelegramUserProfileScreen(userId: item.message.senderId)));
 }
 Future<void> _send() async {final text=_messageController.text.trim();if(text.isEmpty||_sending)return;setState(()=>_sending=true);try{await _telegram.sendTextMessage(widget.chatId,text,replyToMessageId:_replyToMessageId);_messageController.clear();if(mounted)setState(() {_replyToMessageId=null;_replyToText=null;});await _refreshHistory();}catch(e){if(mounted)setState(()=>_error=e.toString());}finally{if(mounted)setState(()=>_sending=false);}}
 Future<void> _startVoiceRecording() async {
  _voicePressReleased = false;
  if (_sending || _recordingVoice) return;
  try {
   final permitted = await _voiceRecorder.hasPermission();
   if (!permitted) {
    if (mounted) setState(() => _error = 'Нет доступа к микрофону. Разрешите запись звука в настройках устройства.');
    return;
   }
   final directory = await getTemporaryDirectory();
   final path = '${directory.path}/telegram_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
   await _voiceRecorder.start(
    const RecordConfig(
     encoder: AudioEncoder.aacLc,
     bitRate: 64000,
     sampleRate: 48000,
     numChannels: 1,
     autoGain: true,
     echoCancel: true,
     noiseSuppress: true,
    ),
    path: path,
   );
   _voiceStopwatch
    ..reset()
    ..start();
   if (!mounted) {
    await _voiceRecorder.cancel();
    return;
   }
   setState(() {
    _recordingVoice = true;
    _cancelVoice = false;
   });
   _voiceUiTimer?.cancel();
   _voiceUiTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
    if (mounted) setState(() {});
   });
   if (_voicePressReleased) {
    await _finishVoiceRecording(cancel: _cancelVoice);
   }
  } catch (error) {
   if (mounted) setState(() => _error = 'Не удалось начать запись: $error');
  }
 }

 void _moveVoiceRecording(LongPressMoveUpdateDetails details) {
  if (!_recordingVoice) return;
  final shouldCancel = details.localOffsetFromOrigin.dx < -90;
  if (shouldCancel != _cancelVoice) {
   setState(() => _cancelVoice = shouldCancel);
  }
 }

 Future<void> _finishVoiceRecording({required bool cancel}) async {
  if (!_recordingVoice) return;
  _voiceUiTimer?.cancel();
  _voiceUiTimer = null;
  _voiceStopwatch.stop();
  final duration = _voiceStopwatch.elapsed.inSeconds.clamp(1, 3599);
  setState(() {
   _recordingVoice = false;
   _cancelVoice = false;
   _sending = !cancel;
  });
  try {
   if (cancel) {
    await _voiceRecorder.cancel();
    return;
   }
   final path = await _voiceRecorder.stop();
   if (path == null || path.isEmpty) {
    throw StateError('Запись не сохранилась.');
   }
   await _telegram.sendTelegramVoiceNote(
    widget.chatId,
    path,
    durationSeconds: duration,
   );
   await _refreshHistory();
  } catch (error) {
   if (mounted) setState(() => _error = 'Не удалось отправить голосовое: $error');
  } finally {
   if (mounted) setState(() => _sending = false);
  }
 }

 Widget _voiceRecordButton() {
  return GestureDetector(
   onLongPressStart: (_) => _startVoiceRecording(),
   onLongPressMoveUpdate: _moveVoiceRecording,
   onLongPressEnd: (_) { _voicePressReleased = true; if (_recordingVoice) _finishVoiceRecording(cancel: _cancelVoice); },
   child: Tooltip(
    message: 'Удерживайте для записи, сдвиньте влево для отмены',
    child: CircleAvatar(
     radius: 24,
     backgroundColor: _recordingVoice
      ? Theme.of(context).colorScheme.error
      : Theme.of(context).colorScheme.primary,
     child: Icon(
      _recordingVoice
       ? (_cancelVoice ? Icons.delete_outline_rounded : Icons.mic_rounded)
       : Icons.mic_none_rounded,
      color: Theme.of(context).colorScheme.onPrimary,
     ),
    ),
   ),
  );
 }

 Future<void> _pickAndSendDocument() async {
  if (_sending) return;
  final kind = await showModalBottomSheet<String>(
   context: context,
   builder: (sheetContext) => SafeArea(
    child: Column(
     mainAxisSize: MainAxisSize.min,
     children: [
      ListTile(leading: const Icon(Icons.photo_outlined), title: const Text('Фото'), onTap: () => Navigator.pop(sheetContext, 'photo')),
      ListTile(leading: const Icon(Icons.videocam_outlined), title: const Text('Видео'), onTap: () => Navigator.pop(sheetContext, 'video')),
      ListTile(leading: const Icon(Icons.audiotrack_rounded), title: const Text('Аудиофайл'), onTap: () => Navigator.pop(sheetContext, 'audio')),
      ListTile(leading: const Icon(Icons.mic_none_rounded), title: const Text('Голосовое сообщение'), onTap: () => Navigator.pop(sheetContext, 'voice')),
      ListTile(leading: const Icon(Icons.attach_file_rounded), title: const Text('Другой файл'), onTap: () => Navigator.pop(sheetContext, 'document')),
     ],
    ),
   ),
  );
  if (!mounted || kind == null) return;
  try {
   final pickerType = switch (kind) {
    'photo' => FileType.image,
    'video' => FileType.video,
    'audio' || 'voice' => FileType.audio,
    _ => FileType.any,
   };
   final pickedFile = await FilePicker.pickFile(type: pickerType);
   if (!mounted || pickedFile == null) return;
   final path = pickedFile.path;
   if (path == null || path.isEmpty) {
    setState(() => _error = 'Не удалось получить путь к выбранному файлу.');
    return;
   }
   setState(() => _sending = true);
   switch (kind) {
    case 'photo':
     await _telegram.sendTelegramPhoto(widget.chatId, path);
     break;
    case 'video':
     await _telegram.sendTelegramVideo(widget.chatId, path);
     break;
    case 'audio':
     await _telegram.sendTelegramAudio(widget.chatId, path);
     break;
    case 'voice':
     await _telegram.sendTelegramVoiceNote(widget.chatId, path);
     break;
    default:
     await _telegram.sendTelegramDocument(widget.chatId, path);
   }
   await _refreshHistory();
  } catch (error) {
   if (mounted) setState(() => _error = error.toString());
  } finally {
   if (mounted) setState(() => _sending = false);
  }
 }

 Future<void> _forwardMessage(TelegramAdaptedMessage item) async {
  final chats = await _telegram.loadChats();
  if (!mounted) return;
  final destination = await showModalBottomSheet<int>(
   context: context,
   isScrollControlled: true,
   builder: (sheetContext) => SafeArea(
    child: SizedBox(
     height: MediaQuery.of(sheetContext).size.height * 0.65,
     child: Column(children: [
      const ListTile(title: Text('Переслать в чат')),
      Expanded(child: ListView.builder(
       itemCount: chats.length,
       itemBuilder: (context, index) {
        final chat = chats[index];
        final id = (chat['id'] as num?)?.toInt();
        if (id == null || id == widget.chatId) return const SizedBox.shrink();
        return ListTile(
         leading: const CircleAvatar(child: Icon(Icons.person_outline)),
         title: Text(chat['title']?.toString() ?? 'Telegram'),
         onTap: () => Navigator.pop(sheetContext, id),
        );
       },
      )),
     ]),
    ),
   ),
  );
  if (!mounted || destination == null) return;
  await _telegram.forwardTelegramMessages(
   fromChatId: widget.chatId,
   toChatId: destination,
   messageIds: [item.message.id],
  );
  if (mounted) {
   ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Сообщение переслано')),
   );
  }
 }

 Future<void> _showMessageActions(TelegramAdaptedMessage item) async {
  final action=await showModalBottomSheet<String>(context:context,builder:(sheetContext)=>SafeArea(child:Column(mainAxisSize:MainAxisSize.min,children:[
   ListTile(leading:const Icon(Icons.reply_rounded),title:const Text('Ответить'),onTap:()=>Navigator.pop(sheetContext,'reply')),
   ListTile(leading:const Icon(Icons.add_reaction_outlined),title:const Text('Поставить реакцию'),onTap:()=>Navigator.pop(sheetContext,'reaction')),
   ListTile(leading:const Icon(Icons.forward_rounded),title:const Text('Переслать'),onTap:()=>Navigator.pop(sheetContext,'forward')),
   if(item.isOutgoing) ListTile(leading:const Icon(Icons.edit_outlined),title:const Text('Изменить текст'),onTap:()=>Navigator.pop(sheetContext,'edit')),
   ListTile(leading:const Icon(Icons.delete_outline),title:const Text('Удалить'),onTap:()=>Navigator.pop(sheetContext,'delete')),
  ])));
  if(!mounted||action==null)return;
  try {
   if(action=='reply') {
    setState(() {_replyToMessageId=item.message.id;_replyToText=item.message.quoteText;});
   } else if(action=='forward') {
    await _forwardMessage(item);
   } else if(action=='reaction') {
    await _telegram.addTelegramReaction(widget.chatId,item.message.id,'👍');
    await _refreshHistory();
   } else if(action=='delete') {
    await _telegram.deleteTelegramMessages(widget.chatId,[item.message.id]);
    await _refreshHistory();
   } else if(action=='edit'&&item.isOutgoing) {
    final controller=TextEditingController(text:item.message.text??'');
    final value=await showDialog<String>(context:context,builder:(dialogContext)=>AlertDialog(
     title:const Text('Изменить сообщение'),
     content:TextField(controller:controller,autofocus:true,maxLines:5),
     actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('Отмена')),TextButton(onPressed:()=>Navigator.pop(dialogContext,controller.text),child:const Text('Сохранить'))],
    ));
    controller.dispose();
    if(value!=null&&value.trim().isNotEmpty){await _telegram.editTextMessage(widget.chatId,item.message.id,value);await _refreshHistory();}
   }
  } catch(e) {if(mounted)setState(()=>_error=e.toString());}
 }
 @override void dispose(){_updatesSubscription?.cancel();_voiceUiTimer?.cancel();if(_recordingVoice)unawaited(_voiceRecorder.cancel());unawaited(_voiceRecorder.dispose());_scrollController.removeListener(_onScroll);_scrollController.dispose();_messageController.dispose();_telegram.closeChat(widget.chatId);super.dispose();}
 @override
 Widget build(BuildContext context) {
  return Scaffold(
   appBar: AppBar(
    titleSpacing: 0,
    title: Row(
     children: [
      AppAvatar(name: widget.title, imageUrl: _chatAvatar, size: 36),
      const SizedBox(width: 10),
      Expanded(
       child: Text(
        widget.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
       ),
      ),
     ],
    ),
   ),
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
       : _messages.isEmpty
        ? const Center(child: Text('Пока нет сообщений'))
        : ListView.builder(
           controller: _scrollController,
           reverse: true,
           padding: const EdgeInsets.symmetric(vertical: 10),
           itemCount: _messages.length + (_loadingOlder ? 1 : 0),
           itemBuilder: (context, index) {
            if (index >= _messages.length) {
             return const Padding(
              padding: EdgeInsets.all(14),
              child: Center(
               child: CircularProgressIndicator(strokeWidth: 2),
              ),
             );
            }

            final item = _messages[_messages.length - 1 - index];
            final older = index + 1 < _messages.length
             ? _messages[_messages.length - 2 - index]
             : null;
            final grouped = _isGroup || _isChannel || item.senderIsChat;
            final showSender = (_isChannel || _isGroup) &&
             !item.isOutgoing &&
             grouped &&
             (older == null ||
              older.message.senderId != item.message.senderId);
            final showAvatar = (_isGroup || _isChannel) &&
             !item.isOutgoing &&
             grouped &&
             (index == 0 ||
              _messages[_messages.length - index].message.senderId !=
               item.message.senderId);
            final avatar = AppAvatar(
             name: item.message.senderNickname ?? 'Пользователь',
             imageUrl: item.avatarPath,
             size: 28,
            );
            final tappableAvatar = GestureDetector(
             onTap: item.senderIsChat ? null : () => _openSenderProfile(item),
             child: avatar,
            );
            final leading = (!_isGroup && !_isChannel) || item.isOutgoing
             ? null
             : (_isChannel
                ? tappableAvatar
                : (showAvatar ? tappableAvatar : const SizedBox(width: 28)));

            return MessageBubble(
             message: item.message,
             isMine: item.isOutgoing,
             showSender: showSender,
             isChannel: _isChannel,
             leadingAvatar: leading,
             onSenderTap: item.senderIsChat
              ? null
              : () => _openSenderProfile(item),
             imageUrls: item.imagePaths,
             showStatus: false,
             onLongPress: () => _showMessageActions(item),
             canReact: true,
             onReactionTap: (emoji) => _telegram.addTelegramReaction(
              widget.chatId,
              item.message.id,
              emoji,
             ),
            );
           },
          ),
     ),
     SafeArea(
      top: false,
      child: Padding(
       padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
       child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
         if (_replyToMessageId != null)
          Row(
           children: [
            const Icon(Icons.reply_rounded, size: 16),
            const SizedBox(width: 6),
            Expanded(
             child: Text(
              _replyToText ?? 'Ответ',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
             ),
            ),
            IconButton(
             onPressed: () => setState(() {
              _replyToMessageId = null;
              _replyToText = null;
             }),
             icon: const Icon(Icons.close_rounded, size: 18),
            ),
           ],
          ),
         Row(
          children: [
           IconButton(
            onPressed: _sending || _recordingVoice
             ? null
             : _pickAndSendDocument,
            tooltip: 'Прикрепить файл',
            icon: const Icon(Icons.attach_file_rounded),
           ),
           if (_recordingVoice)
            Expanded(
             child: Row(
              children: [
               Icon(
                Icons.circle,
                color: _cancelVoice
                 ? Theme.of(context).colorScheme.error
                 : Colors.red,
                size: 10,
               ),
               const SizedBox(width: 8),
               Text(
                _cancelVoice
                 ? 'Отпустите, чтобы отменить'
                 : 'Запись голосового  ${_voiceStopwatch.elapsed.inMinutes.toString().padLeft(2, '0')}:${(_voiceStopwatch.elapsed.inSeconds % 60).toString().padLeft(2, '0')}',
                style: TextStyle(
                 color: _cancelVoice
                  ? Theme.of(context).colorScheme.error
                  : null,
                ),
               ),
               const Spacer(),
               const Icon(Icons.chevron_left_rounded),
              ],
             ),
            )
           else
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
              onChanged: (_) {
               if (mounted) setState(() {});
              },
              onSubmitted: (_) => _send(),
             ),
            ),
           const SizedBox(width: 8),
           if (_messageController.text.trim().isEmpty && !_recordingVoice)
            _voiceRecordButton()
           else
            IconButton.filled(
             onPressed: _sending || _recordingVoice ? null : _send,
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
        ],
       ),
      ),
     ),
    ],
   ),
  );
 }
}
