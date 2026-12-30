import 'telegram_client.dart';
class TelegramUserProfile {
 final int id; final String firstName,lastName,username,phoneNumber; final String? bio,avatarPath; final bool isVerified,isPremium; final String status;
 const TelegramUserProfile({required this.id,required this.firstName,required this.lastName,required this.username,required this.phoneNumber,required this.bio,required this.avatarPath,required this.isVerified,required this.isPremium,required this.status});
 String get displayName => '$firstName $lastName'.trim().isEmpty ? (username.isNotEmpty?username:'Пользователь') : '$firstName $lastName'.trim();
}
class TelegramUserAdapter {
 final TelegramClient client; TelegramUserAdapter(this.client);
 Future<TelegramUserProfile> load(int userId) async {
  final user=await client.getTelegramUser(userId); Map<String,dynamic> full={}; try{full=await client.getTelegramUserFullInfo(userId);}catch(_){}
  final photo=_map(user['profilePhoto']??user['profile_photo']); final small=_map(photo['small']); final fid=_int(small['id']); final avatar=fid==null?null:await client.downloadTelegramFile(fid);
  final status=_map(user['status']); final statusType=status['@type']?.toString()??'';
  final statusText=switch(statusType){'userStatusOnline'=>'В сети','userStatusOffline'=>'Не в сети','userStatusRecently'=>'Был(а) недавно','userStatusLastWeek'=>'Был(а) на этой неделе','userStatusLastMonth'=>'Был(а) в этом месяце',_=>'Статус не указан'};
  return TelegramUserProfile(id:userId,firstName:(user['firstName']??user['first_name']??'').toString(),lastName:(user['lastName']??user['last_name']??'').toString(),username:_username(user),phoneNumber:(user['phoneNumber']??user['phone_number']??'').toString(),bio:(full['bio']??full['about'])?.toString(),avatarPath:avatar,isVerified:user['isVerified']==true||user['is_verified']==true,isPremium:user['isPremium']==true||user['is_premium']==true,status:statusText);
 }
 static String _username(Map<String,dynamic> user){final usernames=_map(user['usernames']);final active=usernames['activeUsernames']??usernames['active_usernames'];if(active is List&&active.isNotEmpty)return active.first.toString();return (user['username']??'').toString();}
 static Map<String,dynamic> _map(dynamic value)=>value is Map?Map<String,dynamic>.from(value):<String,dynamic>{};
 static int? _int(dynamic value)=>value is num?value.toInt():int.tryParse(value?.toString()??'');
}
