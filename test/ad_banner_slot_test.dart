import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/widgets/ad_banner_slot.dart';

void main(){
 testWidgets('loaded main ad consumes 50dp, not remaining screen height',(tester)async{
  const bannerKey=ValueKey('ad'),mapKey=ValueKey('map');
  Widget app(bool loaded)=>MaterialApp(home:Scaffold(
    body:SafeArea(child:Column(children:[
      const Expanded(child:IndexedStack(sizing:StackFit.expand,children:[
        ColoredBox(key:mapKey,color:Colors.blue),
        SizedBox.shrink(),
      ])),
      AdBannerSlot(key:bannerKey,width:320,height:50,
        child:loaded?const ColoredBox(color:Colors.green):null),
    ])),
    bottomNavigationBar:const SizedBox(height:80),
  ));
  await tester.pumpWidget(app(false));
  final full= tester.getSize(find.byKey(mapKey)).height;
  expect(tester.getSize(find.byKey(bannerKey)).height,0);
  await tester.pumpWidget(app(true));
  expect(tester.getSize(find.byKey(bannerKey)).height,50);
  expect(tester.getSize(find.byKey(mapKey)).height,full-50);
  await tester.pumpWidget(app(false));
  expect(tester.getSize(find.byKey(mapKey)).height,full);
 });
 testWidgets('detail banner includes only ad height and footer padding',(tester)async{
  const key=ValueKey('footer');
  await tester.pumpWidget(const MaterialApp(home:Scaffold(body:Align(
    alignment:Alignment.bottomCenter,child:AdBannerSlot(key:key,width:320,
      height:60,footer:true,child:ColoredBox(color:Colors.green))))));
  expect(tester.getSize(find.byKey(key)).height,80);
 });
}
