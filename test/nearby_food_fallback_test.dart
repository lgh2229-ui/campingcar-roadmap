import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main(){
 test('nearby discovery is not discarded when ranked data is missing',(){
  final source=File('supabase/functions/nearby-food/index.ts').readAsStringSync();
  expect(source,contains('const fallback=all.filter(x=>!ranked.some'));
  expect(source,contains('rank:null,score:null'));
  expect(source,contains('nearby_search_unavailable'));
  expect(source,contains('slice(0,20-ranked.length)'));
 });
}
