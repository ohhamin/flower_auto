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
  'PAID'=>'매출확정','CANCELLED'=>'취소','APPLIED'=>'변경 반영','REJECTED'=>'반려',
  'PENDING'=>'분석대기','FAILED'=>'분석실패','ORDER'=>'주문 관련','NOT_ORDER'=>'일반 메시지',_=>s};
String money(dynamic x) {
  if(x==null || x.toString().isEmpty) return '미확인';
  final n=int.tryParse(x.toString());
  if(n==null) return x.toString();
  return '${n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',')}원';
}
const fields={'orderer':'보내는 사람','product':'제품','price':'가격(원)','date':'주문요청일','time':'주문요청시간','place':'장소','ribbon':'리본메시지','notes':'비고'};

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
  int tab=0,orderLimit=500;
  bool loading=false,initial=true,testingApi=false;
  bool monthlySales=false,allCustomers=false;
  List<Json> orders=[],usage=[];
  Json dashboard={};
  Json settings={};
  String orderFilter='전체',error='';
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
      final stats=await Native.call('dashboard') as Json;
      final o=tab==1?await Native.list('orders',{'limit':orderLimit}):orders;
      final s=await Native.call('settings') as Json;
      final u=tab==2?await Native.list('usage'):usage;
      if(mounted)setState((){dashboard=stats;orders=o;settings=s;usage=u;initial=false;error='';});
    }catch(e){if(mounted)setState((){error='데이터를 읽지 못했습니다. 다시 시도해주세요.';initial=false;});}
    finally{loading=false;}
  }
  void toast(String msg){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(msg)));}
  Future<bool> act(String method,[Json args=const {}]) async {
    try{await Native.call(method,args);await refresh();return true;}
    catch(e){toast(e is PlatformException ? (e.message??'처리 실패'):'처리 실패');return false;}
  }
  Future<void> manual() async {
    final sender=TextEditingController();
    final body=TextEditingController();
    final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('메시지 수동 추가'),
      content:SizedBox(width:500,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        TextField(controller:sender,decoration:const InputDecoration(labelText:'발신자 (선택)')),
        const SizedBox(height:12),
        TextField(controller:body,minLines:5,maxLines:12,decoration:const InputDecoration(labelText:'원본 메시지',hintText:'주문 내용을 붙여넣으세요.')),
        const SizedBox(height:12),const Text('자동 분석을 켜면 주문정보를 추출합니다. API가 꺼져 있으면 분석대기로 저장됩니다.'),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장 및 분석'))],
    ));
    final text=body.text.trim(),who=sender.text.trim();sender.dispose();body.dispose();
    if(accepted==true && text.isNotEmpty){
      if(await act('manual',{'sender':who,'text':text})){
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
  int stat(String k)=> (dashboard[k] as num?)?.toInt() ?? 0;
  String count(int n)=>n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>',');
  void openOrders(String filter){setState((){orderFilter=filter;tab=1;});refresh();}
  Widget metric(String title,int n,IconData icon,{VoidCallback? onTap}){
    final c=Theme.of(context).colorScheme;
    return Card(child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(12),child:Padding(
      padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(icon,color:c.primary,size:23),const SizedBox(height:12),
        Text(count(n),style:const TextStyle(fontSize:29,fontWeight:FontWeight.w700)),
        const SizedBox(height:4),Text(title,style:TextStyle(fontSize:15,color:c.onSurfaceVariant)),
      ]))));
  }
  Widget salesPanel(){
    final c=Theme.of(context).colorScheme;
    final sales=(dashboard['sales'] as Json?)??{};
    final rows=(sales[monthlySales?'monthly':'daily'] as List? ?? []).cast<Json>();
    final customers=(sales['customers'] as List? ?? []).cast<Json>();
    int n(Json j,String k)=>(j[k] as num?)?.toInt()??0;
    final maxAmount=rows.fold<int>(1,(a,b)=>n(b,'amount')>a?n(b,'amount'):a);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('매출 현황',style:Theme.of(context).textTheme.titleLarge),
      Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('누적 확정 매출',style:TextStyle(color:c.onSurfaceVariant,fontSize:15)),
        const SizedBox(height:5),FittedBox(fit:BoxFit.scaleDown,child:Text(money(n(sales,'total')),style:TextStyle(color:c.primary,fontSize:34,fontWeight:FontWeight.w800))),
        Text('매출확정 ${count(n(sales,'paidCount'))}건',style:TextStyle(color:c.onSurfaceVariant)),
        const Divider(height:28),
        Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('오늘 매출'),FittedBox(fit:BoxFit.scaleDown,child:Text(money(n(sales,'today')),style:const TextStyle(fontSize:23,fontWeight:FontWeight.w700)))])),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[const Text('이번 달 매출'),FittedBox(fit:BoxFit.scaleDown,child:Text(money(n(sales,'month')),style:const TextStyle(fontSize:23,fontWeight:FontWeight.w700)))])),
        ]),
        const SizedBox(height:16),Text('미확정 주문금액  ${money(n(sales,'planned'))}'),
        const SizedBox(height:5),Text('입금 확정 기준 · 원가 미포함(순이익 아님)',style:TextStyle(fontSize:13,color:c.onSurfaceVariant)),
      ]))),
      const SizedBox(height:12),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(monthlySales?'최근 12개월 매출':'최근 7일 매출',style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:10),
        SegmentedButton<bool>(segments:const [ButtonSegment(value:false,label:Text('일자별')),ButtonSegment(value:true,label:Text('월별'))],selected:{monthlySales},onSelectionChanged:(v)=>setState(()=>monthlySales=v.first)),
        const SizedBox(height:16),
        for(final row in rows) Padding(padding:const EdgeInsets.only(bottom:12),child:Column(children:[
          Row(children:[Text(value(row,'label'),style:const TextStyle(fontSize:14)),const Spacer(),Text(money(n(row,'amount')),style:const TextStyle(fontSize:15,fontWeight:FontWeight.w600))]),
          const SizedBox(height:5),ClipRRect(borderRadius:BorderRadius.circular(5),child:LinearProgressIndicator(value:n(row,'amount')/maxAmount,minHeight:8)),
        ])),
      ]))),
      const SizedBox(height:22),Text('주문자별 통계',style:Theme.of(context).textTheme.titleLarge),
      Text('보내는 사람 기준 · 취소·변경 제안 제외',style:TextStyle(fontSize:13,color:c.onSurfaceVariant)),
      Card(child:Column(children:[
        if(customers.isEmpty)const ListTile(title:Text('아직 등록된 주문자가 없습니다.')),
        for(final e in (allCustomers?customers:customers.take(5))) ListTile(
          leading:CircleAvatar(backgroundColor:c.primaryContainer,child:Icon(Icons.person_outline,color:c.onPrimaryContainer)),
          title:Text(value(e,'name'),maxLines:2,overflow:TextOverflow.ellipsis),
          subtitle:Text('주문 ${n(e,'orders')}건 · 매출확정 ${n(e,'paid')}건'),
          trailing:Text(money(n(e,'amount')),style:const TextStyle(fontSize:15,fontWeight:FontWeight.w700))),
        if(customers.length>5)TextButton(onPressed:()=>setState(()=>allCustomers=!allCustomers),child:Text(allCustomers?'접기':'전체 ${customers.length}명 보기')),
      ])),
    ]);
  }
  Future<void> confirmPayment(Json o) async {
    if(value(o,'orderer').isEmpty){toast('수정에서 보내는 사람을 입력해주세요.');return;}
    final now=DateTime.now().toUtc().add(const Duration(hours:9));
    final date='${now.year}-${now.month.toString().padLeft(2,'0')}-${now.day.toString().padLeft(2,'0')}';
    final amount=TextEditingController(text:value(o,'price')),day=TextEditingController(text:date);
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('매출 확정'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('실제 입금 또는 결제 확인 후에만 등록하세요. 주문 홈페이지 전송과는 별개입니다.'),
      const SizedBox(height:12),TextField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'실제 받은 금액(원)')),
      const SizedBox(height:12),TextField(controller:day,decoration:const InputDecoration(labelText:'입금일 (YYYY-MM-DD)')),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('확정'))]));
    final n=int.tryParse(amount.text.replaceAll(',',''));final dt=day.text.trim();amount.dispose();day.dispose();
    if(yes==true){if(n==null||n<0||!RegExp(r'^\d{4}-\d{2}-\d{2}
    final c=Theme.of(context).colorScheme;
    final days=(dashboard['days'] as List? ?? []).cast<Json>();
    final maxCount=days.fold<int>(1,(a,b){final n=(b['received'] as num?)?.toInt()??0;return n>a?n:a;});
    final total=stat('todayReceived'),done=stat('todayDone');
    final progress=total==0?0.0:(done/total).clamp(0.0,1.0).toDouble();
    final ready=settings['permission']==true && settings['hasKey']==true && settings['ai']==true && settings['consent']==true;
    return RefreshIndicator(onRefresh:refresh,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.fromLTRB(16,10,16,24),children:[
      Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:c.primaryContainer,borderRadius:BorderRadius.circular(22)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(Icons.local_florist_outlined,color:c.onPrimaryContainer,size:26),const SizedBox(width:8),Text('FlowerAuto',style:TextStyle(color:c.onPrimaryContainer,fontSize:17,fontWeight:FontWeight.w700)),const Spacer(),Icon(ready?Icons.check_circle_outline:Icons.info_outline,color:c.onPrimaryContainer)]),
        const SizedBox(height:18),Text('오늘의 주문',style:TextStyle(color:c.onPrimaryContainer,fontSize:20)),
        const SizedBox(height:5),Text('${count(stat('todayOrders'))}건',style:TextStyle(color:c.onPrimaryContainer,fontSize:42,fontWeight:FontWeight.w800)),
        Text('오늘 등록된 신규 주문 · 확인필요 포함',style:TextStyle(color:c.onPrimaryContainer,fontSize:14)),
        const SizedBox(height:16),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:()=>openOrders('전체'),icon:const Icon(Icons.arrow_forward),label:const Text('주문현황 보기'))),
      ])),
      const SizedBox(height:22),salesPanel(),
      const SizedBox(height:22),Text('처리할 주문',style:Theme.of(context).textTheme.titleLarge),
      Row(children:[Expanded(child:metric('주문대기',stat('waiting'),Icons.inventory_2_outlined,onTap:()=>openOrders('주문대기'))),const SizedBox(width:10),Expanded(child:metric('확인필요',stat('review'),Icons.fact_check_outlined,onTap:()=>openOrders('확인필요')))]),
      Card(child:ListTile(leading:Icon(Icons.change_circle_outlined,color:c.primary),title:const Text('변경·취소 확인'),trailing:Text('${count(stat('changeReview'))}건',style:const TextStyle(fontSize:21,fontWeight:FontWeight.w700)),onTap:()=>openOrders('변경·취소 확인'))),
      const SizedBox(height:22),Text('오늘의 메시지 처리',style:Theme.of(context).textTheme.titleLarge),
      Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Text('처리율'),const Spacer(),Text('${(progress*100).round()}%',style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold))]),
        const SizedBox(height:12),ClipRRect(borderRadius:BorderRadius.circular(10),child:LinearProgressIndicator(value:progress,minHeight:9)),
        const SizedBox(height:16),Text('처리 ${count(done)} / 수신 ${count(total)}건'),
        const SizedBox(height:10),Text('카카오톡 ${count(stat('todayKakao'))} · 문자 ${count(stat('todaySms'))} · 수동 ${count(stat('todayManual'))}',style:TextStyle(fontSize:14,color:c.onSurfaceVariant)),
        const Divider(height:26),
        Row(children:[const Expanded(child:Text('전체 미분석')),Text('${count(stat('pending'))}건')]),
        const SizedBox(height:9),Row(children:[const Expanded(child:Text('전체 분석 실패')),Text('${count(stat('failed'))}건',style:TextStyle(color:stat('failed')>0?c.error:c.onSurface))]),
        if(stat('failed')>0 || stat('pending')>0) Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()async{if(await act('retry'))toast('재분석을 예약했습니다.');},icon:const Icon(Icons.refresh),label:const Text('재분석'))),
      ]))),
      const SizedBox(height:22),Text('최근 7일 수신 추이',style:Theme.of(context).textTheme.titleLarge),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
        SizedBox(height:165,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
          for(final day in days)Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
            FittedBox(fit:BoxFit.scaleDown,child:Text(count((day['received'] as num?)?.toInt()??0),style:const TextStyle(fontSize:12))),
            const SizedBox(height:4),
            Container(height:8+110*((day['received'] as num?)?.toInt()??0)/maxCount,width:25,decoration:BoxDecoration(color:day==days.last?c.primary:c.primaryContainer,borderRadius:BorderRadius.circular(6))),
            const SizedBox(height:6),Text(value(day,'label'),style:const TextStyle(fontSize:11)),
          ]))),
        ])),
        const SizedBox(height:8),Text('현재 보관 중인 원문 기준 · 삭제된 메시지는 집계 제외',style:TextStyle(color:c.onSurfaceVariant,fontSize:12)),
      ]))),
      const SizedBox(height:22),Text('자동화 상태',style:Theme.of(context).textTheme.titleLarge),
      Card(child:Column(children:[
        ListTile(leading:Icon(settings['permission']==true?Icons.notifications_active_outlined:Icons.notifications_off_outlined),title:const Text('알림 수집 권한'),subtitle:Text(settings['permission']==true?'허용됨':'허용 필요'),onTap:()=>act('permission'),trailing:const Icon(Icons.chevron_right)),
        ListTile(leading:const Icon(Icons.auto_awesome_outlined),title:const Text('AI 자동 분석'),subtitle:Text(ready?'활성화됨':'설정 확인 필요'),onTap:(){setState(()=>tab=2);refresh();},trailing:const Icon(Icons.chevron_right)),
        ListTile(leading:const Icon(Icons.schedule_outlined),title:const Text('최근 메시지 수집'),subtitle:Text(stamp(dashboard['lastReceived']))),
        ListTile(leading:const Icon(Icons.data_usage),title:const Text('오늘 API 사용량'),subtitle:Text('입력 ${count(stat('input'))} · 출력 ${count(stat('output'))} 토큰'),trailing:Text('${count(stat('calls'))}회')),
      ])),
      const SizedBox(height:8),Text('알림으로 실제 수집된 메시지만 집계합니다.',style:TextStyle(fontSize:13,color:c.onSurfaceVariant),textAlign:TextAlign.center),
    ]));
  }
  Future<void> showOriginals(Json o) async {
    final rows=((o['originals'] as List?)??[]).cast<Json>().toList()
      ..sort((a,b)=>(a['time'] as num? ?? 0).compareTo(b['time'] as num? ?? 0));
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,useSafeArea:true,builder:(ctx)=>SizedBox(
      height:MediaQuery.sizeOf(ctx).height*.78,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Padding(padding:const EdgeInsets.fromLTRB(20,0,20,8),child:Text('주문 원본 메시지',style:Theme.of(ctx).textTheme.titleLarge)),
        Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:Text('${value(o,'sender')} · ${rows.length}개 메시지')),
        Expanded(child:ListView.builder(padding:const EdgeInsets.all(16),itemCount:rows.length,itemBuilder:(ctx,i){final m=rows[i];return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('${value(m,'sender')} · ${source(value(m,'source'))} · ${stamp(m['time'])}',style:TextStyle(fontSize:13,color:Theme.of(ctx).colorScheme.onSurfaceVariant)),
          const SizedBox(height:10),SelectableText(value(m,'text'),style:const TextStyle(fontSize:18,height:1.45)),
        ])));})),
        Padding(padding:const EdgeInsets.all(16),child:SizedBox(width:double.infinity,child:FilledButton.tonal(onPressed:()=>Navigator.pop(ctx),child:const Text('닫기')))),
      ])));
  }
  Widget orderPage(){
    final list=orders.where((o)=>orderFilter=='전체'||status(value(o,'status'))==orderFilter).toList();
    return Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,12,16,0),child:Row(children:[
        for(final s in ['주문대기','확인필요','변경·취소 확인']) Expanded(child:Card(child:Padding(padding:const EdgeInsets.symmetric(vertical:12,horizontal:4),child:Column(children:[Text('${stat(s=='주문대기'?'waiting':s=='확인필요'?'review':'changeReview')}',style:Theme.of(context).textTheme.titleLarge),Text(s,style:const TextStyle(fontSize:12))])))),
      ])),
      Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:chips(['전체','주문대기','확인필요','매출확정','변경·취소 확인','취소','변경 반영','반려'],orderFilter,(s)=>setState(()=>orderFilter=s))),
      Padding(padding:const EdgeInsets.fromLTRB(16,4,16,8),child:SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:()=>manual(),icon:const Icon(Icons.add),label:const Text('메시지 수동 추가')))),
      Expanded(child:list.isEmpty?empty('등록된 주문이 없습니다.\n메시지 분석이 끝나면 자동으로 추가됩니다.'):RefreshIndicator(onRefresh:refresh,child:ListView.builder(padding:const EdgeInsets.all(12),itemCount:list.length+1,itemBuilder:(ctx,i){
        if(i==list.length)return orders.length>=orderLimit?TextButton(onPressed:(){orderLimit+=500;refresh();},child:const Text('더 보기')):const SizedBox(height:12);
        final o=list[i];final st=value(o,'status');
        return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[pill(status(st),emph:st!='WAITING'),const Spacer(),Flexible(child:Text('${value(o,'sender')} · ${source(value(o,'source'))}',textAlign:TextAlign.end,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13)))]),
          const SizedBox(height:12),Text(value(o,'product').isEmpty?'제품 미확인':value(o,'product'),style:Theme.of(context).textTheme.titleLarge),
          Align(alignment:Alignment.centerRight,child:Text(money(o['price']),style:Theme.of(context).textTheme.titleLarge)),
          const Divider(height:24),
          for(final k in ['orderer','date','time','place','ribbon','notes'])Padding(padding:const EdgeInsets.only(bottom:12),child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[SizedBox(width:112,child:Text(fields[k]!,style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:15))),Expanded(child:Text(value(o,k).isEmpty?'미확인':value(o,k)))])),
          if(value(o,'reason').isNotEmpty)Text(value(o,'reason'),style:const TextStyle(fontSize:14)),
          TextButton.icon(onPressed:()=>showOriginals(o),icon:const Icon(Icons.chat_outlined),label:const Text('원본 메시지 보기')),
          if(['WAITING','REVIEW'].contains(st))Row(children:[Expanded(child:OutlinedButton(onPressed:()=>edit(o),child:const Text('수정'))),const SizedBox(width:10),Expanded(flex:2,child:FilledButton(onPressed:st=='WAITING'?()=>toast('주문 홈페이지 연동은 다음 버전에서 제공됩니다.'):null,child:const Text('주문하기')))]),
          if(st=='WAITING')SizedBox(width:double.infinity,child:OutlinedButton.icon(onPressed:()=>confirmPayment(o),icon:const Icon(Icons.payments_outlined),label:const Text('매출 확정'))),
          if(st=='PAID')...[
            Text('확정 매출: ${money(o['paidAmount'])} · ${value(o,'paidDate')}'),
            TextButton(onPressed:()=>undoPayment(o),child:const Text('매출 확정 취소')),
          ],
          if(st=='CHANGE_REVIEW')SizedBox(width:double.infinity,child:FilledButton(onPressed:()=>review(o),child:const Text('변경·취소 확인'))),
        ])));
      }))),
    ]);
  }
  Future<void> confirmDelete(String title,String detail,String method,[Json args=const {}]) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:Text(detail),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('삭제')),
      ]));
    if(yes==true)await act(method,args);
  }
  Future<void> testApi() async {
    if(testingApi)return;
    setState(()=>testingApi=true);
    try{
      final r=await Native.call('testApi') as Json;
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
        title:Text(r['ok']==true?'연결 성공':'연결 실패'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(value(r,'message')),
          if(r['ok']==true)...[
            const SizedBox(height:12),Text('모델: ${value(r,'model')}'),
            Text('입력 ${r['input']} · 출력 ${r['output']} 토큰'),
            const SizedBox(height:8),const Text('가상 주문만 사용했습니다. 실제 주문은 등록하지 않았습니다.'),
          ],
        ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('확인'))],
      ));
    }catch(_){toast('연결 테스트에 실패했습니다.');}
    finally{if(mounted){setState(()=>testingApi=false);refresh();}}
  }
  Future<void> configureSite() async {
    final id=TextEditingController(),pw=TextEditingController();
    final form=GlobalKey<FormState>();
    final saved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('꽃 주문 사이트 계정'),
      content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('휴대폰의 암호화 저장소에만 보관합니다. 기존 값은 보안상 표시하지 않습니다.'),
        const SizedBox(height:16),
        TextFormField(controller:id,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,decoration:InputDecoration(labelText:settings['hasSiteId']==true?'아이디 변경 (선택)':'아이디'),validator:(v)=>(v??'').trim().isEmpty&&settings['hasSiteId']!=true?'아이디를 입력하세요.':null),
        const SizedBox(height:12),
        TextFormField(controller:pw,obscureText:true,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,decoration:InputDecoration(labelText:settings['hasSitePassword']==true?'비밀번호 변경 (선택)':'비밀번호'),validator:(v)=>(v??'').isEmpty&&settings['hasSitePassword']!=true?'비밀번호를 입력하세요.':null),
        const SizedBox(height:12),const Text('빈칸은 기존 값을 유지합니다. 실제 로그인 연동은 사이트가 정해진 후 적용됩니다.',style:TextStyle(fontSize:14)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:(){if(form.currentState?.validate()==true)Navigator.pop(ctx,true);},child:const Text('암호화 저장'))],
    ));
    final args={'siteId':id.text,'sitePassword':pw.text};id.clear();pw.clear();id.dispose();pw.dispose();
    if(saved==true && await act('saveSite',args))toast('꽃 주문 사이트 계정을 저장했습니다.');
  }
  Future<void> configureKey() async {
    final key=TextEditingController(),model=TextEditingController(text:value(settings,'model'));
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('OpenAI API 설정'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('앱 전용 프로젝트 키를 사용하세요. 키는 Android Keystore로 암호화됩니다. 모바일 직접 호출은 탈취 위험이 있습니다.'),
      const SizedBox(height:12),TextField(controller:key,obscureText:true,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,decoration:InputDecoration(labelText:settings['hasKey']==true?'새 API 키 (빈값이면 유지)':'API 키')),
      const SizedBox(height:12),TextField(controller:model,decoration:const InputDecoration(labelText:'API 모델 ID')),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))]));
    final args={'key':key.text,'model':model.text};key.clear();key.dispose();model.dispose();if(ok==true && await act('saveSettings',args))toast('OpenAI 설정을 저장했습니다.');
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
      ListTile(leading:const Icon(Icons.wifi_tethering),title:const Text('API 연결 테스트'),subtitle:const Text('가상 주문으로 실제 모델 호출 · 소량의 API 비용 발생'),trailing:testingApi?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.chevron_right),onTap:settings['hasKey']==true&&!testingApi?testApi:null),
      if(settings['hasKey']==true)ListTile(title:const Text('API 키 삭제'),onTap:()=>confirmDelete('API 키 삭제','저장된 API 키를 삭제하고 AI 자동 분석을 끕니다. 원본 메시지는 유지합니다.','saveSettings',{'clearKey':true,'ai':false})),
      SwitchListTile(title:const Text('외부 AI 전송 동의'),subtitle:const Text('선택한 메시지 원문과 관련 대화가 OpenAI API로 전송됩니다. 권한이 있는 업무 데이터만 사용하세요.'),value:settings['consent']==true,onChanged:(b)=>act('saveSettings',{'consent':b,if(!b)'ai':false})),
      SwitchListTile(title:const Text('AI 자동 분석'),value:settings['ai']==true,onChanged:(b){if(b&&(settings['consent']!=true||settings['hasKey']!=true)){toast('API 키 등록 및 외부 전송 동의가 필요합니다.');return;}act('saveSettings',{'ai':b});}),
      SwitchListTile(title:const Text('로컬 필터링'),subtitle:const Text('기본 OFF · 단독 인증번호 형식의 문자만 제외'),value:settings['local']==true,onChanged:(b)=>act('saveSettings',{'local':b})),
      ListTile(title:const Text('분할 메시지 분석 대기'),subtitle:Text('${settings['wait']??60}초 (OS 상황에 따라 지연)'),onTap:()=>numberSetting('wait','분석 대기 시간(초)',10,600)),
      ListTile(title:const Text('미처리·실패 메시지 재분석'),trailing:const Icon(Icons.refresh),onTap:()async{if(await act('retry'))toast('분석 작업을 예약했습니다.');}),
    ])),
    const SizedBox(height:12),Text('꽃 주문 사이트',style:Theme.of(context).textTheme.titleLarge),
    Card(child:Column(children:[
      ListTile(leading:const Icon(Icons.lock_outline),title:const Text('사이트 아이디 / 비밀번호'),subtitle:Text(settings['hasSiteId']==true&&settings['hasSitePassword']==true?'계정 등록됨 · 암호화 저장':'계정 미등록'),trailing:const Icon(Icons.chevron_right),onTap:configureSite),
      if(settings['hasSiteId']==true||settings['hasSitePassword']==true)ListTile(title:const Text('사이트 계정 삭제'),onTap:()=>confirmDelete('사이트 계정 삭제','휴대폰에 저장된 아이디와 비밀번호를 삭제합니다.','clearSite')),
      const ListTile(leading:Icon(Icons.info_outline),title:Text('로그인 연동 준비'),subtitle:Text('저장된 정보는 추후 꽃 주문 사이트 로그인 모듈에서 사용합니다. 현재 자동 로그인과 주문 전송은 미연동입니다.')),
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
    const SizedBox(height:16),const Text('FlowerAuto v0.4.0 · 로컬 저장 / 주문 홈페이지 연동 예정',textAlign:TextAlign.center,style:TextStyle(fontSize:14)),
  ]);
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(['대시보드','주문현황','설정'][tab]),actions:[IconButton(tooltip:'새로고침',onPressed:refresh,icon:const Icon(Icons.refresh))]),
    body:initial?const Center(child:CircularProgressIndicator()):error.isNotEmpty?empty(error):switch(tab){0=>dashboardPage(),1=>orderPage(),_=>settingsPage()},
    bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i){setState(()=>tab=i);refresh();},destinations:const [
      NavigationDestination(icon:Icon(Icons.dashboard_outlined),selectedIcon:Icon(Icons.dashboard),label:'대시보드'),
      NavigationDestination(icon:Icon(Icons.local_florist_outlined),selectedIcon:Icon(Icons.local_florist),label:'주문현황'),
      NavigationDestination(icon:Icon(Icons.settings_outlined),selectedIcon:Icon(Icons.settings),label:'설정'),
    ]),
  );
}
).hasMatch(dt)){toast('금액과 날짜를 확인해주세요.');return;}if(await act('payment',{'id':o['id'],'confirm':true,'amount':n,'date':dt}))toast('매출을 확정했습니다.');}
  }
  Future<void> undoPayment(Json o) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('매출 확정 취소'),content:const Text('확정 매출 집계에서 제외하고 주문대기로 되돌립니다. 실제 환불은 수행하지 않습니다.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('닫기')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('확정 취소'))]));
    if(yes==true)await act('payment',{'id':o['id'],'confirm':false});
  }
  Widget dashboardPage(){
    final c=Theme.of(context).colorScheme;
    final days=(dashboard['days'] as List? ?? []).cast<Json>();
    final maxCount=days.fold<int>(1,(a,b){final n=(b['received'] as num?)?.toInt()??0;return n>a?n:a;});
    final total=stat('todayReceived'),done=stat('todayDone');
    final progress=total==0?0.0:(done/total).clamp(0.0,1.0).toDouble();
    final ready=settings['permission']==true && settings['hasKey']==true && settings['ai']==true && settings['consent']==true;
    return RefreshIndicator(onRefresh:refresh,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.fromLTRB(16,10,16,24),children:[
      Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:c.primaryContainer,borderRadius:BorderRadius.circular(22)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[Icon(Icons.local_florist_outlined,color:c.onPrimaryContainer,size:26),const SizedBox(width:8),Text('FlowerAuto',style:TextStyle(color:c.onPrimaryContainer,fontSize:17,fontWeight:FontWeight.w700)),const Spacer(),Icon(ready?Icons.check_circle_outline:Icons.info_outline,color:c.onPrimaryContainer)]),
        const SizedBox(height:18),Text('오늘의 주문',style:TextStyle(color:c.onPrimaryContainer,fontSize:20)),
        const SizedBox(height:5),Text('${count(stat('todayOrders'))}건',style:TextStyle(color:c.onPrimaryContainer,fontSize:42,fontWeight:FontWeight.w800)),
        Text('오늘 등록된 신규 주문 · 확인필요 포함',style:TextStyle(color:c.onPrimaryContainer,fontSize:14)),
        const SizedBox(height:16),SizedBox(width:double.infinity,child:FilledButton.icon(onPressed:()=>openOrders('전체'),icon:const Icon(Icons.arrow_forward),label:const Text('주문현황 보기'))),
      ])),
      const SizedBox(height:22),Text('처리할 주문',style:Theme.of(context).textTheme.titleLarge),
      Row(children:[Expanded(child:metric('주문대기',stat('waiting'),Icons.inventory_2_outlined,onTap:()=>openOrders('주문대기'))),const SizedBox(width:10),Expanded(child:metric('확인필요',stat('review'),Icons.fact_check_outlined,onTap:()=>openOrders('확인필요')))]),
      Card(child:ListTile(leading:Icon(Icons.change_circle_outlined,color:c.primary),title:const Text('변경·취소 확인'),trailing:Text('${count(stat('changeReview'))}건',style:const TextStyle(fontSize:21,fontWeight:FontWeight.w700)),onTap:()=>openOrders('변경·취소 확인'))),
      const SizedBox(height:22),Text('오늘의 메시지 처리',style:Theme.of(context).textTheme.titleLarge),
      Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[const Text('처리율'),const Spacer(),Text('${(progress*100).round()}%',style:const TextStyle(fontSize:24,fontWeight:FontWeight.bold))]),
        const SizedBox(height:12),ClipRRect(borderRadius:BorderRadius.circular(10),child:LinearProgressIndicator(value:progress,minHeight:9)),
        const SizedBox(height:16),Text('처리 ${count(done)} / 수신 ${count(total)}건'),
        const SizedBox(height:10),Text('카카오톡 ${count(stat('todayKakao'))} · 문자 ${count(stat('todaySms'))} · 수동 ${count(stat('todayManual'))}',style:TextStyle(fontSize:14,color:c.onSurfaceVariant)),
        const Divider(height:26),
        Row(children:[const Expanded(child:Text('전체 미분석')),Text('${count(stat('pending'))}건')]),
        const SizedBox(height:9),Row(children:[const Expanded(child:Text('전체 분석 실패')),Text('${count(stat('failed'))}건',style:TextStyle(color:stat('failed')>0?c.error:c.onSurface))]),
        if(stat('failed')>0 || stat('pending')>0) Align(alignment:Alignment.centerRight,child:TextButton.icon(onPressed:()async{if(await act('retry'))toast('재분석을 예약했습니다.');},icon:const Icon(Icons.refresh),label:const Text('재분석'))),
      ]))),
      const SizedBox(height:22),Text('최근 7일 수신 추이',style:Theme.of(context).textTheme.titleLarge),
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(children:[
        SizedBox(height:165,child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
          for(final day in days)Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),child:Column(mainAxisAlignment:MainAxisAlignment.end,children:[
            FittedBox(fit:BoxFit.scaleDown,child:Text(count((day['received'] as num?)?.toInt()??0),style:const TextStyle(fontSize:12))),
            const SizedBox(height:4),
            Container(height:8+110*((day['received'] as num?)?.toInt()??0)/maxCount,width:25,decoration:BoxDecoration(color:day==days.last?c.primary:c.primaryContainer,borderRadius:BorderRadius.circular(6))),
            const SizedBox(height:6),Text(value(day,'label'),style:const TextStyle(fontSize:11)),
          ]))),
        ])),
        const SizedBox(height:8),Text('현재 보관 중인 원문 기준 · 삭제된 메시지는 집계 제외',style:TextStyle(color:c.onSurfaceVariant,fontSize:12)),
      ]))),
      const SizedBox(height:22),Text('자동화 상태',style:Theme.of(context).textTheme.titleLarge),
      Card(child:Column(children:[
        ListTile(leading:Icon(settings['permission']==true?Icons.notifications_active_outlined:Icons.notifications_off_outlined),title:const Text('알림 수집 권한'),subtitle:Text(settings['permission']==true?'허용됨':'허용 필요'),onTap:()=>act('permission'),trailing:const Icon(Icons.chevron_right)),
        ListTile(leading:const Icon(Icons.auto_awesome_outlined),title:const Text('AI 자동 분석'),subtitle:Text(ready?'활성화됨':'설정 확인 필요'),onTap:(){setState(()=>tab=2);refresh();},trailing:const Icon(Icons.chevron_right)),
        ListTile(leading:const Icon(Icons.schedule_outlined),title:const Text('최근 메시지 수집'),subtitle:Text(stamp(dashboard['lastReceived']))),
        ListTile(leading:const Icon(Icons.data_usage),title:const Text('오늘 API 사용량'),subtitle:Text('입력 ${count(stat('input'))} · 출력 ${count(stat('output'))} 토큰'),trailing:Text('${count(stat('calls'))}회')),
      ])),
      const SizedBox(height:8),Text('알림으로 실제 수집된 메시지만 집계합니다.',style:TextStyle(fontSize:13,color:c.onSurfaceVariant),textAlign:TextAlign.center),
    ]));
  }
  Future<void> showOriginals(Json o) async {
    final rows=((o['originals'] as List?)??[]).cast<Json>().toList()
      ..sort((a,b)=>(a['time'] as num? ?? 0).compareTo(b['time'] as num? ?? 0));
    await showModalBottomSheet<void>(context:context,isScrollControlled:true,showDragHandle:true,useSafeArea:true,builder:(ctx)=>SizedBox(
      height:MediaQuery.sizeOf(ctx).height*.78,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Padding(padding:const EdgeInsets.fromLTRB(20,0,20,8),child:Text('주문 원본 메시지',style:Theme.of(ctx).textTheme.titleLarge)),
        Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:Text('${value(o,'sender')} · ${rows.length}개 메시지')),
        Expanded(child:ListView.builder(padding:const EdgeInsets.all(16),itemCount:rows.length,itemBuilder:(ctx,i){final m=rows[i];return Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('${value(m,'sender')} · ${source(value(m,'source'))} · ${stamp(m['time'])}',style:TextStyle(fontSize:13,color:Theme.of(ctx).colorScheme.onSurfaceVariant)),
          const SizedBox(height:10),SelectableText(value(m,'text'),style:const TextStyle(fontSize:18,height:1.45)),
        ])));})),
        Padding(padding:const EdgeInsets.all(16),child:SizedBox(width:double.infinity,child:FilledButton.tonal(onPressed:()=>Navigator.pop(ctx),child:const Text('닫기')))),
      ])));
  }
  Widget orderPage(){
    final list=orders.where((o)=>orderFilter=='전체'||status(value(o,'status'))==orderFilter).toList();
    return Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,12,16,0),child:Row(children:[
        for(final s in ['주문대기','확인필요','변경·취소 확인']) Expanded(child:Card(child:Padding(padding:const EdgeInsets.symmetric(vertical:12,horizontal:4),child:Column(children:[Text('${stat(s=='주문대기'?'waiting':s=='확인필요'?'review':'changeReview')}',style:Theme.of(context).textTheme.titleLarge),Text(s,style:const TextStyle(fontSize:12))])))),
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
          TextButton.icon(onPressed:()=>showOriginals(o),icon:const Icon(Icons.chat_outlined),label:const Text('원본 메시지 보기')),
          if(['WAITING','REVIEW'].contains(st))Row(children:[Expanded(child:OutlinedButton(onPressed:()=>edit(o),child:const Text('수정'))),const SizedBox(width:10),Expanded(flex:2,child:FilledButton(onPressed:st=='WAITING'?()=>toast('주문 홈페이지 연동은 다음 버전에서 제공됩니다.'):null,child:const Text('주문하기')))]),
          if(st=='CHANGE_REVIEW')SizedBox(width:double.infinity,child:FilledButton(onPressed:()=>review(o),child:const Text('변경·취소 확인'))),
        ])));
      }))),
    ]);
  }
  Future<void> confirmDelete(String title,String detail,String method,[Json args=const {}]) async {
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:Text(detail),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('삭제')),
      ]));
    if(yes==true)await act(method,args);
  }
  Future<void> testApi() async {
    if(testingApi)return;
    setState(()=>testingApi=true);
    try{
      final r=await Native.call('testApi') as Json;
      if(!mounted)return;
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(
        title:Text(r['ok']==true?'연결 성공':'연결 실패'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(value(r,'message')),
          if(r['ok']==true)...[
            const SizedBox(height:12),Text('모델: ${value(r,'model')}'),
            Text('입력 ${r['input']} · 출력 ${r['output']} 토큰'),
            const SizedBox(height:8),const Text('가상 주문만 사용했습니다. 실제 주문은 등록하지 않았습니다.'),
          ],
        ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('확인'))],
      ));
    }catch(_){toast('연결 테스트에 실패했습니다.');}
    finally{if(mounted){setState(()=>testingApi=false);refresh();}}
  }
  Future<void> configureSite() async {
    final id=TextEditingController(),pw=TextEditingController();
    final form=GlobalKey<FormState>();
    final saved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('꽃 주문 사이트 계정'),
      content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('휴대폰의 암호화 저장소에만 보관합니다. 기존 값은 보안상 표시하지 않습니다.'),
        const SizedBox(height:16),
        TextFormField(controller:id,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,decoration:InputDecoration(labelText:settings['hasSiteId']==true?'아이디 변경 (선택)':'아이디'),validator:(v)=>(v??'').trim().isEmpty&&settings['hasSiteId']!=true?'아이디를 입력하세요.':null),
        const SizedBox(height:12),
        TextFormField(controller:pw,obscureText:true,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,decoration:InputDecoration(labelText:settings['hasSitePassword']==true?'비밀번호 변경 (선택)':'비밀번호'),validator:(v)=>(v??'').isEmpty&&settings['hasSitePassword']!=true?'비밀번호를 입력하세요.':null),
        const SizedBox(height:12),const Text('빈칸은 기존 값을 유지합니다. 실제 로그인 연동은 사이트가 정해진 후 적용됩니다.',style:TextStyle(fontSize:14)),
      ]))),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:(){if(form.currentState?.validate()==true)Navigator.pop(ctx,true);},child:const Text('암호화 저장'))],
    ));
    final args={'siteId':id.text,'sitePassword':pw.text};id.clear();pw.clear();id.dispose();pw.dispose();
    if(saved==true && await act('saveSite',args))toast('꽃 주문 사이트 계정을 저장했습니다.');
  }
  Future<void> configureKey() async {
    final key=TextEditingController(),model=TextEditingController(text:value(settings,'model'));
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('OpenAI API 설정'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
      const Text('앱 전용 프로젝트 키를 사용하세요. 키는 Android Keystore로 암호화됩니다. 모바일 직접 호출은 탈취 위험이 있습니다.'),
      const SizedBox(height:12),TextField(controller:key,obscureText:true,autocorrect:false,enableSuggestions:false,enableIMEPersonalizedLearning:false,decoration:InputDecoration(labelText:settings['hasKey']==true?'새 API 키 (빈값이면 유지)':'API 키')),
      const SizedBox(height:12),TextField(controller:model,decoration:const InputDecoration(labelText:'API 모델 ID')),
    ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))]));
    final args={'key':key.text,'model':model.text};key.clear();key.dispose();model.dispose();if(ok==true && await act('saveSettings',args))toast('OpenAI 설정을 저장했습니다.');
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
      ListTile(leading:const Icon(Icons.wifi_tethering),title:const Text('API 연결 테스트'),subtitle:const Text('가상 주문으로 실제 모델 호출 · 소량의 API 비용 발생'),trailing:testingApi?const SizedBox(width:22,height:22,child:CircularProgressIndicator(strokeWidth:2)):const Icon(Icons.chevron_right),onTap:settings['hasKey']==true&&!testingApi?testApi:null),
      if(settings['hasKey']==true)ListTile(title:const Text('API 키 삭제'),onTap:()=>confirmDelete('API 키 삭제','저장된 API 키를 삭제하고 AI 자동 분석을 끕니다. 원본 메시지는 유지합니다.','saveSettings',{'clearKey':true,'ai':false})),
      SwitchListTile(title:const Text('외부 AI 전송 동의'),subtitle:const Text('선택한 메시지 원문과 관련 대화가 OpenAI API로 전송됩니다. 권한이 있는 업무 데이터만 사용하세요.'),value:settings['consent']==true,onChanged:(b)=>act('saveSettings',{'consent':b,if(!b)'ai':false})),
      SwitchListTile(title:const Text('AI 자동 분석'),value:settings['ai']==true,onChanged:(b){if(b&&(settings['consent']!=true||settings['hasKey']!=true)){toast('API 키 등록 및 외부 전송 동의가 필요합니다.');return;}act('saveSettings',{'ai':b});}),
      SwitchListTile(title:const Text('로컬 필터링'),subtitle:const Text('기본 OFF · 단독 인증번호 형식의 문자만 제외'),value:settings['local']==true,onChanged:(b)=>act('saveSettings',{'local':b})),
      ListTile(title:const Text('분할 메시지 분석 대기'),subtitle:Text('${settings['wait']??60}초 (OS 상황에 따라 지연)'),onTap:()=>numberSetting('wait','분석 대기 시간(초)',10,600)),
      ListTile(title:const Text('미처리·실패 메시지 재분석'),trailing:const Icon(Icons.refresh),onTap:()async{if(await act('retry'))toast('분석 작업을 예약했습니다.');}),
    ])),
    const SizedBox(height:12),Text('꽃 주문 사이트',style:Theme.of(context).textTheme.titleLarge),
    Card(child:Column(children:[
      ListTile(leading:const Icon(Icons.lock_outline),title:const Text('사이트 아이디 / 비밀번호'),subtitle:Text(settings['hasSiteId']==true&&settings['hasSitePassword']==true?'계정 등록됨 · 암호화 저장':'계정 미등록'),trailing:const Icon(Icons.chevron_right),onTap:configureSite),
      if(settings['hasSiteId']==true||settings['hasSitePassword']==true)ListTile(title:const Text('사이트 계정 삭제'),onTap:()=>confirmDelete('사이트 계정 삭제','휴대폰에 저장된 아이디와 비밀번호를 삭제합니다.','clearSite')),
      const ListTile(leading:Icon(Icons.info_outline),title:Text('로그인 연동 준비'),subtitle:Text('저장된 정보는 추후 꽃 주문 사이트 로그인 모듈에서 사용합니다. 현재 자동 로그인과 주문 전송은 미연동입니다.')),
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
    const SizedBox(height:16),const Text('FlowerAuto v0.3.1 · 로컬 저장 / 주문 홈페이지 연동 예정',textAlign:TextAlign.center,style:TextStyle(fontSize:14)),
  ]);
  @override Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(['대시보드','주문현황','설정'][tab]),actions:[IconButton(tooltip:'새로고침',onPressed:refresh,icon:const Icon(Icons.refresh))]),
    body:initial?const Center(child:CircularProgressIndicator()):error.isNotEmpty?empty(error):switch(tab){0=>dashboardPage(),1=>orderPage(),_=>settingsPage()},
    bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(i){setState(()=>tab=i);refresh();},destinations:const [
      NavigationDestination(icon:Icon(Icons.dashboard_outlined),selectedIcon:Icon(Icons.dashboard),label:'대시보드'),
      NavigationDestination(icon:Icon(Icons.local_florist_outlined),selectedIcon:Icon(Icons.local_florist),label:'주문현황'),
      NavigationDestination(icon:Icon(Icons.settings_outlined),selectedIcon:Icon(Icons.settings),label:'설정'),
    ]),
  );
}
