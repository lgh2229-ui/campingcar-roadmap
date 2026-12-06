import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:campingcar_roadmap/widgets/place_service_fields.dart';

void main() {
  test('shared fields preserve old camping fees and require explicit fee', () {
    final selected = placeServiceSelection(['캠핑장', '공중화장실', '산책']);
    final prices = placeFeeControllers(existing: {'캠핑장': '무료'}, services: ['캠핑장', '공중화장실', '산책']);
    addTearDown(() { for (final c in prices.values) { c.dispose(); } });
    expect(selected.contains('노지/차박'), isTrue);
    expect(selected.contains('캠핑장'), isFalse);
    expect(prices['노지/차박']!.text, '무료');
    expect(validatePlaceServiceFees(selected, prices), contains('공중화장실'));
    prices['공중화장실']!.text = '이용료에 포함';
    expect(validatePlaceServiceFees(selected, prices), isNull);
    expect(selectedPlaceFees(selected, prices), {'노지/차박': '무료', '공중화장실': '이용료에 포함'});
  });

  test('EV is a check-only option attached to overnight sites', () {
    final prices = placeFeeControllers();
    addTearDown(() { for (final c in prices.values) { c.dispose(); } });
    final selected = {'전기차 충전기'};
    expect(validatePlaceServiceFees(selected, prices), isNotNull);
    selected.add('노지/차박');
    prices['노지/차박']!.text = '무료';
    expect(validatePlaceServiceFees(selected, prices), isNull);
    expect(selectedPlaceFees(selected, prices).containsKey('전기차 충전기'), isFalse);
  });
  testWidgets('all editors show only standard fees and activity chips, not legacy facility rows', (tester) async {
    final selected = placeServiceSelection(['노지/차박', '공중화장실', '산책', '전기', '자전거']);
    final prices = placeFeeControllers(existing: {'노지/차박': '무료', '공중화장실': '무료', '전기': '1,000원'},
      services: selected);
    addTearDown(() { for (final c in prices.values) { c.dispose(); } });
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: PlaceServiceFields(selected: selected, prices: prices,
        existingServices: selected.toList(), onChanged: () {}),
    ))));
    expect(find.byType(DropdownButton<String>), findsNWidgets(4));
    expect(find.byType(TextField), findsNothing);
    expect(find.text('전기'), findsNothing);
    expect(find.text('자전거'), findsNothing);
    expect(find.widgetWithText(FilterChip, '산책'), findsOneWidget);
    expect(find.text('산책'), findsOneWidget);
    expect(find.text('무료'), findsNWidgets(2));
    expect(find.text('요금 선택'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
