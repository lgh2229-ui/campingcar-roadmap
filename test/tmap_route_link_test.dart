import 'package:flutter_test/flutter_test.dart';
import 'package:campingcar_roadmap/utils/tmap_route_link.dart';

void main() {
  test('Android sends recognized goal parameters and saved pin', () {
    final links = tmapRouteLinks(name: '예당호 A&B #1', latitude: 36.6, longitude: 126.8, android: true);
    expect(links, hasLength(1));
    final uri = links.single;
    expect(uri.scheme, 'tmap');
    expect(uri.host, 'route');
    expect(uri.queryParameters['goalname'], '예당호 A&B #1');
    expect(uri.queryParameters['goalx'], '126.80000000');
    expect(uri.queryParameters['goaly'], '36.60000000');
    expect(uri.queryParameters['carType'], '1');
    expect(uri.queryParameters.containsKey('rGoX'), isFalse);
  });
  test('iOS preserves prior route and fallback; blank name gets a label', () {
    final links = tmapRouteLinks(name: '', latitude: 37, longitude: 127, android: false);
    expect(links.first.queryParameters['rGoName'], '지정 위치');
    expect(links.last.queryParameters['goalname'], '지정 위치');
  });
}
