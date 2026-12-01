import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'npay_exchange_screen.dart';

String rewardNumber(dynamic value) => (int.tryParse('$value') ?? 0).toString().replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');
String rewardDate(dynamic value) => DateTime.tryParse('$value')?.toLocal().toString().substring(0,16) ?? '';

class MemberRewardCard extends StatefulWidget {
  const MemberRewardCard({super.key, required this.active});
  final bool active;
  @override State<MemberRewardCard> createState() => _MemberRewardCardState();
}
class _MemberRewardCardState extends State<MemberRewardCard> {
  Future<Map<String,dynamic>>? data;
  Future<Map<String,dynamic>> load() async {
    final rows = await Supabase.instance.client.rpc('roadmap_reward_balance').timeout(const Duration(seconds: 15)) as List;
    return Map<String,dynamic>.from(rows.first as Map);
  }
  @override void initState(){super.initState();if(widget.active)data=load();}
  @override void didUpdateWidget(covariant MemberRewardCard oldWidget){super.didUpdateWidget(oldWidget);if(widget.active&&!oldWidget.active)data=load();}
  @override Widget build(BuildContext context)=>Card(child:Padding(padding:const EdgeInsets.all(16),
    child:FutureBuilder<Map<String,dynamic>>(future:data,builder:(context,snap){
      if(snap.hasError)return ListTile(title:const Text('포인트 조회 실패'),trailing:IconButton(onPressed:()=>setState(()=>data=load()),icon:const Icon(Icons.refresh)));
      if(data==null)return ListTile(title:const Text('포인트 조회'),trailing:TextButton(onPressed:()=>setState(()=>data=load()),child:const Text('조회')));
      if(!snap.hasData)return const Text('포인트 조회 중…');
      final row=snap.data!;
      return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('보유 로드맵 포인트'),
        Text('${rewardNumber(row['balance'])} P',style:Theme.of(context).textTheme.headlineMedium),
        Text('누적 지급 ${rewardNumber(row['earned'])}P · 누적 차감 ${rewardNumber(row['spent'])}P'),
        const SizedBox(height:8),
        OutlinedButton.icon(onPressed:()async{
          await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>const MemberRewardHistoryScreen()));
          if(mounted)setState(()=>data=load());
        },icon:const Icon(Icons.receipt_long),label:const Text('포인트 지급·차감 내역')),
        FilledButton.icon(onPressed:()async{
          await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>const NpayExchangeScreen()));
          if(mounted)setState(()=>data=load());
        },icon:const Icon(Icons.swap_horiz),label:const Text('네이버페이 포인트로 전환하기')),
      ]);
    })));
}
class MemberRewardHistoryScreen extends StatefulWidget {
  const MemberRewardHistoryScreen({super.key});
  @override State<MemberRewardHistoryScreen> createState()=>_MemberRewardHistoryScreenState();
}
class _MemberRewardHistoryScreenState extends State<MemberRewardHistoryScreen>{
  final db=Supabase.instance.client;
  Map<String,dynamic> balance={};
  List<Map<String,dynamic>> entries=[],requests=[];
  bool loading=true,more=true;String? error;
  Future<void> load({bool next=false})async{
    if(next&&(!more||loading))return;
    setState(()=>loading=true);
    try{
      final uid=db.auth.currentUser!.id;
      final offset=next?entries.length:0;
      final a=await Future.wait<dynamic>(<Future<dynamic>>[
        db.rpc('roadmap_reward_balance'),
        db.from('roadmap_reward_ledger').select().eq('user_id',uid).order('id',ascending:false).range(offset,offset+99),
        db.from('roadmap_reward_requests').select('id,title,status,reason,created_at').eq('user_id',uid).neq('status','paid').order('created_at',ascending:false).limit(100),
        db.from('roadmap_reward_settings').select().single(),
        db.rpc('roadmap_member_level'),
      ]).timeout(const Duration(seconds: 15));
      if(!mounted)return;
      final rows=List<Map<String,dynamic>>.from(a[1] as List);
      final cfg=Map<String,dynamic>.from(a[3] as Map);
      setState(() {
        balance={...Map<String,dynamic>.from((a[0] as List).first as Map),...cfg,...Map<String,dynamic>.from((a[4] as List).first as Map)};
        entries=next?[...entries,...rows]:rows;
        requests=List<Map<String,dynamic>>.from(a[2] as List).where((q)=>q['status']!='paid').toList();
        more=rows.length==100;
        error=null;
      });
    }catch(e){if(mounted)setState(()=>error='$e');}finally{if(mounted)setState(()=>loading=false);}
  }
  @override void initState(){super.initState();load();}
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('내 포인트'),actions:[IconButton(onPressed:()=>load(),icon:const Icon(Icons.refresh))]),body:RefreshIndicator(onRefresh:()=>load(),child:ListView(physics:const AlwaysScrollableScrollPhysics(),padding:const EdgeInsets.all(16),children:[
    if(loading)const LinearProgressIndicator(),
    if(error!=null)Text('조회 실패: $error'),
    Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('사용 가능 포인트'),Text('${rewardNumber(balance['balance'])} P',style:Theme.of(context).textTheme.headlineMedium),
      Text('총 지급 ${rewardNumber(balance['earned'])}P · 총 차감 ${rewardNumber(balance['spent'])}P'),
      Text('이번 달 적립 ${rewardNumber(balance['month_earned'])} / ${rewardNumber(balance['monthly_cap'])}P'),
      if(balance['enabled']==false)const Text('현재 포인트 지급 기능이 중지되어 있습니다.'),
      const Text('장소 및 리뷰 등록 횟수에는 제한이 없습니다.'),
      const SizedBox(height:8),
      FilledButton.icon(onPressed:()async{await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>const NpayExchangeScreen()));if(mounted)await load();},icon:const Icon(Icons.swap_horiz),label:const Text('네이버페이 포인트로 전환하기')),
    ]))),
    const SizedBox(height:16),const Text('지급·차감 내역',style:TextStyle(fontSize:17,fontWeight:FontWeight.bold)),
    if(entries.isEmpty&&!loading)const ListTile(title:Text('아직 지급·차감 내역이 없습니다.')),
    for(final e in entries)ListTile(title:Text('${e['reason']}'),subtitle:Text(rewardDate(e['created_at'])),trailing:Text('${(e['delta'] as num)>0?'+':''}${rewardNumber(e['delta'])}P',style:TextStyle(fontWeight:FontWeight.bold,color:(e['delta'] as num)>0?Colors.green:Theme.of(context).colorScheme.error))),
    if(more&&entries.isNotEmpty)TextButton(onPressed:loading?null:()=>load(next:true),child:const Text('이전 내역 더 보기')),
    if(requests.isNotEmpty)...[
      const Divider(),
      const Text('검토 대기 · 미지급 내역',style:TextStyle(fontWeight:FontWeight.bold)),
      for(final q in requests)ListTile(
        title:Text('${q['title']}'),
        subtitle:Text([rewardDate(q['created_at']),if('${q['reason']??''}'.trim().isNotEmpty)'${q['reason']}'].join(' · ')),
        trailing:Text(q['status']=='rejected'?'미지급':q['status']=='approved_no_points'?'활동 인정':'검토 대기')),
    ],
  ])));
}
