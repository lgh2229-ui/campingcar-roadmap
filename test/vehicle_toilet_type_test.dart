import 'package:flutter_test/flutter_test.dart';
import '../lib/utils/vehicle_toilet_type.dart';
void main(){
 test('waterless toilet is selectable, displays correctly and does not require tank capacity',(){
  expect(vehicleToiletTypes,['none','cassette','black','waterless']);
  expect(vehicleToiletLabels['waterless'],'무수변기');
  expect(normalizeVehicleToiletType('waterless'),'waterless');
  expect(vehicleToiletHasCapacity('waterless'),isFalse);
  expect(vehicleToiletHasCapacity('cassette'),isTrue);
  expect(vehicleToiletHasCapacity('black'),isTrue);
  expect(vehicleToiletHasCapacity('none'),isFalse);
 });
}
