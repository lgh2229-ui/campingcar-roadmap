import 'package:flutter_test/flutter_test.dart';
import '../lib/utils/reward_level_order.dart';
void main() {
  test('descending server result is sorted by actual level number', () {
    final names=['새내기 캠퍼','초보 탐험가','베테랑 캠퍼','전국 탐험가','캠핑 마스터','로드맵 명예회원'];
    final xp=[0,100,300,700,1500,3000];
    final caps=[1000,1500,2000,2500,3000,5000];
    final rows=List.generate(6,(i)=>{'level_no':i+1,'level_name':names[i],'min_xp':xp[i],'monthly_cap':caps[i]});
    final sorted=orderedRewardLevels(rows.reversed);
    expect(sorted.map((r)=>r['level_no']),[1,2,3,4,5,6]);
    expect(sorted.map((r)=>r['level_name']),names);
    expect(sorted.map((r)=>r['min_xp']),xp);
    expect(sorted.map((r)=>r['monthly_cap']),caps);
  });
  test('reject missing or duplicate level keys', () {
    expect(()=>orderedRewardLevels([{'level_no':1}]),throwsStateError);
    expect(()=>orderedRewardLevels(List.generate(6,(_)=>{'level_no':1})),throwsStateError);
  });
}
