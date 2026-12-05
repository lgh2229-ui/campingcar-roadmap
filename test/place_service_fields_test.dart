import 'package:flutter_test/flutter_test.dart';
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
}
