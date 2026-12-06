import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() => runApp(const FlowerAuto());
typedef Json = Map<String, dynamic>;
const _channel = MethodChannel('flowerauto/native');

class Native {
  static Future<dynamic> call(String method, [Json args = const {}]) async {
    final raw = await _channel.invokeMethod<String>(method, jsonEncode(args));
    return raw == null ? null : jsonDecode(raw);
  }
  static Future<List<Json>> list(String method, [Json args = const {}]) async =>
      ((await call(method,args)) as List).cast<Json>();
}
String value(Json j,String k) => j[k]?.toString() ?? '';
String stamp(dynamic ms) {
  if(ms is! int || ms==0) return '-';
  final d=DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int n)=>n.toString().padLeft(2,'0');
  return '${d.month}/${d.day} ${two(d.hour)}:${two(d.minute)}';
}
String source(String s)=> switch(s) {'KAKAO'=>'카카오톡','SMS'=>'문자','MANUAL'=>'수동',_=>s};
String status(String s)=>switch(s) {
  'WAITING'=>'주문대기','REVIEW'=>'확인필요','CHANGE_REVIEW'=>'변경·취소 확인',
  'CANCELLED'=>'취소','APPLIED'=>'변경 반영','REJECTED'=>'반려',
  'PENDING'=>'분석대기','FAILED'=>'분석실패','ORDER'=>'주문 관련','NOT_ORDER'=>'일반 메시지',_=>s};
String money(dynamic x) {
  if(x==null || x.toString().isEmpty) return '미확인';
  final n=int.tryParse(x.toString());
  if(n==null) return x.toString();
  return '${n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',')}원';
}
const fields={'product':'제품','price':'가격(원)','date':'주문요청일','time':'주문요청시간','place':'장소','ribbon':'리본메시지','notes':'비고'};

class FlowerAuto extends StatelessWidget {
  const FlowerAuto({super.key});
  ThemeData theme(Brightness b) => ThemeData(
    useMaterial3:true,
    colorScheme:ColorScheme.fromSeed(seedColor:const Color(0xff365e4d),brightness:b),
    textTheme: const TextTheme(bodyMedium:TextStyle(fontSize:17),bodyLarge:TextStyle(fontSize:18),titleMedium:TextStyle(fontSize:19,fontWeight:FontWeight.w600),titleLarge:TextStyle(fontSize:23,fontWeight:FontWeight.w700),labelLarge:TextStyle(fontSize:16)),
    inputDecorationTheme:const InputDecorationTheme(border:OutlineInputBorder()),
    cardTheme:const CardThemeData(elevation:0,margin:EdgeInsets.symmetric(vertical:6)),
  );
  @override Widget build(BuildContext context)=>MaterialApp(
    title:'FlowerAuto',debugShowCheckedModeBanner:false,
    theme:theme(Brightness.light),darkTheme:theme(Brightness.dark),
    locale:const Locale('ko','KR'),supportedLocales:const [Locale('ko','KR')],
    localizationsDelegates:GlobalMaterialLocalizations.delegates,
    home:const Home(),
  );
}
class Home extends StatefulWidget {
  const Home({super.key});
  @override State<Home> createState()=>_HomeState();
}
class _HomeState extends State<Home> with WidgetsBindingObserver {
  int tab=0,groupLimit=300,orderLimit=500;
  bool loading=false,initial=true;
  List<Json> groups=[],orders=[],usage=[];
  Json settings={};
  String search='',sourceFilter='전체',orderFilter='전체',error='';
  Timer? timer;
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);
    refresh();timer=Timer.periodic(const Duration(seconds:5),(_)=>refresh());
  }
  @override void dispose(){timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed) refresh();}
  Future<void> refresh() async {
    if(loading)return;loading=true;
    try {
      final g=await Native.list('groups',{'limit':groupLimit});
      final o=await Native.list('orders',{'limit':orderLimit});
      final s=await Native.call('settings') as Json;
      final u=tab==2?await Native.list('usage'):usage;
      if(mounted)setState((){groups=g;orders=o;settings=s;usage=u;initial=false;error='';});
    }catch(e){if(mounted)setState((){error='데이터를 읽지 못했습니다. 다시 시도해주세요.';initial=false;});}
    finally{loading=false;}
  }
  void toast(String msg){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(msg)));}
  Future<bool> act(String method,[Json args=const {}]) async {
    try{await Native.call(method,args);await refresh();return true;}
    catch(e){toast(e is PlatformException ? (e.message??'처리 실패'):'처리 실패');return false;}
  }
  Future<void> manual({Json? group}) async {
    final sender=TextEditingController(text:group==null?'':value(group,'sender'));
    final body=TextEditingController();
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('메시지 수동 추가'),
      content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:sender,decoration:const InputDecoration(labelText:'발신자 (선택)'),readOnly:group!=null),
        const SizedBox(height:12),
        TextField(controller:body,minLines:5,maxLines:12,decoration:const InputDecoration(labelText:'원본 메시지',hintText:'주문 내용을 붙여넣으세요.')),
        const SizedBox(height:12),const Text('자동 분석을 켜면 주문정보를 추출합니다. API가 꺼져 있으면 분석대기로 저장됩니다.'),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장 및 분석'))],
    ));
    final text=body.text.trim(),who=sender.text.trim();sender.dispose();body.dispose();
    if(accepted==true && text.isNotEmpty){
      if(await act('manual',{'sender':who,'text':text,if(group!=null)'group':group['group']})){
        toast('메시지를 저장했습니다. 분석 결과는 주문현황에 표시됩니다.');
      }
    }
  }
  Future<void> edit(Json o) async {
    final cs={for(final k in fields.keys) k:TextEditingController(text:value(o,k))};
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('주문 정보 수정'),
      content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        for(final e in fields.entries) Padding(padding:const EdgeInsets.only(bottom:12),child:TextField(controller:cs[e.key],keyboardType:e.key=='price'?TextInputType.number:TextInputType.text,maxLines:e.key=='notes'?3:1,decoration:InputDecoration(labelText:e.value,hintText:e.key=='date'?'YYYY-MM-DD':e.key=='time'?'HH:mm':null))),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))],
    ));
    final data=<String,dynamic>{for(final e in cs.entries)e.key:e.value.text.trim().isEmpty?null:e.value.text.trim()};
    for(final c in cs.values){c.dispose();}
    if(accepted==true){
      if(data['price']!=null){final p=int.tryParse(data['price'].toString().replaceAll(',',''));if(p==null||p<0){toast('가격은 0 이상의 숫자로 입력해주세요.');return;}data['price']=p;}
      if(data['date']!=null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(data['date'].toString())){toast('날짜는 YYYY-MM-DD 형식으로 입력해주세요.');return;}
      if(data['time']!=null && !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(data['time'].toString())){toast('시간은 HH:mm 형식으로 입력해주세요.');return;}
      await act('edit',{'id':o['id'],'fields':data});
    }
  }
  Future<void> review(Json o) async {
    final candidates=orders.where((x)=>x['group']==o['group'] && ['WAITING','REVIEW'].contains(x['status'])).toList();
    String? target=candidates.any((x)=>x['id']==o['target'])?value(o,'target'):null;
    final choice=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setLocal)=>AlertDialog(
      title:Text(o['action']=='CANCEL'?'주문 취소 확인':'주문 변경 확인'),
      content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(value(o,'reason')),
        const SizedBox(height:12),
        if(candidates.isEmpty)const Text('연결할 기존 주문이 없습니다. 원문을 확인해주세요.')
        else DropdownButtonFormField<String>(initialValue:target,isExpanded:true,decoration:const InputDecoration(labelText:'적용할 기존 주문'),items:candidates.map((x)=>DropdownMenuItem(value:value(x,'id'),child:Text('${value(x,'product')} · ${value(x,'place')}',overflow:TextOverflow.ellipsis))).toList(),onChanged:(x)=>setLocal(()=>target=x)),
      ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('닫기')),TextButton(onPressed:()=>Navigator.pop(ctx,'reject'),child:const Text('반려')),FilledButton(onPressed:target==null?null:()=>Navigator.pop(ctx,'approve'),child:const Text('확인 및 반영'))],
    )));
    if(choice!=null)await act('review',{'id':o['id'],'approve':choice=='approve','target':target??''});
  }
  Widget pill(String text,{bool emph=false})=>Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),decoration:BoxDecoration(color:emph?Theme.of(context).colorScheme.primaryContainer:Theme.of(context).colorScheme.surfaceContainerHighest,borderRadius:BorderRadius.circular(8)),child:Text(text,style:const TextStyle(fontSize:14,fontWeight:FontWeight.w600)));
  Widget empty(String text)=>Center(child:Padding(padding:const EdgeInsets.all(32),child:Text(text,textAlign:TextAlign.center)));
  Widget chips(List<String> values,String selected,ValueChanged<String> change)=>SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:values.map((s)=>Padding(padding:const EdgeInsets.only(right:8),child:ChoiceChip(label:Text(s),selected:selected==s,onSelected:(_)=>change(s)))).toList()));
  Widget messagesPage(){
    final list=groups.where((g){
      final match=sourceFilter=='전체'||(sourceFilter=='미분석'?(g['pending'] as int)>0:source(g['source'].toString())==sourceFilter);
      return match&&('${g['sender']} ${g['text']}'.toLowerCase().contains(search.toLowerCase()));
    }).toList();
    return Column(children:[
      if(settings['permission']!=true) Padding(padding:const EdgeInsets.all(12),child:Card(child:ListTile(leading:const Icon(Icons.notifications_off_outlined),title:const Text('알림 접근 권한이 필요합니다'),subtitle:const Text('권한을 허용해야 새 메시지를 수집합니다.'),trailing:const Icon(Icons.chevron_right),onTap:()=>act('permission')))),
      Padding(padding:const EdgeInsets.fromLTRB(16,10,16,6),child:TextField(onChanged:(s)=>setState(()=>search=s),decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'발신자 또는 최근 메시지 검색'))),
      Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:chips(['전체','카카오톡','문자','수동','미분석'],sourceFilter,(s)=>setState(()=>sourceFilter=s))),
      Expanded(child:list.isEmpty?empty('표시할 메시지가 없습니다.\n알림 권한을 허용하거나 수동 메시지를 추가하세요.'):RefreshIndicator(onRefresh:refresh,child:ListView.builder(padding:const EdgeInsets.all(12),itemCount:list.length+1,itemBuilder:(ctx,i){
        if(i==list.length)return groups.length>=groupLimit?TextButton(onPressed:(){groupLimit+=300;refresh();},child:const Text('더 보기')):const SizedBox(height:12);
        final g=list[i];return Card(child:InkWell(borderRadius:BorderRadius.circular(12),onTap:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>ThreadPage(group:g,onAdd:()=>manual(group:g)))),child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[pill(source(value(g,'source'))),const SizedBox(width:8),Expanded(child:Text(value(g,'sender'),style:Theme.of(context).textTheme.titleMedium,maxLines:1,overflow:TextOverflow.ellipsis)),Text(stamp(g['time']),style:const TextStyle(fontSize:13))]),
          const SizedBox(height:10),Text(value(g,'text'),maxLines:3,overflow:TextOverflow.ellipsis),
          const SizedBox(height:12),Row(children:[pill((g['pending'] as int)>0?'분석대기 ${g['pending']}건':status(value(g,'state')),emph:(g['pending'] as int)>0),const Spacer(),Text('${g['count']}개 메시지'),const Icon(Icons.chevron_right)]),
        ]))));
      }))),
    ]);
  }
  Widget orderPage(){
    final list=orders.where((o)=>orderFilter=='전체'||status(value(o,'status'))==orderFilter).toList();
    return Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,12,16,0),child:Row(children:[
        for(final s in ['주문대기','확인필요','변경·취소 확인']) Expanded(child:Card(child:Padding(padding:const EdgeInsets.symmetric(vertical:12,horizontal:4),child:Column(children:[Text('${orders.where((o)=>status(value(o,'status'))==s).length}',style:Theme.of(context).textTheme.titleLarge),Text(s,style:const TextStyle(fontSize:12))])))),
      ])),
      Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:chips(['전체','주문대기','확인필요','변경·취소 확인','취소','변경 반영','반려'],orderFilter,(s)=>setState(()=>orderFilter=s))),
      Padding(padding:const EdgeInsets.fromLTRB(16,4,16,8),child:SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:()=>manual(),icon:const Icon(Icons.add),label:const Text('메시지 수동 추가')))),
      Expanded(child:list.isEmpty?empty('등록된 주문이 없습니다.\n메시지 분석이 끝나면 자동으로 추가됩니다.'):RefreshIndicator(onRefresh:refresh,child:ListView.builder(padding:const EdgeInsets.all(12),itemCount:list.length+1,itemBuilder:(ctx,i){
        if(i==list.length)return orders.length>=orderLimit?TextButton(onPressed:(){orderLimit+=500;refresh();},child:const Text('더 보기')):const SizedBox(height:12);
        final o=list[i];final st=value(o,'status');
        return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[pill(status(st),emph:st!='WAITING'),const Spacer(),Flexible(child:Text('${value(o,'sender')} · ${source(value(o,'source'))}',textAlign:TextAlign.end,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13)))]),
          const SizedBox(height:12),Text(value(o,'product').isEmpty?'제품 미확인':value(o,'product'),style:Theme.of(context).textTheme.titleLarge),
          Align(alignment:Alignment.centerRight,child:Text(money(o['price']),style:Theme.of(context).textTheme.titleLarge)),
          const Divider(height:24),
          for(final k in ['date','time','place','ribbon','notes'])Padding(padding:const EdgeInsets.only(bottom:12),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:112,child:Text(fields[k]!,style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:15))),Expanded(child:Text(value(o,k).isEmpty?'미확인':value(o,k)))])),
          if(value(o,'reason').isNotEmpty)Text(value(o,'reason'),style:const TextStyle(fontSize:14)),
          TextButton.icon(onPressed:()=>showDialog(context:context,builder:(ctx)=>AlertDialog(title:const Text('주문 원본 메시지'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[for(final m in (o['originals'] as List? ?? []))Padding(padding:const EdgeInsets.only(bottom:16),child:SelectableText('${stamp(m['time'])}\n${m['text']}'))])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('닫기'))])),icon:const Icon(Icons.chat_outlined),label:const Text('원본 메시지 보기')),
          if(['WAITING','REVIEW'].contains(st))Row(children:[Expanded(child:OutlinedButton(onPressed:()=>edit(o),child:const Text('수정'))),const SizedBox(width:10),Expanded(flex:2,child:FilledButton(onPressed:st=='WAITING'?()=>toast('주문 홈페이지 연동은 다음 버전에서 제공됩니다.'):null,child:const Text('주문하기')))]),
          if(st=='CHANGE_REVIEW')SizedBox(width:double.infinity,child:FilledButton(onPressed:()=>review(o),child:const Text('변경·취소 확인'))),
        ])));
      }))),
    ]);
  }
  Future<void> configureKey() async {
    final key=TextEditingController(),model=TextEditingController(text:value(settings,'model'));
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('OpenAI API 설정'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('앱 전용 프로젝트 키를 사용하세요. 키는 Android Keystore로 암호화됩니다. 모바일 직접 호출은 탈취 위험이 있습니다.'),
      const SizedBox(height:12),TextField(controller:key,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:InputDecoration(labelText:settings['hasKey']==true?'새 API 키 (빈값이면 유지)':'API 키')),
      const SizedBox(height:12),TextField(controller:model,decoration:const InputDecoration(labelText:'API 모델 ID')),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))]));
    final args={'key':key.text,'model':model.text};key.dispose();model.dispose();if(ok==true)await act('saveSettings',args);
  }
  Future<void> numberSetting(String key,String label,int min,int max) async {
    final c=TextEditingController(text:value(settings,key));
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:Text(label),content:TextField(controller:c,keyboardType:TextInputType.number,decoration:InputDecoration(helperText:'${min}~${max} 입력')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))]));
    final n=int.tryParse(c.text);c.dispose();if(ok==true){if(n==null||n<min||n>max){toast('허용 범위를 확인해주세요.');return;}await act('saveSettings',{key:n});}
  }
  Widget settingsPage()=>ListView(padding:const EdgeInsets.all(12),children:[
    Text('메시지 수집',style:Theme.of(context).textTheme.titleLarge),
    Card(child:Column(children:[
      ListTile(title:const Text('알림 접근 권한'),subtitle:Text(settings['permission']==true?'허용됨':'허용 필요'),trailing:const Icon(Icons.chevron_right),onTap:()=>act('permission')),
      SwitchListTile(title:const Text('카카오톡 수집'),value:settings['kakao']==true,onChanged:(b)=>act('saveSettings',{'kakao':b})),
      SwitchListTile(title:const Text('문자 알림 수집'),value:settings['sms']==true,onChanged:(b)=>act('saveSettings',{'sms':b})),
      if((settings['captureError'] as int? ?? 0)>0)ListTile(title:const Text('최근 수집 오류'),subtitle:Text(stamp(settings['captureError']))),
    ])),
    const SizedBox(height:12),Text('AI 분석',style:Theme.of(context).textTheme.titleLarge),
    Card(child:Column(children:[
      ListTile(title:const Text('OpenAI API 키 및 모델'),subtitle:Text('${settings['hasKey']==true?'키 등록됨':'키 미등록'} · ${value(settings,'model')}'),trailing:const Icon(Icons.chevron_right),onTap:configureKey),
      if(settings['hasKey']==true)ListTile(title:const Text('API 키 삭제'),onTap:()=>act('saveSettings',{'clearKey':true,'ai':false})),
      SwitchListTile(title:const Text('외부 AI 전송 동의'),subtitle:const Text('선택한 메시지 원문과 관련 대화가 OpenAI API로 전송됩니다. 권한이 있는 업무 데이터만 사용하세요.'),value:settings['consent']==true,onChanged:(b)=>act('saveSettings',{'consent':b,if(!b)'ai':false})),
      SwitchListTile(title:const Text('AI 자동 분석'),value:settings['ai']==true,onChanged:(b){if(b&&(settings['consent']!=true||settings['hasKey']!=true)){toast('API 키 등록 및 외부 전송 동의가 필요합니다.');return;}act('saveSettings',{'ai':b});}),
      SwitchListTile(title:const Text('로컬 필터링'),subtitle:const Text('기본 OFF · 단독 인증번호 형식의 문자만 제외'),value:settings['local']==true,onChanged:(b)=>act('saveSettings',{'local':b})),
      ListTile(title:const Text('분할 메시지 분석 대기'),subtitle:Text('${settings['wait']??60}초 (OS 상황에 따라 지연)'),onTap:()=>numberSetting('wait','분석 대기 시간(초)',10,600)),
      ListTile(title:const Text('미처리·실패 메시지 재분석'),trailing:const Icon(Icons.refresh),onTap:()async{if(await act('retry'))toast('분석 작업을 예약했습니다.');}),
    ])),
    const SizedBox(height:12),Text('저장소',style:Theme.of(context).textTheme.titleLarge),
    Card(child:Column(children:[
      ListTile(title:const Text('일반 메시지 보관 기간'),subtitle:Text('${settings['days']??7}일'),onTap:()=>numberSetting('days','보관 기간(일)',1,365)),
      const ListTile(title:Text('주문 원본 및 미처리 메시지'),subtitle:Text('주문 관련 원본, 미분석, 실패 건은 자동 삭제하지 않습니다.')),
    ])),
    const SizedBox(height:12),Text('API 사용량 (최근 31일)',style:Theme.of(context).textTheme.titleLarge),
    Card(child:Column(children:[
      if(usage.isEmpty)const ListTile(title:Text('기록된 사용량 없음')),
      for(final u in usage)ListTile(title:Text(value(u,'day')),subtitle:Text('입력 ${u['input']} · 출력 ${u['output']} 토큰'),trailing:Text('${u['calls']}회')),
    ])),
    const SizedBox(height:16),const Text('FlowerAuto v0.1.0 · 로컬 저장 / 주문 홈페이지 연동 예정',textAlign:TextAlign.center,style:TextStyle(fontSize:14)),
  ]);
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(['전체 메시지','주문현황','설정'][tab]),actions:[IconButton(tooltip:'새로고침',onPressed:refresh,icon:const Icon(Icons.refresh))]),
    body:initial?const Center(child:CircularProgressIndicator()):error.isNotEmpty?empty(error):switch(tab){0=>messagesPage(),1=>orderPage(),_=>settingsPage()},
    bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i){setState(()=>tab=i);refresh();},destinations:const [
      NavigationDestination(icon:Icon(Icons.chat_bubble_outline),selectedIcon:Icon(Icons.chat_bubble),label:'전체 메시지'),
      NavigationDestination(icon:Icon(Icons.local_florist_outlined),selectedIcon:Icon(Icons.local_florist),label:'주문현황'),
      NavigationDestination(icon:Icon(Icons.settings_outlined),selectedIcon:Icon(Icons.settings),label:'설정'),
    ]),
  );
}
class ThreadPage extends StatefulWidget {
  final Json group; final Future<void> Function() onAdd;
  const ThreadPage({super.key,required this.group,required this.onAdd});
  @override State<ThreadPage> createState()=>_ThreadState();
}
class _ThreadState extends State<ThreadPage>{
  List<Json> rows=[];int limit=500;bool loading=true,busy=false;Timer? timer;
  @override void initState(){super.initState();load();timer=Timer.periodic(const Duration(seconds:5),(_)=>load());}
  @override void dispose(){timer?.cancel();super.dispose();}
  Future<void> load() async {if(busy)return;busy=true;try{final x=await Native.list('messages',{'group':widget.group['group'],'limit':limit});if(mounted)setState(()=>rows=x);}catch(_){}finally{busy=false;if(mounted)setState(()=>loading=false);}}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text(value(widget.group,'sender')),actions:[IconButton(tooltip:'메시지 수동 추가',onPressed:()async{await widget.onAdd();await load();},icon:const Icon(Icons.add))]),body:loading?const Center(child:CircularProgressIndicator()):ListView.builder(padding:const EdgeInsets.all(12),itemCount:rows.length+1,itemBuilder:(ctx,i){
    if(i==rows.length)return rows.length>=limit?TextButton(onPressed:(){limit+=500;load();},child:const Text('더 보기')):const SizedBox(height:12);
    final m=rows[i];return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('${stamp(m['time'])} · ${status(value(m,'state'))}',style:const TextStyle(fontSize:14)),const SizedBox(height:10),SelectableText(value(m,'text')),if(value(m,'error').isNotEmpty)Text(value(m,'error'),style:TextStyle(color:Theme.of(context).colorScheme.error,fontSize:14))])));
  }));
}
