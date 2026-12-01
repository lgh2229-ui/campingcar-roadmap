import 'package:flutter_test/flutter_test.dart';
import '../lib/utils/npay_exchange_amounts.dart';
void main(){
 test('only fixed voucher amounts with sufficient balance can be selected',(){
  expect(npayExchangeAmounts,[2000,5000,10000]);
  expect(canExchangeNpay(2000,2000),isTrue);
  expect(canExchangeNpay(5000,4999),isFalse);
  expect(canExchangeNpay(5000,5000),isTrue);
  expect(canExchangeNpay(10000,10000),isTrue);
  for(final amount in [0,1000,4000,6000,15000,-2000]){
   expect(canExchangeNpay(amount,20000),isFalse);
  }
 });
}
