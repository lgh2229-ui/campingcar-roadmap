import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../utils/reward_level_order.dart';

/// Preview of contribution levels; no redeemable points are issued here.
class MemberActivityCard extends StatefulWidget {
  const MemberActivityCard({super.key, required this.active});
  final bool active;
  @override State<MemberActivityCard> createState() => _MemberActivityCardState();
}
class _MemberActivityCardState extends State<MemberActivityCard> {
  Future<Map<String,dynamic>>? _data;
  @override void initState() { super.initState(); if (widget.active) _data = _fetch(); }
  @override void didUpdateWidget(covariant MemberActivityCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _data = _fetch();
  }
  Future<Map<String,dynamic>> _fetch() async {
    final result = await Supabase.instance.client.rpc('roadmap_member_level').timeout(const Duration(seconds: 15));
    final rows = result as List;
    return rows.isEmpty ? <String,dynamic>{} : Map<String,dynamic>.from(rows.first as Map);
  }
  String _number(num value) => value.toInt().toString().replaceAllMapped(
    RegExp(r'(?<=\d)(?=(\d{3})+$)'), (_) => ',');
  Future<List<Map<String,dynamic>>> _conditions() async {
    final rows = await Supabase.instance.client.from('roadmap_reward_levels')
      .select('level_no,level_name,min_xp,monthly_cap').order('level_no',ascending:true)
      .timeout(const Duration(seconds: 15));
    return orderedRewardLevels(rows);
  }
  Future<void> _showHelp(Map<String,dynamic> member) async {
    final conditions = _conditions();
    await showModalBottomSheet<void>(context: context, isScrollControlled: true,
      useSafeArea: true, showDragHandle: true,
      builder: (ctx) => SafeArea(child: SizedBox(height: MediaQuery.sizeOf(ctx).height*.77,
        child: FutureBuilder<List<Map<String,dynamic>>>(future: conditions,builder: (ctx,snap) {
          final scheme = Theme.of(ctx).colorScheme;
          final xp = (member['xp'] as num?) ?? 0;
          final next = member['next_xp'] as num?;
          return ListView(padding: const EdgeInsets.fromLTRB(20,0,20,28),children:[
            Row(children:[Expanded(child:Text('회원 레벨 안내',style:Theme.of(ctx).textTheme.titleLarge)),IconButton(tooltip:'닫기',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close))]),
            Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('현재 Lv.${member['level_no']} ${member['level_name']}',style:const TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
              const SizedBox(height:8),Text('현재 활동점수 ${_number(xp)} XP'),
              Text(next==null?'최고 레벨입니다':'다음 레벨까지 ${_number(next-xp)} XP 남음'),
            ]))),
            const SizedBox(height:16),
            Text('활동점수 획득 조건',style:Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height:8),
            const Text('장소·업체 관리자 승인 1건: 10 XP\n사진 리뷰 관리자 인정 1건: 1 XP\n미승인·반려·중복: 0 XP'),
            const SizedBox(height:16),
            Text('레벨별 승급 조건 및 월 적립 한도',style:Theme.of(ctx).textTheme.titleMedium),
            if(snap.connectionState!=ConnectionState.done)const LinearProgressIndicator()
            else if(snap.hasError)const Text('레벨 설정 조회 실패. 창을 닫고 다시 열어주세요.')
            else for(final l in snap.data??<Map<String,dynamic>>[]) 
              Card(color:l['level_no']==member['level_no']?scheme.primaryContainer:null,
                child:ListTile(title:Text('Lv.${l['level_no']} ${l['level_name']}'),
                  subtitle:Text('${_number(l['min_xp'] as num)} XP 이상'),
                  trailing:Text('월 ${_number(l['monthly_cap'] as num)}P',style:const TextStyle(fontWeight:FontWeight.bold)))),
            const SizedBox(height:12),
            const Text('활동점수는 포인트 잔액과 별도로 관리합니다. 월 적립 한도에 도달해도 관리자가 활동을 인정하면 활동점수는 계속 누적됩니다. 실제 포인트는 관리자 지급 후 반영됩니다.'),
          ]);
        }))));
  }
  @override Widget build(BuildContext context) {
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: FutureBuilder<Map<String,dynamic>>(future: _data, builder: (context, snap) {
        if (_data == null) return Row(children: [
          const Expanded(child: Text('회원 활동 조회')),
          TextButton(onPressed: () => setState(() => _data = _fetch()),child: const Text('조회')),
        ]);
        if (snap.connectionState != ConnectionState.done && !snap.hasData) return const Text('회원 활동을 불러오는 중…');
        if (snap.hasError) return Row(children: [
          const Expanded(child: Text('회원 활동을 불러오지 못했습니다.')),
          TextButton(onPressed: () => setState(() => _data = _fetch()),child: const Text('다시 시도')),
        ]);
        final row = snap.data ?? {};
        int n(String k) => (row[k] as num?)?.toInt() ?? 0;
        final places = n('approved_places');
        final photoReviews = n('approved_reviews');
        final score = n('xp');
        final level = n('level_no');
        final minXp = n('min_xp');
        final next = (row['next_xp'] as num?)?.toInt();
        final scheme = Theme.of(context).colorScheme;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.workspace_premium_outlined, size: 32, color: scheme.primary),
            const SizedBox(width: 10),
            Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center,spacing:4,children:[
              Text('Lv.$level ${row['level_name'] ?? ''}',style: const TextStyle(fontSize: 17,fontWeight: FontWeight.bold)),
              IconButton(tooltip:'레벨 충족조건 안내',onPressed:()=>_showHelp(row),icon:Icon(Icons.help_outline,size:20,color:scheme.primary),visualDensity:VisualDensity.compact,padding:EdgeInsets.zero,constraints:const BoxConstraints(minWidth:32,minHeight:36)),
            ])),
            IconButton(onPressed: () => setState(() => _data = _fetch()),tooltip: '활동 새로고침',icon: const Icon(Icons.refresh)),
          ]),
          const SizedBox(height: 8),
          Text('승인 장소·업체 $places건  ·  승인 사진 리뷰 $photoReviews건'),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: next == null ? 1 : ((score-minXp)/(next-minXp)).clamp(0.0,1.0).toDouble()),
          const SizedBox(height: 6),
          Text('현재 활동점수 ${_number(score)} XP'),
          Text(next == null ? '최고 레벨' : '다음 레벨까지 ${_number(next-score)} XP 남음'),
          Text('월 적립 한도 ${_number(n('monthly_cap'))}P'),
          const SizedBox(height: 10),
          Text('장소 승인 10 XP · 사진 리뷰 승인 1 XP. 포인트와 별도 산정됩니다.',
            style: TextStyle(fontSize: 11,color: scheme.onSurfaceVariant)),
        ]);
      }),
    ));
  }
}
