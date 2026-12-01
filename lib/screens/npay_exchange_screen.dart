import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';

String _number(dynamic v)=>(int.tryParse('$v')??0).toString().replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'),(_)=>',');
String _status(dynamic s)=>switch(s){'pending'=>'지급 대기','issued'=>'쿠폰 지급 완료','cancelled'=>'신청 취소','rejected'=>'반려',_=>'확인 필요'};
String _date(dynamic d)=>DateTime.tryParse('$d')?.toLocal().toString().substring(0,16)??'';
class NpayExchangeScreen extends StatefulWidget {
 const NpayExchangeScreen({super.key,this.admin=false,this.requestId});
 final bool admin; final String? requestId;
 @override State<NpayExchangeScreen> createState()=>_NpayExchangeState();
}
class _NpayExchangeState extends State<NpayExchangeScreen>{
 final db=Supabase.instance.client;
 Map<String,dynamic> cfg={}, balance={};
 List<Map<String,dynamic>> rows=[];
 bool loading=true,working=false,opened=false;String? error;
 @override void initState(){super.initState();load();}
 void msg(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
 Future<void> load()async{
  if(!mounted)return;
  setState(()=>loading=true);
  try{
   final uid=db.auth.currentUser!.id;
   final c=await db.from('roadmap_exchange_settings').select().single().timeout(const Duration(seconds:15));
   final List<Map<String,dynamic>> r;
   Map<String,dynamic> b={};
   if(widget.admin){
    r=List<Map<String,dynamic>>.from(await db.from('roadmap_npay_exchanges').select('id,user_id,amount,status,reason,created_at,handled_at').order('created_at',ascending:false).limit(500).timeout(const Duration(seconds:15)));
   }else{
    r=List<Map<String,dynamic>>.from(await db.from('roadmap_npay_exchanges').select().eq('user_id',uid).order('created_at',ascending:false).limit(100).timeout(const Duration(seconds:15)));
    final v=await db.rpc('roadmap_reward_balance').timeout(const Duration(seconds:15)) as List;
    b=Map<String,dynamic>.from(v.first as Map);
   }
   if(!mounted)return;
   setState((){cfg=Map<String,dynamic>.from(c);balance=b;rows=r;error=null;});
   if(widget.admin&&!opened&&widget.requestId!=null){
    opened=true;
    final q=await db.from('roadmap_npay_exchanges').select('id,user_id,amount,status,reason,created_at,handled_at').eq('id',widget.requestId!).maybeSingle();
    if(mounted&&q!=null)await detail(Map<String,dynamic>.from(q));
   }
  }catch(e){if(mounted)setState(()=>error='$e');}finally{if(mounted)setState(()=>loading=false);}
 }
 Future<void> run(Future<void> Function() action)async{
  if(working)return;
  setState(()=>working=true);
  try{await action();await load();}catch(e){msg('처리 실패: $e');}finally{if(mounted)setState(()=>working=false);}
 }
 Future<void> apply()async{
  final unit=(cfg['unit_points'] as num?)?.toInt()??5000;
  final avail=(balance['balance'] as num?)?.toInt()??0;
  final c=TextEditingController(text:'$unit');
  final token=const Uuid().v4();
  try{
   final n=await showDialog<int>(context:context,builder:(ctx)=>AlertDialog(title:const Text('네이버페이 포인트 전환'),content:Column(mainAxisSize:MainAxisSize.min,children:[
    Text('사용 가능 ${_number(avail)}P · ${_number(unit)}P 단위'),
    TextField(controller:c,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],decoration:const InputDecoration(labelText:'전환 신청 포인트')),
    const SizedBox(height:8),const Text('1P = 네이버페이 1P. 신청 금액은 보류되며 관리자 쿠폰 지급 시 차감됩니다. 지급 전 취소할 수 있습니다.'),
   ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('취소')),FilledButton(onPressed:(){final v=int.tryParse(c.text);if(v==null||v<unit||v%unit!=0||v>avail){msg('전환 단위와 사용 가능 포인트를 확인하세요.');return;}Navigator.pop(ctx,v);},child:const Text('전환 신청'))]));
   if(n==null||!mounted)return;
   await run(()async{await db.rpc('roadmap_exchange_request',params:{'p_id':token,'p_amount':n});msg('전환 신청이 접수되었습니다.');});
  }finally{c.dispose();}
 }
 Future<void> settings()async{
  final c=TextEditingController(text:'${cfg['unit_points']??5000}');
  bool enabled=cfg['enabled']==true;
  try{
   final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>AlertDialog(title:const Text('네이버페이 전환 설정'),content:Column(mainAxisSize:MainAxisSize.min,children:[
    SwitchListTile(value:enabled,onChanged:(v)=>setS(()=>enabled=v),title:const Text('전환 신청 활성화')),
    TextField(controller:c,keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],decoration:const InputDecoration(labelText:'최소 전환 및 전환 단위(P)')),
    const Text('실제 쿠폰 구매 및 지급 준비가 되었을 때 활성화하세요.'),
   ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))])));
   if(ok!=true||!mounted)return;
   final unit=int.tryParse(c.text);if(unit==null||unit<1000||unit>100000){msg('1,000~100,000P 사이로 입력하세요.');return;}
   await run(()async{await db.rpc('roadmap_exchange_configure',params:{'p_enabled':enabled,'p_unit':unit});});
  }finally{c.dispose();}
 }
 Future<void> detail(Map<String,dynamic> q)async{
  if(q['status']!='pending'){msg('이미 처리된 신청입니다.');return;}
  final profile=await db.from('profiles').select('username,nickname').eq('id',q['user_id']).maybeSingle();
  if(!mounted)return;
  final code=TextEditingController(),reason=TextEditingController();
  bool checked=false;
  try{
   final issue=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>AlertDialog(title:const Text('전환 신청 처리'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Text('${profile?['nickname']??''} (${profile?['username']??''})'),
    Text('지급할 네이버페이 쿠폰: ${_number(q['amount'])}원',style:const TextStyle(fontWeight:FontWeight.bold)),
    TextField(controller:code,decoration:const InputDecoration(labelText:'실제 구매한 쿠폰번호')),
    CheckboxListTile(value:checked,onChanged:(v)=>setS(()=>checked=v??false),title:const Text('미사용 쿠폰이며 요청 금액과 일치함을 확인했습니다.')),
    const Divider(),TextField(controller:reason,decoration:const InputDecoration(labelText:'반려 사유 (반려 시 필수)')),
   ])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('닫기')),TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('반려')),FilledButton(onPressed:checked?()=>Navigator.pop(ctx,true):null,child:const Text('쿠폰 지급 및 차감'))])));
   if(issue==null||!mounted)return;
   if(issue&&code.text.trim().isEmpty){msg('실제 쿠폰번호를 입력하세요.');return;}
   if(!issue&&reason.text.trim().isEmpty){msg('반려 사유를 입력하세요.');return;}
   await run(()async{await db.rpc('roadmap_exchange_decide',params:{'p_id':q['id'],'p_issue':issue,'p_code':code.text.trim(),'p_reason':reason.text.trim()});msg(issue?'쿠폰 지급 완료':'반려 완료');});
  }finally{code.dispose();reason.dispose();}
 }
 Future<void> cancel(Map<String,dynamic> q)async{
  final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('전환 신청 취소'),content:const Text('신청을 취소하고 보류 포인트를 해제할까요?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('닫기')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('신청 취소'))]));
  if(yes==true&&mounted)await run(()async{await db.rpc('roadmap_exchange_cancel',params:{'p_id':q['id']});});
 }
 @override Widget build(BuildContext context){
  final unit=(cfg['unit_points'] as num?)?.toInt()??5000;
  final available=(balance['balance'] as num?)?.toInt()??0;
  final pending=rows.where((q)=>q['status']=='pending').toList();
  return Scaffold(appBar:AppBar(title:Text(widget.admin?'네이버페이 전환 관리':'네이버페이 포인트 전환'),actions:[
   if(widget.admin)IconButton(onPressed:loading||working?null:settings,icon:const Icon(Icons.settings)),
   IconButton(onPressed:loading||working?null:load,icon:const Icon(Icons.refresh)),
  ]),body:RefreshIndicator(onRefresh:load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
   if(loading||working)const LinearProgressIndicator(),
   if(error!=null)Text('조회 실패: $error'),
   if(widget.admin)Card(child:ListTile(title:Text(cfg['enabled']==true?'전환 신청 활성화':'전환 신청 중지'),subtitle:Text('최소 ${_number(unit)}P · 대기 ${pending.length}건'),trailing:TextButton(onPressed:loading||working?null:settings,child:const Text('설정'))))
   else Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('사용 가능 로드맵 포인트'),Text('${_number(available)} P',style:Theme.of(context).textTheme.headlineMedium),
    Text('신청 보류 ${_number(pending.fold<int>(0,(v,q)=>v+(q['amount'] as num).toInt()))}P'),
    Text('최소 ${_number(unit)}P · 1P = 네이버페이 1P'),
    const SizedBox(height:8),
    FilledButton.icon(onPressed:!loading&&!working&&error==null&&cfg['enabled']==true&&available>=unit&&pending.isEmpty?apply:null,icon:const Icon(Icons.swap_horiz),label:const Text('네이버페이 포인트로 전환하기')),
    if(cfg['enabled']!=true)const Text('현재 전환 준비 중입니다.'),
    if(cfg['enabled']==true&&available<unit)Text('전환하려면 ${_number(unit)}P 이상 필요합니다.'),
    if(pending.isNotEmpty)const Text('진행 중인 신청이 있습니다.'),
    const Text('관리자가 실제 쿠폰을 지급하면 아래에서 쿠폰번호를 확인하고 네이버페이에서 등록할 수 있습니다.'),
   ]))),
   const SizedBox(height:12),Text(widget.admin?'전환 신청 목록':'전환 신청 및 쿠폰 내역',style:Theme.of(context).textTheme.titleMedium),
   if(rows.isEmpty&&!loading)const ListTile(title:Text('전환 내역이 없습니다.')),
   for(final q in rows)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Row(children:[Expanded(child:Text('${_number(q['amount'])}P',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),Text(_status(q['status']))]),
    Text(_date(q['created_at'])),
    if('${q['reason']??''}'.isNotEmpty)Text('${q['reason']}'),
    if(q['status']=='pending')OutlinedButton(onPressed:working?null:()=>widget.admin?detail(q):cancel(q),child:Text(widget.admin?'신청 확인 및 지급':'신청 취소')),
    if(!widget.admin&&q['status']=='issued')...[
     SelectableText('${q['coupon_code']??''}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
     OutlinedButton.icon(onPressed:()async{await Clipboard.setData(ClipboardData(text:'${q['coupon_code']}'));msg('쿠폰번호를 복사했습니다.');},icon:const Icon(Icons.copy),label:const Text('쿠폰번호 복사')),
     FilledButton(onPressed:()async{if(!await launchUrl(Uri.parse('https://pay.naver.com/'),mode:LaunchMode.externalApplication))msg('네이버페이를 열 수 없습니다.');},child:const Text('네이버페이 쿠폰 등록')),
    ],
   ]))),
  ])));
 }
}
