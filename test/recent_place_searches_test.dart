import 'package:flutter_test/flutter_test.dart';
import 'package:campingcar_roadmap/utils/recent_place_searches.dart';

void main() {
  test('latest queries first, blanks omitted and duplicate moved to top', () {
    final first = addRecentSearch(['예당호', '청포대'], ' 청포대 ');
    expect(first, ['청포대', '예당호']);
    expect(addRecentSearch(first, '  '), first);
    expect(addRecentSearch(['Naver Map'], 'naver  map'), ['naver  map']);
  });
  test('history limited to twenty, supports individual deletion', () {
    final values = normalizeRecentSearches(List.generate(25, (i) => '장소 $i'));
    expect(values.length, 20);
    expect(values.last, '장소 19');
    expect(removeRecentSearch(values, '장소 0').first, '장소 1');
    expect(removeRecentSearch(values, '장소 0').length, 19);
  });
}
