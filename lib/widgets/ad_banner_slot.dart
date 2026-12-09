import 'package:flutter/material.dart';

/// Size the outer box, not just the platform ad inside a Center.
class AdBannerSlot extends StatelessWidget {
  const AdBannerSlot({super.key,required this.width,required this.height,
    this.footer=false,this.child});
  final double width,height;
  final bool footer;
  final Widget? child;
  @override
  Widget build(BuildContext context) {
    if(child==null || height<=0 || width<=0) return const SizedBox.shrink();
    final banner = SizedBox(height: height, width: double.infinity,
      child: Center(child: SizedBox(width:width,height:height,child:child)));
    if(!footer)return banner;
    return SafeArea(top:false,child:Padding(
      padding:const EdgeInsets.fromLTRB(8,12,8,8),child:banner));
  }
}
