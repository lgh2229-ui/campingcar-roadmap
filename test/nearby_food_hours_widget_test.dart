import 'package:campingcar_roadmap/widgets/nearby_diningcode_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('published hours are visible in restaurant row', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body:
      NearbyFoodHoursText(openingHours: 'Mo-Su 08:00-21:00'))));
    expect(find.text('영업시간: 매일 08:00 ~ 21:00'), findsOneWidget);
    expect(find.text('등록 영업시간 기준 · 변동 가능'), findsOneWidget);
  });
  testWidgets('missing hours do not fabricate a schedule', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body:
      NearbyFoodHoursText(openingHours: null))));
    expect(find.textContaining('영업시간:'), findsNothing);
  });
}
