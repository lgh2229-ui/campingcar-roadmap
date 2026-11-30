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
    final result = await Supabase.instance.client.rpc('roadmap_my_activity_counts').timeout(const Duration(seconds: 15));
    final rows = result as List;
    return rows.isEmpty ? <String,dynamic>{} : Map<String,dynamic>.from(rows.first as Map);
  }
  @override Widget build(BuildContext context) {
    const names = ['새내기 캠퍼','초보 탐험가','베테랑 캠퍼','전국 탐험가','캠핑 마스터','로드맵 명예회원'];
    const thresholds = [0,100,300,700,1500,3000];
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
        final photoReviews = n('photo_place_reviews') + n('photo_spot_reviews');
        final score = places * 10 + photoReviews;
        int level = 0;
        for (var i=1;i<thresholds.length;i++) { if (score >= thresholds[i]) level=i; }
        final next = level+1 < thresholds.length ? thresholds[level+1] : null;
        final scheme = Theme.of(context).colorScheme;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.workspace_premium_outlined, size: 32, color: scheme.primary),
            const SizedBox(width: 10),
            Expanded(child: Text('Lv.${level+1} ${names[level]}',style: const TextStyle(fontSize: 17,fontWeight: FontWeight.bold))),
            IconButton(onPressed: () => setState(() => _data = _fetch()),tooltip: '활동 새로고침',icon: const Icon(Icons.refresh)),
          ]),
          const SizedBox(height: 8),
          Text('승인 장소·업체 $places건  ·  사진 리뷰 $photoReviews건'),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: next == null ? 1 : ((score-thresholds[level])/(next-thresholds[level])).clamp(0.0,1.0).toDouble()),
          const SizedBox(height: 6),
          Text(next == null ? '최고 레벨' : '다음 레벨까지 ${next-score} 활동점수'),
          const SizedBox(height: 10),
          Text('활동 레벨은 포인트 잔액과 별도로 산정됩니다.',
            style: TextStyle(fontSize: 11,color: scheme.onSurfaceVariant)),
        ]);
      }),
    ));
  }
}
