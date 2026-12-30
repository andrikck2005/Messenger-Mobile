import '../models/message.dart';
import 'telegram_client.dart';
class TelegramSenderProfile { final String name; final String? avatarPath; const TelegramSenderProfile({required this.name,this.avatarPath}); }
class TelegramAdaptedMessage {
 final Message message; final String? avatarPath; final bool isOutgoing; final bool senderIsChat; final List<String> imagePaths;
 const TelegramAdaptedMessage({required this.message,this.avatarPath,required this.isOutgoing,required this.senderIsChat,this.imagePaths=const []});
}
class TelegramMessageAdapter {
 final TelegramClient client; final Map<String,TelegramSenderProfile> _profiles={};
 TelegramMessageAdapter(this.client);
 Future<TelegramAdaptedMessage> adapt(Map<String,dynamic> raw) async {
  final sender=_map(raw['senderId']??raw['sender_id']); final senderType=sender['@type']?.toString()??'';
  final senderId=_int(sender['userId']??sender['chatId']??sender['user_id']??sender['chat_id'])??0;
  final profile=await _profile(senderType,senderId); final content=_map(raw['content']); final type=content['@type']?.toString()??'';
  final formatted=_map(content['text']); var text=formatted['text']?.toString();
  if(text==null||text.isEmpty) text=_map(content['caption'])['text']?.toString(); text??=_label(type);
  final images=<String>[];
  if(type=='messagePhoto'){final sizes=_map(content['photo'])['sizes']; if(sizes is List&&sizes.isNotEmpty){final fileId=_int(_map(_map(sizes.last)['photo'])['id']); if(fileId!=null){final path=await client.downloadTelegramFile(fileId);if(path!=null)images.add(path);}}}
  final date=_int(raw['date'])??0; final outgoing=raw['isOutgoing']==true||raw['is_outgoing']==true;
  final message=Message(id:_int(raw['id'])??0,chatId:_int(raw['chatId']??raw['chat_id'])??0,senderId:senderId,senderNickname:profile.name,text:text,mediaUrls:images,mediaUrl:images.isEmpty?null:images.first,createdAt:DateTime.fromMillisecondsSinceEpoch(date*1000),status:outgoing?'sent':'read');
  return TelegramAdaptedMessage(message:message,avatarPath:profile.avatarPath,isOutgoing:outgoing,senderIsChat:senderType=='messageSenderChat',imagePaths:images);
 }
 Future<TelegramSenderProfile> _profile(String type,int id) async {
  final key='$type:$id'; if(_profiles.containsKey(key))return _profiles[key]!;
  try {
   if(type=='messageSenderUser'&&id>0){final u=await client.getTelegramUser(id);final first=(u['firstName']??u['first_name']??'').toString();final last=(u['lastName']??u['last_name']??'').toString();final photo=_map(u['profilePhoto']??u['profile_photo']);final fid=_int(_map(photo['small'])['id']);final avatar=fid==null?null:await client.downloadTelegramFile(fid);final name='$first $last'.trim();return _profiles[key]=TelegramSenderProfile(name:name.isEmpty?'Пользователь':name,avatarPath:avatar);}
   if(type=='messageSenderChat'&&id!=0){final chat=await client.getTelegramChat(id);final photo=_map(chat['photo']);final fid=_int(_map(photo['small'])['id']);final avatar=fid==null?null:await client.downloadTelegramFile(fid);return _profiles[key]=TelegramSenderProfile(name:chat['title']?.toString()??'Канал',avatarPath:avatar);}
  }catch(_){}
  return _profiles[key]=TelegramSenderProfile(name:type=='messageSenderChat'?'Канал':'Пользователь');
 }
 static String _label(String t)=>switch(t){'messagePhoto'=>'Фото','messageVideo'=>'Видео','messageVoiceNote'=>'Голосовое сообщение','messageAudio'=>'Аудио','messageDocument'=>'Файл','messageSticker'=>'Стикер','messageAnimation'=>'GIF','messageVideoNote'=>'Видеосообщение','messageLocation'=>'Геопозиция','messageContact'=>'Контакт','messagePoll'=>'Опрос',_=>'Сообщение'};
 static Map<String,dynamic> _map(dynamic v)=>v is Map?Map<String,dynamic>.from(v):<String,dynamic>{};
 static int? _int(dynamic v)=>v is num?v.toInt():int.tryParse(v?.toString()??'');
}
