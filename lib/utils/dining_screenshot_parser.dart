List<Map<String,dynamic>> parseDiningRankCandidates(String text) {
  final result=<int,Map<String,dynamic>>{};
  for(final line in text.split('\n')){
    final m=RegExp(r'^\s*(\d{1,2})\s*[.．]\s*(.+)$').firstMatch(line);
    if(m==null)continue;
    final rank=int.parse(m.group(1)!);
    if(rank<1||rank>20)continue;
    final rest=m.group(2)!.trim();
    final score=RegExp(r'\s+(\d{1,3})\s*점').firstMatch(rest);
    final name=(score==null?rest:rest.substring(0,score.start)).trim();
    if(name.length<2||!RegExp(r'[가-힣A-Za-z]').hasMatch(name))continue;
    final points=score==null?null:int.tryParse(score.group(1)!);
    result.putIfAbsent(rank,()=>{'rank':rank,'name':name,if(points!=null&&points<=100)'score':points,'address':'','hours':'','menu':'','phone':''});
  }
  return result.values.toList()..sort((a,b)=>(a['rank'] as int).compareTo(b['rank'] as int));
}
Map<String,String> parseDiningDetailCandidate(String text){
  final lines=text.split('\n').map((x)=>x.trim()).where((x)=>x.isNotEmpty).toList();
  final phone=RegExp(r'\b0\d{1,2}[-\s]\d{3,4}[-\s]\d{4}\b').firstMatch(text)?.group(0)??'';
  final addresses=lines.where((x)=>RegExp(r'^(서울|경기|인천|부산|대구|대전|광주|울산|세종|강원|충북|충남|충청|전북|전남|전라|경북|경남|경상|제주)').hasMatch(x)&&RegExp(r'[로길동읍면리]\s*\d').hasMatch(x));
  final time=RegExp(r'\d{1,2}:\d{2}\s*[-~–—]\s*\d{1,2}:\d{2}');
  final hours=lines.where((x)=>time.hasMatch(x)||x.contains('정기휴무')||x.contains('브레이크타임')||x.contains('라스트오더')).join('\n');
  final menus=lines.where((x)=>RegExp(r'[가-힣].*\d[\d,]*\s*원\s*$').hasMatch(x)).join('\n');
  return {'phone':phone,'address':addresses.isEmpty?'':addresses.first,'hours':hours,'menu':menus,'hours_scope':'표시된 화면 범위만 · 전체 주간 일정 검토 필요'};
}
