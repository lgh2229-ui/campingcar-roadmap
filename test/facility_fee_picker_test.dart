import 'package:flutter_test/flutter_test.dart';
import '../lib/widgets/facility_fee_picker.dart';
void main(){
 test('camping rates round-trip in selected categories',(){
   final values={'평일':12000,'주말':25000,'성수기':40000,'준성수기':30000};
   final stored=encodeCampingFees(values);
   expect(stored,contains('유료'));
   expect(stored,contains('평일 12,000원'));
   expect(parseCampingFees(stored),values);
   expect(parseCampingFees('무료'),isEmpty);
   expect(parseCampingFees('20,000원'),isEmpty);
 });
 test('positive numeric amounts only',(){
   expect(feeAmount('12,000원'),12000);
   for(final v in ['','무료','0','-3','1.5','문의']){expect(feeAmount(v),isNull);}
 });
}
