import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
            Expanded(child: Text('Lv.$level ${row['level_name'] ?? ''}',style: const TextStyle(fontSize: 17,fontWeight: FontWeight.bold))),
            IconButton(onPressed: () => setState(() => _data = _fetch()),tooltip: '활동 새로고침',icon: const Icon(Icons.refresh)),
          ]),
          const SizedBox(height: 8),
          Text('승인 장소·업체 $places건  ·  승인 사진 리뷰 $photoReviews건'),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: next == null ? 1 : ((score-minXp)/(next-minXp)).clamp(0.0,1.0).toDouble()),
          const SizedBox(height: 6),
          Text(next == null ? '최고 레벨' : '다음 레벨까지 ${next-score} 활동점수'),
          Text('누적 활동점수 $score XP · 월 적립 한도 ${n('monthly_cap')}P'),
          const SizedBox(height: 10),
          Text('장소 승인 10 XP · 사진 리뷰 승인 1 XP. 포인트와 별도 산정됩니다.',
            style: TextStyle(fontSize: 11,color: scheme.onSurfaceVariant)),
        ]);
      }),
    ));
  }
}
