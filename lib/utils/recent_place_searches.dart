const recentPlaceSearchLimit = 20;

String _key(String value) => value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

List<String> normalizeRecentSearches(Iterable<String> values) {
  final seen = <String>{};
  return values.map((value) => value.trim())
      .where((value) => value.isNotEmpty && seen.add(_key(value)))
      .take(recentPlaceSearchLimit).toList();
}

List<String> addRecentSearch(List<String> values, String query) =>
    normalizeRecentSearches([query, ...values]);

List<String> removeRecentSearch(List<String> values, String query) =>
    values.where((value) => _key(value) != _key(query)).toList();
