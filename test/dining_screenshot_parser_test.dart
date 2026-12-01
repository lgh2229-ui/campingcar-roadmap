import 'package:flutter_test/flutter_test.dart';
import '../lib/utils/dining_screenshot_parser.dart';
void main(){
  test('keep displayed rank, never fill gaps or sort by score',(){
    final rows=parseDiningRankCandidates('내주변 1.5km 맛집 (968곳)\n1. 새말해장국 오산 82점 · 4.4 (36건)\n3. 다른식당 91점\n21. 제외 90점');
    expect(rows.map((x)=>x['rank']),[1,3]);
    expect(rows.first['name'],'새말해장국 오산');
    expect(rows.first['score'],82);
  });
  test('today hours not converted to daily schedule',(){
    final r=parseDiningDetailCandidate('새말해장국\n031-373-5929\n경기도 오산시 현충로 95\n영업 중 · 오늘 (수)\n영업시간:06:00-22:00');
    expect(r['phone'],'031-373-5929');
    expect(r['address'],'경기도 오산시 현충로 95');
    expect(r['hours'],'영업시간:06:00-22:00');
    expect(r['hours_scope'],contains('전체 주간 일정'));
  });
}
