import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:uuid/uuid.dart';
import '../utils/npay_exchange_amounts.dart';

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
 Map<int,int> stock={};
 List<Map<String,dynamic>> rows=[];
 bool loading=true,working=false;String? error;
 @override void initState(){super.initState();load();}
 void msg(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
 Future<void> load()async{
  if(!mounted)return;
  setState(()=>loading=true);
  try{
   final uid=db.auth.currentUser!.id;
   final c=await db.from('roadmap_exchange_settings').select().single().timeout(const Duration(seconds:15));
   final counts=await db.rpc('roadmap_npay_stock_status').timeout(const Duration(seconds:15)) as List;
   final availableStock=<int,int>{for(final q in counts)(q['amount'] as num).toInt():(q['available'] as num).toInt()};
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
   setState((){cfg=Map<String,dynamic>.from(c);balance=b;rows=r;stock=availableStock;error=null;});
  }catch(e){if(mounted)setState(()=>error='$e');}finally{if(mounted)setState(()=>loading=false);}
 }
 Future<void> run(Future<void> Function() action)async{
  if(working)return;
  setState(()=>working=true);
  try{await action();await load();}catch(e){msg('처리 실패: $e');}finally{if(mounted)setState(()=>working=false);}
 }
 Future<void> apply(int amount)async{
  final avail=(balance['balance'] as num?)?.toInt()??0;
  if(!canExchangeNpay(amount,avail)||cfg['enabled']!=true||rows.any((q)=>q['status']=='pending')||working||loading||(stock[amount]??0)<=0)return;
  final token=const Uuid().v4();
  final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
    title:const Text('네이버페이 포인트 전환'),
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('${_number(amount)}원 네이버페이 쿠폰',style:const TextStyle(fontSize:20,fontWeight:FontWeight.bold)),
      const SizedBox(height:8),
      Text('신청 포인트: ${_number(amount)}P'),
      Text('전환 후 사용 가능: ${_number(avail-amount)}P'),
      const SizedBox(height:8),
      const Text('1P = 네이버페이 1P. 전환 즉시 쿠폰이 자동 지급되고 포인트가 차감됩니다. 지급 완료 후 취소할 수 없습니다.'),
    ]),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('전환하기'))]));
  if(yes!=true||!mounted)return;
  await run(()async{await db.rpc('roadmap_exchange_request',params:{'p_id':token,'p_amount':amount});msg('자동 전환 완료! 아래에서 쿠폰번호를 확인하세요.');});
 }
 Future<void> settings()async{
  bool enabled=cfg['enabled']==true;
  final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>AlertDialog(
    title:const Text('네이버페이 전환 설정'),
    content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      SwitchListTile(value:enabled,onChanged:(v)=>setS(()=>enabled=v),title:const Text('자동 전환 활성화')),
      const Text('전환 금액: 2,000원 / 5,000원 / 10,000원'),
      const SizedBox(height:8),
      const Text('미사용 쿠폰 재고를 등록한 뒤 활성화하세요.'),
    ]),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))])));
  if(ok!=true||!mounted)return;
  await run(()async{await db.rpc('roadmap_exchange_configure',params:{'p_enabled':enabled,'p_unit':npayExchangeAmounts.first});});
 }
 Future<void> addStock()async{
  final code=TextEditingController();
  int amount=npayExchangeAmounts.first;
  DateTime? expiry;
  bool verified=false;
  try{
   final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>AlertDialog(
    title:const Text('미사용 네이버페이 쿠폰 등록'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      DropdownButtonFormField<int>(value:amount,decoration:const InputDecoration(labelText:'쿠폰 금액'),
        items:npayExchangeAmounts.map((a)=>DropdownMenuItem(value:a,child:Text('${_number(a)}원'))).toList(),
        onChanged:(v)=>setS(()=>amount=v??npayExchangeAmounts.first)),
      TextField(controller:code,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'실제 구매한 쿠폰번호')),
      TextButton.icon(onPressed:()async{
        final now=DateTime.now();final first=DateTime(now.year,now.month,now.day+1);
        final picked=await showDatePicker(context:ctx,initialDate:expiry??first,firstDate:first,lastDate:DateTime(now.year+10));
        if(picked!=null&&ctx.mounted)setS(()=>expiry=picked);
      },icon:const Icon(Icons.calendar_month),label:Text(expiry==null?'쿠폰 유효기간 선택':expiry!.toIso8601String().split('T').first)),
      CheckboxListTile(value:verified,onChanged:(v)=>setS(()=>verified=v??false),title:const Text('실제 구매한 미사용 쿠폰이며 금액과 유효기간이 일치합니다.')),
    ])),
    actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:verified&&expiry!=null?()=>Navigator.pop(ctx,true):null,child:const Text('재고 등록'))])));
   if(ok!=true||!mounted)return;
   if(code.text.trim().isEmpty){msg('쿠폰번호를 입력하세요.');return;}
   await run(()async{await db.rpc('roadmap_npay_stock_add',params:{'p_amount':amount,'p_code':code.text.trim(),'p_expires':expiry!.toIso8601String().split('T').first});msg('자동 지급용 쿠폰 재고가 등록되었습니다.');});
  }finally{code.dispose();}
 }
 Future<void> cancel(Map<String,dynamic> q)async{
  final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('전환 신청 취소'),content:const Text('신청을 취소하고 보류 포인트를 해제할까요?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('닫기')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('신청 취소'))]));
  if(yes==true&&mounted)await run(()async{await db.rpc('roadmap_exchange_cancel',params:{'p_id':q['id']});});
 }
 @override Widget build(BuildContext context){
  final unit=npayExchangeAmounts.first;
  final available=(balance['balance'] as num?)?.toInt()??0;
  final pending=rows.where((q)=>q['status']=='pending').toList();
  return Scaffold(appBar:AppBar(title:Text(widget.admin?'네이버페이 전환 관리':'네이버페이 포인트 전환'),actions:[
   if(widget.admin)IconButton(onPressed:loading||working?null:settings,icon:const Icon(Icons.settings)),
   IconButton(onPressed:loading||working?null:load,icon:const Icon(Icons.refresh)),
  ]),body:RefreshIndicator(onRefresh:load,child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
   if(loading||working)const LinearProgressIndicator(),
   if(error!=null)Text('조회 실패: $error'),
   if(widget.admin)...[
    Card(child:ListTile(title:Text(cfg['enabled']==true?'자동 전환 활성화':'자동 전환 중지'),subtitle:const Text('관리자 승인 없이 보유 쿠폰 자동 지급'),trailing:TextButton(onPressed:loading||working?null:settings,child:const Text('설정')))),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const Text('자동 지급용 쿠폰 재고',style:TextStyle(fontWeight:FontWeight.bold)),
      for(final a in npayExchangeAmounts)ListTile(dense:true,title:Text('${_number(a)}원'),trailing:Text('${stock[a]??0}장')),
      FilledButton.icon(onPressed:loading||working||error!=null?null:addStock,icon:const Icon(Icons.add),label:const Text('구매한 쿠폰 재고 등록')),
    ]))),
   ]
   else Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    const Text('사용 가능 로드맵 포인트'),Text('${_number(available)} P',style:Theme.of(context).textTheme.headlineMedium),
    Text('신청 보류 ${_number(pending.fold<int>(0,(v,q)=>v+(q['amount'] as num).toInt()))}P'),
    Text('최소 ${_number(unit)}P · 1P = 네이버페이 1P'),
    const SizedBox(height:8),
    for(final amount in npayExchangeAmounts)
      Padding(padding:const EdgeInsets.only(bottom:8),child:FilledButton.tonalIcon(
        onPressed:!loading&&!working&&error==null&&cfg['enabled']==true&&canExchangeNpay(amount,available)&&pending.isEmpty&&(stock[amount]??0)>0?()=>apply(amount):null,
        icon:const Icon(Icons.swap_horiz),
        label:Text('네이버페이 ${_number(amount)}원 전환${(stock[amount]??0)==0&&cfg['enabled']==true?' · 재고 없음':''}'))),
    if(cfg['enabled']!=true)const Text('현재 전환 준비 중입니다.'),
    if(cfg['enabled']==true&&available<unit)Text('전환하려면 ${_number(unit)}P 이상 필요합니다.'),
    if(pending.isNotEmpty)const Text('진행 중인 신청이 있습니다.'),
    const Text('전환 완료 즉시 아래에서 쿠폰번호를 확인하고 네이버페이에서 등록할 수 있습니다. 재고가 없으면 포인트는 차감되지 않습니다.'),
   ]))),
   const SizedBox(height:12),Text(widget.admin?'자동 전환 내역':'전환 및 쿠폰 내역',style:Theme.of(context).textTheme.titleMedium),
   if(rows.isEmpty&&!loading)const ListTile(title:Text('전환 내역이 없습니다.')),
   for(final q in rows)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    Row(children:[Expanded(child:Text('${_number(q['amount'])}P',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold))),Text(_status(q['status']))]),
    Text(_date(q['created_at'])),
    if('${q['reason']??''}'.isNotEmpty)Text('${q['reason']}'),
    if(!widget.admin&&q['status']=='pending')OutlinedButton(onPressed:working?null:()=>cancel(q),child:const Text('기존 신청 취소')),
    if(!widget.admin&&q['status']=='issued')...[
     SelectableText('${q['coupon_code']??''}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
     OutlinedButton.icon(onPressed:()async{await Clipboard.setData(ClipboardData(text:'${q['coupon_code']}'));msg('쿠폰번호를 복사했습니다.');},icon:const Icon(Icons.copy),label:const Text('쿠폰번호 복사')),
     FilledButton(onPressed:()async{if(!await launchUrl(Uri.parse('https://pay.naver.com/'),mode:LaunchMode.externalApplication))msg('네이버페이를 열 수 없습니다.');},child:const Text('네이버페이 쿠폰 등록')),
    ],
   ]))),
  ])));
 }
}
