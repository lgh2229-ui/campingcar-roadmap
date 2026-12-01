import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main(){
 test('logout confirmation gates user initiated logout',(){
  final s=File('lib/screens/home_screen.dart').readAsStringSync();
  expect(s,contains('onPressed: _confirmLogout'));
  expect(s,contains('if (yes == true && mounted) await widget.onLogout();'));
  expect(s,contains("Text('아니요')"));
  expect(s,contains("Text('예')"));
 });
 test('exchange uses inventory and no manual issuance endpoint',(){
  final s=File('lib/screens/npay_exchange_screen.dart').readAsStringSync();
  expect(s,contains('roadmap_npay_stock_status'));
  expect(s,contains('roadmap_npay_stock_add'));
  expect(s,isNot(contains('roadmap_exchange_decide')));
  expect(s,contains('(stock[amount]??0)>0'));
 });
}
