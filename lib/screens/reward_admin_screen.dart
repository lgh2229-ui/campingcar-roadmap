import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import 'member_reward_screen.dart';
import 'npay_exchange_screen.dart';
import '../utils/reward_level_order.dart';

class RewardAdminScreen extends StatefulWidget{
 const RewardAdminScreen({super.key,this.requestId});
 final String? requestId;
 @override State<RewardAdminScreen> createState()=>_RewardAdminScreenState();
}
class _RewardAdminScreenState extends State<RewardAdminScreen>{
 final db=Supabase.instance.client;
 List<Map<String,dynamic>> rows=[];
 Map<String,dynamic> cfg={};
 List<Map<String,dynamic>> levels=[];
 bool busy=true,showDone=false,opened=false;String? error;
 Future<void> load()async{
  if(mounted)setState(()=>busy=true);
  try{
   final a=await Future.wait<dynamic>(<Future<dynamic>>[db.from('roadmap_reward_requests').select().order('created_at',ascending:false).limit(500),db.from('roadmap_reward_settings').select().single(),db.from('roadmap_reward_levels').select().order('level_no',ascending:true)]);
   if(!mounted)return;
   setState((){rows=List<Map<String,dynamic>>.from(a[0] as List);cfg=Map<String,dynamic>.from(a[1] as Map);levels=orderedRewardLevels(a[2] as List);error=null;});
   if(!opened&&widget.requestId!=null){opened=true;final q=await db.from('roadmap_reward_requests').select().eq('id',widget.requestId!).maybeSingle();if(mounted&&q!=null)await detail(Map<String,dynamic>.from(q));}
  }catch(e){if(mounted)setState(()=>error='$e');}finally{if(mounted)setState(()=>busy=false);}
 }
 @override void initState(){super.initState();load();}
 void msg(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
 Future<void> settings()async{
  if(levels.length!=6){msg('레벨 설정을 불러온 후 다시 시도하세요.');return;}
  final caps=levels.map((l)=>TextEditingController(text:'${l['monthly_cap']}')).toList();
  final xp=levels.map((l)=>TextEditingController(text:'${l['min_xp']}')).toList();
  final budget=TextEditingController(text:'${cfg['monthly_budget']??30000}');
  bool enabled=cfg['enabled']==true;
  try{
   final ok=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>AlertDialog(title:const Text('레벨별 포인트 설정'),content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
    SwitchListTile(value:enabled,onChanged:(v)=>setS(()=>enabled=v),title:const Text('포인트 지급 활성화')),
    TextField(controller:budget,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'전체 월 예산 (P)')),
    const SizedBox(height:12),
    const Text('장소·업체 승인 10 XP · 사진 리뷰 승인 1 XP\n리뷰 지급 10P · 관리자 확인 필수'),
    for(var i=0;i<6;i++)...[
      const Divider(),
      Text('Lv.${levels[i]['level_no']} ${levels[i]['level_name']}',style:const TextStyle(fontWeight:FontWeight.bold)),
      Row(children:[
        Expanded(child:TextField(controller:xp[i],enabled:levels[i]['level_no']!=1,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'승급 XP'))),
        const SizedBox(width:12),
        Expanded(child:TextField(controller:caps[i],keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'월 한도 P'))),
      ]),
    ],
   ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('저장'))])));
   if(ok!=true)return;
   final c=caps.map((x)=>int.tryParse(x.text)).toList(),t=xp.map((x)=>int.tryParse(x.text)).toList(),b=int.tryParse(budget.text);
   if(c.any((x)=>x==null||x<0)||t.any((x)=>x==null||x<0)||b==null||b<0){msg('점수와 한도를 정확하게 입력하세요.');return;}
   await db.rpc('roadmap_reward_configure_levels',params:{'p_enabled':enabled,'p_budget':b,'p_caps':c.cast<int>(),'p_thresholds':t.cast<int>()});await load();msg('저장되었습니다.');
  }catch(e){msg('설정 실패: $e');}finally{for(final c in [...caps,...xp,budget]){c.dispose();}}
 }
 Future<void> detail(Map<String,dynamic> q)async{
  final author=await db.from('profiles').select('nickname,username').eq('id',q['user_id']).maybeSingle();
  final memberLevels=await db.rpc('roadmap_member_level',params:{'p_user':q['user_id']}) as List;
  final memberLevel=Map<String,dynamic>.from(memberLevels.first as Map);
  final memberBalances=await db.rpc('roadmap_reward_balance',params:{'p_user':q['user_id']}) as List;
  final memberBalance=Map<String,dynamic>.from(memberBalances.first as Map);
  if(!mounted)return;
  final name='${author?['nickname']??author?['username']??'회원'}';
  bool working=false;
  final reason=TextEditingController();
  try{
   final changed=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,useSafeArea:true,showDragHandle:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>SafeArea(child:Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(ctx).bottom),child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.76,child:ListView(padding:const EdgeInsets.all(18),children:[
     Text('${q['title']}',style:Theme.of(ctx).textTheme.titleLarge),
     Text('작성자: $name · ${rewardDate(q['created_at'])}'),
     Text('Lv.${memberLevel['level_no']} ${memberLevel['level_name']} · 이번 달 ${rewardNumber(memberBalance['month_earned'])} / ${rewardNumber(memberLevel['monthly_cap'])}P'),
     const Divider(),Text('${q['body']}'),
     for(final url in List<String>.from(q['photo_urls']??[]))Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Image.network(url,height:240,fit:BoxFit.contain,errorBuilder:(_,__,___)=>const Text('사진 확인 실패'))),
     Text(q['status']=='paid'?'지급 완료':q['status']=='rejected'?'미지급: ${q['reason']}':q['status']=='approved_no_points'?'활동 인정 · 미지급':'지급 대기'),
     if(q['status']=='pending')...[
       FilledButton.icon(onPressed:working||cfg['enabled']!=true?null:()async{
         final confirm=await showDialog<bool>(context:ctx,builder:(d)=>AlertDialog(title:const Text('포인트 지급 확인'),content:Text('$name 회원에게 ${cfg['review_points']}P를 지급할까요?'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('지급'))]));
         if(confirm!=true||!ctx.mounted)return;
         setS(()=>working=true);
         try{await db.rpc('roadmap_reward_decide',params:{'p_id':q['id'],'p_pay':true,'p_reason':''});if(ctx.mounted)Navigator.pop(ctx,true);}catch(e){msg('지급 실패: $e');if(ctx.mounted)setS(()=>working=false);}
       },icon:const Icon(Icons.check_circle_outline),label:Text('${cfg['review_points']??10}P 지급')),
       if(cfg['enabled']!=true)const Text('관리자 예산 설정에서 지급을 먼저 활성화하세요.'),
       OutlinedButton(onPressed:working?null:()async{
         final yes=await showDialog<bool>(context:ctx,builder:(d)=>AlertDialog(title:const Text('활동만 인정'),content:const Text('사진 리뷰 활동점수 1 XP만 인정하고 포인트는 지급하지 않습니다.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('활동 인정'))]));
         if(yes!=true||!ctx.mounted)return;
         setS(()=>working=true);
         try{await db.rpc('roadmap_reward_decide',params:{'p_id':q['id'],'p_pay':null,'p_reason':''});if(ctx.mounted)Navigator.pop(ctx,true);}catch(e){msg('처리 실패: $e');if(ctx.mounted)setS(()=>working=false);}
       },child:const Text('활동 인정 · 포인트 미지급')),
       TextField(controller:reason,enabled:!working,decoration:const InputDecoration(labelText:'미지급 사유')),
       OutlinedButton(onPressed:working?null:()async{
         if(reason.text.trim().isEmpty){msg('미지급 사유를 입력하세요.');return;}
         setS(()=>working=true);
         try{await db.rpc('roadmap_reward_decide',params:{'p_id':q['id'],'p_pay':false,'p_reason':reason.text.trim()});if(ctx.mounted)Navigator.pop(ctx,true);}catch(e){msg('처리 실패: $e');if(ctx.mounted)setS(()=>working=false);}
       },child:const Text('미지급 처리')),
     ],
   ]))))));
   if(changed==true&&mounted){msg('처리되었습니다.');await load();}
  }finally{reason.dispose();}
 }
 Future<void> debit()async{
  final search=TextEditingController(),amount=TextEditingController(),reason=TextEditingController();
  final token=const Uuid().v4();
  Map<String,dynamic>? member;String? result;bool working=false;
  try{
   await showDialog<void>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,setS)=>AlertDialog(title:const Text('회원 포인트 차감'),content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
    TextField(controller:search,enabled:!working,decoration:const InputDecoration(labelText:'정확한 회원 아이디')),
    OutlinedButton(onPressed:working?null:()async{
     try{
      final m=await db.from('profiles').select('id,username,nickname').eq('username',search.text.trim()).maybeSingle();
      if(m==null){if(ctx.mounted)setS((){member=null;result='회원 없음';});return;}
      final b=await db.rpc('roadmap_reward_balance',params:{'p_user':m['id']}) as List;
      if(ctx.mounted)setS((){member=Map<String,dynamic>.from(m);result='${m['nickname']??m['username']} · 잔액 ${rewardNumber(b.first['balance'])}P';});
     }catch(e){if(ctx.mounted)setS(()=>result='조회 실패: $e');}
    },child:const Text('회원 확인')),
    if(result!=null)Text(result!),
    TextField(controller:amount,enabled:!working,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'차감 포인트')),
    TextField(controller:reason,enabled:!working,decoration:const InputDecoration(labelText:'차감 사유')),
   ])),actions:[
    TextButton(onPressed:working?null:()=>Navigator.pop(ctx),child:const Text('닫기')),
    FilledButton(onPressed:working||member==null?null:()async{
     final n=int.tryParse(amount.text);if(n==null||n<=0||reason.text.trim().isEmpty){msg('금액과 사유를 입력하세요.');return;}
     final yes=await showDialog<bool>(context:ctx,builder:(d)=>AlertDialog(title:const Text('차감 확인'),content:Text('${member!['username']} 회원의 포인트 $n P를 차감합니다.'),actions:[TextButton(onPressed:()=>Navigator.pop(d,false),child:const Text('취소')),FilledButton(onPressed:()=>Navigator.pop(d,true),child:const Text('차감'))]));
     if(yes!=true||!ctx.mounted)return;setS(()=>working=true);
     try{await db.rpc('roadmap_reward_debit',params:{'p_user':member!['id'],'p_amount':n,'p_reason':reason.text.trim(),'p_token':token});if(ctx.mounted)Navigator.pop(ctx);msg('차감 완료');}catch(e){msg('차감 실패: $e');if(ctx.mounted)setS(()=>working=false);}
    },child:const Text('차감')),
   ])));
  }finally{search.dispose();amount.dispose();reason.dispose();}
 }
 @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('포인트 지급 관리'),actions:[IconButton(onPressed:settings,icon:const Icon(Icons.settings),tooltip:'예산 설정'),IconButton(onPressed:load,icon:const Icon(Icons.refresh))]),body:Column(children:[
  Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:8),child:SizedBox(width:double.infinity,child:FilledButton.tonalIcon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>const NpayExchangeScreen(admin:true))),icon:const Icon(Icons.swap_horiz),label:const Text('네이버페이 자동 전환 · 쿠폰 재고')))),
  ListTile(title:Text(cfg['enabled']==true?'지급 활성화':'지급 중지'),subtitle:Text('레벨별 월 한도 · 전체 월 ${rewardNumber(cfg['monthly_budget'])}P'),trailing:TextButton(onPressed:debit,child:const Text('회원 차감'))),
  SegmentedButton<bool>(segments:[ButtonSegment(value:false,label:Text('지급 대기 (${rows.where((q)=>q['status']=='pending').length})')),const ButtonSegment(value:true,label:Text('처리 완료'))],selected:{showDone},onSelectionChanged:(v)=>setState(()=>showDone=v.first)),
  if(busy)const LinearProgressIndicator(),if(error!=null)Text(error!),
  Expanded(child:ListView(children:[for(final q in rows.where((q)=>(q['status']!='pending')==showDone))ListTile(title:Text('${q['title']}'),subtitle:Text('${q['body']}\n${rewardDate(q['created_at'])}',maxLines:3,overflow:TextOverflow.ellipsis),trailing:Text(q['status']=='paid'?'지급 완료':q['status']=='rejected'?'미지급':q['status']=='approved_no_points'?'활동 인정':'검토'),onTap:()=>detail(q))])),
 ]));
}
