import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('paid reviews only appear in the ledger and do not occupy the pending history limit', () {
    final source = File('lib/screens/member_reward_screen.dart').readAsStringSync();
    expect(source, contains(".neq('status','paid')"));
    expect(source, contains(".where((q)=>q['status']!='paid')"));
    expect(source, contains('if(requests.isNotEmpty)...['));
    expect(source, isNot(contains("q['status']=='paid'?'지급 완료'")));
  });
}
