/// Always normalize level records by their actual database key, never response order.
/// Reject incomplete or duplicate configurations before an administrator can save them.
List<Map<String,dynamic>> orderedRewardLevels(Iterable<dynamic> rows) {
  final result = rows.map((row) => Map<String,dynamic>.from(row as Map)).toList();
  int key(Map<String,dynamic> row) => int.tryParse('${row['level_no']}') ?? -1;
  result.sort((a,b) => key(a).compareTo(key(b)));
  if(result.length != 6 || List.generate(6,(i)=>key(result[i])==i+1).contains(false)) {
    throw StateError('레벨 설정 데이터가 올바르지 않습니다.');
  }
  return result;
}
