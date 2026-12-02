import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'models.dart';

abstract interface class LostRepository {
 Future<String> login(String email,String password);Future<void> register(String name,String email,String password);
 Future<List<LostItem>> board({String type='Все',String search='',String location='',int page=1});
 Future<List<LostItem>> myItems(String token);Future<List<Claim>> myClaims(String token);
 Future<LostItem> saveItem(String token,LostItem item);Future<void> closeItem(String token,int itemId);Future<Claim> createClaim(String token,int itemId,String message);
 Future<List<ChatMessage>> messages(String token,int claimId);Future<ChatMessage> sendMessage(String token,int claimId,String text);Future<String> uploadImage(String token,XFile file);Future<void> acceptClaim(String token,int claimId);
}
class MockLostRepository implements LostRepository {
 final items=<LostItem>[
 const LostItem(id:1,type:'Нашёл',title:'Чёрный кошелёк',description:'Небольшой кошелёк с картами, найден у входа в корпус.',location:'Корпус 1 · главный вход',date:'2026-11-30',imageUrl:'👛',ownerId:2,status:'Открыто'),
 const LostItem(id:2,type:'Потерял',title:'Флешка Kingston',description:'Чёрная флешка на 32 ГБ, возможно, в компьютерной лаборатории.',location:'Лаборатория 204',date:'2026-12-01',imageUrl:'💾',ownerId:3,status:'Открыто'),
 const LostItem(id:3,type:'Нашёл',title:'Зонт в клетку',description:'Зонт оставили после пары.',location:'Библиотека · 2 этаж',date:'2026-12-01',imageUrl:'☂️',ownerId:4,status:'Открыто'),
 const LostItem(id:4,type:'Потерял',title:'Синяя папка',description:'Папка с конспектами по базам данных.',location:'Аудитория 312',date:'2026-11-29',imageUrl:'📘',ownerId:5,status:'Открыто'),
 const LostItem(id:5,type:'Нашёл',title:'Наушники в футляре',description:'Белые беспроводные наушники.',location:'Столовая кампуса',date:'2026-11-28',imageUrl:'🎧',ownerId:6,status:'Возвращено')];
 final claims=<Claim>[];final chats=<int,List<ChatMessage>>{};int _id=10;
 @override Future<String> login(String email,String password)async{if(email.isEmpty||password.isEmpty)throw Exception('Введите email и пароль');return 'demo-token';}
 @override Future<void> register(String name,String email,String password)async{if(name.trim().isEmpty||!email.contains('@')||password.length<6)throw Exception('Проверьте имя, email и пароль');}
 @override Future<List<LostItem>> board({String type='Все',String search='',String location='',int page=1})async=>items.where((x)=>x.status!='Возвращено'&&(type=='Все'||x.type==type)&&(search.isEmpty||'${x.title} ${x.description}'.toLowerCase().contains(search.toLowerCase()))&&(location.isEmpty||x.location.toLowerCase().contains(location.toLowerCase()))).toList();
 @override Future<List<LostItem>> myItems(String token)async=>items.where((x)=>x.ownerId==99).toList();
 @override Future<List<Claim>> myClaims(String token)async=>List.unmodifiable(claims);
 @override Future<LostItem> saveItem(String token,LostItem item)async{final n=LostItem(id:item.id==0?++_id:item.id,type:item.type,title:item.title,description:item.description,location:item.location,date:item.date,imageUrl:item.imageUrl,ownerId:99,status:'Открыто');items.removeWhere((x)=>x.id==item.id&&item.id!=0);items.insert(0,n);return n;}
 @override Future<void> closeItem(String token,int itemId)async{final i=items.indexWhere((x)=>x.id==itemId);if(i>=0){final x=items[i];items[i]=LostItem(id:x.id,type:x.type,title:x.title,description:x.description,location:x.location,date:x.date,imageUrl:x.imageUrl,ownerId:x.ownerId,status:'Возвращено');}}
 @override Future<Claim> createClaim(String token,int itemId,String message)async{final item=items.firstWhere((x)=>x.id==itemId);final cl=Claim(id:++_id,itemId:itemId,message:message,status:'Ожидает',itemTitle:item.title,ownerId:item.ownerId);claims.add(cl);chats[cl.id]=[ChatMessage(id:++_id,claimId:cl.id,senderId:99,text:message,sentAt:DateTime.now().toIso8601String())];return cl;}
 @override Future<List<ChatMessage>> messages(String token,int claimId)async=>List.unmodifiable(chats[claimId]??[]);
 @override Future<ChatMessage> sendMessage(String token,int claimId,String text)async{final m=ChatMessage(id:++_id,claimId:claimId,senderId:99,text:text,sentAt:DateTime.now().toIso8601String());(chats[claimId]??=[]).add(m);return m;}
 @override Future<String> uploadImage(String token,XFile file)async=>'data:image/jpeg;base64,${base64Encode(await file.readAsBytes())}';
 @override Future<void> acceptClaim(String token,int claimId)async{final i=claims.indexWhere((x)=>x.id==claimId);if(i>=0){final x=claims[i];claims[i]=Claim(id:x.id,itemId:x.itemId,message:x.message,status:'Принята',itemTitle:x.itemTitle);await closeItem(token,x.itemId);}}
}
class HttpLostRepository implements LostRepository{
 HttpLostRepository(this.baseUrl);final String baseUrl;String? _token;String? get currentToken=>_token;void useToken(String token)=>_token=token;
 Uri _u(String p,[Map<String,String>? q])=>Uri.parse('$baseUrl$p').replace(queryParameters:q);
 Map<String,String> _h([String? t])=>{'Content-Type':'application/json',if((t??_token)!=null)'Authorization':'Bearer ${t??_token}'};
 dynamic _read(http.Response r){final d=r.body.isEmpty?{}:jsonDecode(r.body);if(r.statusCode<200||r.statusCode>=300)throw Exception(d is Map?(d['error']?['message']??'Ошибка сервера'):'Ошибка сервера');return d;}
 @override Future<String> login(String email,String password)async{final d=_read(await http.post(_u('/auth/login'),headers:_h(),body:jsonEncode({'email':email,'password':password})));_token=d['token'] as String;return _token!;}
 @override Future<void> register(String name,String email,String password)async{final d=_read(await http.post(_u('/auth/register'),headers:_h(),body:jsonEncode({'name':name,'email':email,'password':password})));_token=d['token'] as String;}
 @override Future<List<LostItem>> board({String type='Все',String search='',String location='',int page=1})async{final d=_read(await http.get(_u('/items',{'type':type=='Все'?'':type,'search':search,'location':location,'page':'$page','limit':'20'}),headers:_h()));return (d['items'] as List).map((x)=>LostItem.fromJson(x)).toList();}
 @override Future<List<LostItem>> myItems(String token)async{final d=_read(await http.get(_u('/items/mine'),headers:_h(token)));return (d['items'] as List).map((x)=>LostItem.fromJson(x)).toList();}
 @override Future<List<Claim>> myClaims(String token)async{final d=_read(await http.get(_u('/claims/mine'),headers:_h(token)));return (d['items'] as List).map((x)=>Claim.fromJson(x)).toList();}
 @override Future<LostItem> saveItem(String token,LostItem x)async{final body=jsonEncode({'type':x.type,'title':x.title,'description':x.description,'location':x.location,'date':x.date,'imageUrl':x.imageUrl,'status':x.status});final r=x.id==0?await http.post(_u('/items'),headers:_h(token),body:body):await http.put(_u('/items/${x.id}'),headers:_h(token),body:body);return LostItem.fromJson(_read(r));}
 @override Future<void> closeItem(String token,int itemId)async{_read(await http.put(_u('/items/$itemId'),headers:_h(token),body:jsonEncode({'status':'Возвращено'})));}
 @override Future<Claim> createClaim(String token,int itemId,String message)async=>Claim.fromJson(_read(await http.post(_u('/claims'),headers:_h(token),body:jsonEncode({'itemId':itemId,'message':message}))));
 @override Future<List<ChatMessage>> messages(String token,int claimId)async{final d=_read(await http.get(_u('/messages',{'claimId':'$claimId'}),headers:_h(token)));return (d['items'] as List).map((x)=>ChatMessage.fromJson(x)).toList();}
 @override Future<ChatMessage> sendMessage(String token,int claimId,String text)async=>ChatMessage.fromJson(_read(await http.post(_u('/messages'),headers:_h(token),body:jsonEncode({'claimId':claimId,'text':text}))));
 @override Future<String> uploadImage(String token,XFile file)async{final r=http.MultipartRequest('POST',_u('/files'))..headers['Authorization']='Bearer $token'..files.add(http.MultipartFile.fromBytes('file',await file.readAsBytes(),filename:file.name));final response=await http.Response.fromStream(await r.send());final d=_read(response);return '$baseUrl${d['url']}';}
 @override Future<void> acceptClaim(String token,int claimId)async{_read(await http.put(_u('/claims/$claimId'),headers:_h(token),body:jsonEncode({'status':'Принята'})));}
}
