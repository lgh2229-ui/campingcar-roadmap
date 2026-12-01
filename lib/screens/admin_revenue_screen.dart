import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// AdMob revenue dashboard. Revenue is never fabricated or estimated locally.
class AdminRevenueScreen extends StatefulWidget {
  const AdminRevenueScreen({super.key,this.embedded=false});
  final bool embedded;
  @override State<AdminRevenueScreen> createState()=>_AdminRevenueScreenState();
}
class _AdminRevenueScreenState extends State<AdminRevenueScreen> {
  final db=Supabase.instance.client;
  bool loading=false;
  String status='AdMob 계정 인증이 필요합니다.';
  Map<String,dynamic>? report;
  @override void initState(){super.initState();refresh();}
  Future<void> connect() async {
    try {
      final response=await db.functions.invoke('admob-oauth',body:{});
      final data=response.data;
      final link=data is Map?data['url']?.toString():null;
      if(link==null || link.isEmpty)throw Exception(data is Map?data['message']:'인증 URL이 없습니다.');
      if(!await launchUrl(Uri.parse(link),mode:LaunchMode.externalApplication))throw Exception('브라우저를 열 수 없습니다.');
    } catch(e) {
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('AdMob 연결 실패: $e')));
    }
  }
  Future<void> refresh() async {
    if(loading)return;
    setState(()=>loading=true);
    try {
      final response=await db.functions.invoke('admob-revenue').timeout(const Duration(seconds:45));
      if(!mounted)return;
      final data=response.data;
      if(data is Map && data['connected']==true && data['report'] is Map) {
        setState((){report=Map<String,dynamic>.from(data['report']);status='';});
      } else {
        setState((){report=null;status=data is Map?(data['message']??'Google 계정 연결이 필요합니다.').toString():'Google 계정 연결이 필요합니다.';});
      }
    } catch(e) {
      if(mounted)setState((){report=null;status='AdMob 보고서 조회 실패: $e';});
    } finally {if(mounted)setState(()=>loading=false);}
  }
  String _money(dynamic value) {
    if(value is! num)return '—';
    final currency=report?['currency'];
    if(currency==null)return '—';
    return '$currency ${value.toStringAsFixed(currency=="KRW"?2:4)}';
  }
  String _count(dynamic value) => value is num ? value.toInt().toString().replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'),(_)=>','):'—';
  Widget tile(String label,dynamic value)=>Card(child:Padding(padding:const EdgeInsets.all(16),
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(label,style:Theme.of(context).textTheme.labelMedium),
      const SizedBox(height:8),
      Text(value==null?'—':value.toString(),style:Theme.of(context).textTheme.titleLarge),
    ])));
  @override Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(automaticallyImplyLeading:!widget.embedded,title:const Text('광고수익 · AdMob'),actions:[
      IconButton(onPressed:loading?null:refresh,icon:const Icon(Icons.refresh))]),
    body:RefreshIndicator(onRefresh:refresh,child:ListView(padding:const EdgeInsets.all(16),children:[
      const Text('게시자 ID: pub-4393751265116181'),
      const SizedBox(height:12),
      if(loading)const LinearProgressIndicator(),
      if(report==null)Card(child:Padding(padding:const EdgeInsets.all(18),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Icon(Icons.lock_outline,size:28),
          const SizedBox(height:10),
          Text(status,style:Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height:8),
          const Text('Google OAuth 인증이 완료되면 실제 AdMob 보고서 수치만 표시합니다. 현재 수익은 0원이 아니라 미연결 상태입니다.'),
          const SizedBox(height:12),
          FilledButton.icon(onPressed:connect,icon:const Icon(Icons.link),label:const Text('Google AdMob 계정 연결')),
          const Text('브라우저에서 Google 동의를 마친 뒤 앱으로 돌아와 새로고침하세요.'),
        ]))),
      if(report!=null)...[
        Text('보고서 기준 시간대: ${report!['reportingTimeZone']??'AdMob 계정'}'),
        if(report!['updatedAt']!=null)Text('마지막 조회: ${DateTime.tryParse('${report!['updatedAt']}')?.toLocal().toString().split('.').first??'—'}'),
        const SizedBox(height:8),
        tile('오늘 예상 수익',_money(report!['today'])),
        tile('어제 예상 수익',_money(report!['yesterday'])),
        tile('최근 7일 예상 수익',_money(report!['last7Days'])),
        tile('이번 달 예상 수익',_money(report!['thisMonth'])),
        tile('지난달 예상 수익',_money(report!['lastMonth'])),
        tile('이번 달 광고 요청 수',_count(report!['requests'])),
        tile('이번 달 노출 수',_count(report!['impressions'])),
        tile('이번 달 클릭 수',_count(report!['clicks'])),
        tile('이번 달 eCPM',_money(report!['ecpm'])),
      ],
      const SizedBox(height:12),
      const Text('AdMob 예상 수익은 최종 지급액과 다를 수 있습니다.'),
    ])));
}
