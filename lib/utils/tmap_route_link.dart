/// TMAP Android recognizes goal* fields in raw route URLs.
/// Opening an app does not prove that its destination was interpreted.
List<Uri> tmapRouteLinks({
  required String name,
  required double latitude,
  required double longitude,
  required bool android,
}) {
  final label = Uri.encodeComponent(name.trim().isEmpty ? '지정 위치' : name.trim());
  final lat = latitude.toStringAsFixed(8);
  final lon = longitude.toStringAsFixed(8);
  final goal = Uri.parse('tmap://route?goalname=$label&goalx=$lon&goaly=$lat&carType=1');
  if (android) return [goal];
  // Preserve the previous iOS route behavior, with goal* as a launch fallback.
  return [Uri.parse('tmap://route?rGoName=$label&rGoX=$lon&rGoY=$lat'), goal];
}
