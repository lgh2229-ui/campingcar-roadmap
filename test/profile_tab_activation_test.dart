import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('profile activity and balance use actual final tab, not fixed index', () {
    final source = File('lib/screens/home_screen.dart').readAsStringSync();
    expect(source, contains('pages.add(_profilePage(active: tab == pages.length));'));
    expect(source, contains('MemberActivityCard(active: active)'));
    expect(source, contains('MemberRewardCard(active: active)'));
    expect(source, isNot(contains('MemberActivityCard(active: tab == 3)')));
    expect(source, isNot(contains('MemberRewardCard(active: tab == 3)')));
    expect(RegExp(r"label: '중고마켓'").allMatches(source).length, 1);
  });
}
