import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme.dart';
import '../../telegram/telegram_client.dart';
import '../../telegram/telegram_user_adapter.dart';
import '../../widgets/app_avatar.dart';
class TelegramUserProfileScreen extends StatefulWidget {
 final int userId; const TelegramUserProfileScreen({super.key,required this.userId});
 @override State<TelegramUserProfileScreen> createState()=>_TelegramUserProfileScreenState();
}
class _TelegramUserProfileScreenState extends State<TelegramUserProfileScreen> {
 TelegramUserProfile? _profile; String? _error; bool _loading=true;
 @override void initState(){super.initState();_load();}
 Future<void> _load() async {try{final p=await TelegramUserAdapter(context.read<TelegramClient>()).load(widget.userId);if(!mounted)return;setState(() { _profile = p; _loading = false; _error = null; });}catch(e){if(!mounted)return;setState(() { _loading = false; _error = e.toString(); });}}
 @override Widget build(BuildContext context) {
  final p=_profile;final subtle=AppTheme.subtleText(context);
  return Scaffold(appBar:AppBar(title:const Text('Профиль Telegram')),body:_loading?const Center(child:CircularProgressIndicator()):_error!=null&&p==null?Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.cloud_off_rounded,size:42),const SizedBox(height:12),Text(_error!,textAlign:TextAlign.center),const SizedBox(height:12),FilledButton.icon(onPressed:_load,icon:const Icon(Icons.refresh),label:const Text('Повторить'))]))):RefreshIndicator(onRefresh:_load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.fromLTRB(16,20,16,28),children:[
   Center(child:AppAvatar(name:p!.displayName,imageUrl:p.avatarPath,size:116)),const SizedBox(height:16),
   Row(mainAxisAlignment:MainAxisAlignment.center,children:[Flexible(child:Text(p.displayName,textAlign:TextAlign.center,style:const TextStyle(fontSize:23,fontWeight:FontWeight.w700))),if(p.isVerified)...[const SizedBox(width:5),Icon(Icons.verified_rounded,size:19,color:Theme.of(context).colorScheme.primary)],if(p.isPremium)...[const SizedBox(width:5),Icon(Icons.star_rounded,size:19,color:Theme.of(context).colorScheme.primary)]]),
   if(p.username.isNotEmpty)...[const SizedBox(height:5),Text('@${p.username.replaceFirst(RegExp(r'^@'),'')}',textAlign:TextAlign.center,style:TextStyle(color:subtle,fontSize:14))],
   const SizedBox(height:6),Text(p.status,textAlign:TextAlign.center,style:TextStyle(color:subtle,fontSize:12.5)),const SizedBox(height:22),
   Container(decoration:BoxDecoration(color:AppTheme.surfaceCard(context),borderRadius:BorderRadius.circular(18)),child:Column(children:[
    if(p.bio?.trim().isNotEmpty??false)_ProfileInfo(label:'О себе',value:p.bio!.trim(),icon:Icons.info_outline_rounded),
    if(p.phoneNumber.isNotEmpty)...[if(p.bio?.trim().isNotEmpty??false)Divider(height:1,color:AppTheme.styleOf(context).divider),_ProfileInfo(label:'Телефон',value:p.phoneNumber,icon:Icons.phone_outlined)],
    if((p.bio?.trim().isEmpty??true)&&p.phoneNumber.isEmpty)const Padding(padding:EdgeInsets.all(18),child:Text('Дополнительная информация не указана')),
   ]))
  ])));
 }
}
class _ProfileInfo extends StatelessWidget {
 final String label,value;final IconData icon;const _ProfileInfo({required this.label,required this.value,required this.icon});
 @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.all(16),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[Icon(icon,size:20,color:Theme.of(context).colorScheme.primary),const SizedBox(width:13),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:TextStyle(fontSize:12,color:AppTheme.subtleText(context))),const SizedBox(height:3),Text(value,style:const TextStyle(fontSize:14.5,height:1.35))]))]));
}
