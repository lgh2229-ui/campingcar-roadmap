import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/place.dart';
import 'food_recommendation_form.dart';
import 'activity_spot_review_sheet.dart';
import '../utils/nearby_food_naver_link.dart';
import '../utils/food_open_status.dart';

/// Every tap fetches one-kilometre food results automatically. The server
/// caches nearby external places and includes admin-approved member picks.
class NearbyDiningCodeSection extends StatefulWidget {
  const NearbyDiningCodeSection({super.key, required this.place});
  final Place place;

  @override
  State<NearbyDiningCodeSection> createState() => _NearbyDiningCodeSectionState();
}

class _DiningSpot {
  const _DiningSpot({
    required this.rank,
    required this.name,
    required this.category,
    required this.address,
    required this.score,
    required this.distanceM,
    required this.url,
    required this.source,
    required this.comment,
    required this.openingHours,
  });
  final int? rank;
  final String name;
  final String category;
  final String address;
  final int? score;
  final int distanceM;
  final String url;
  final String source;
  final String comment;
  final String? openingHours;

  factory _DiningSpot.fromJson(Map<String, dynamic> row) => _DiningSpot(
    rank: (row['rank'] as num?)?.toInt(),
    name: (row['name'] ?? '').toString(),
    category: (row['category'] ?? '').toString(),
    address: (row['address'] ?? '').toString(),
    score: (row['score'] as num?)?.toInt(),
    distanceM: (row['distance_m'] as num?)?.toInt() ?? 0,
    url: (row['url'] ?? '').toString(),
    source: (row['source'] ?? '').toString(),
    comment: (row['comment'] ?? '').toString(),
    openingHours: (row['opening_hours'] as String?)?.trim(),
  );
}

class _NearbyDiningCodeSectionState extends State<NearbyDiningCodeSection> {
  String? _sourceQuery;
  late Future<List<_DiningSpot>> result = _fetch();
  Timer? _statusRefreshTimer;

  @override
  void initState() {
    super.initState();
    _statusRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _statusRefreshTimer?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant NearbyDiningCodeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.place.id != widget.place.id ||
        oldWidget.place.latitude != widget.place.latitude ||
        oldWidget.place.longitude != widget.place.longitude) {
      result = _fetch();
    }
  }

  Future<List<_DiningSpot>> _fetch() async {
    final response = await Supabase.instance.client.functions.invoke(
      'nearby-food',
      body: {'mode': 'list', 'place_id': widget.place.id},
    );
    final data = response.data;
    if (data is! Map || data['error'] != null || data['spots'] is! List) {
      throw StateError('주변맛집 조회 실패');
    }
    _sourceQuery = data['source_query']?.toString();
    return (data['spots'] as List)
        .whereType<Map>()
        .map((row) => _DiningSpot.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<void> _openSpot(_DiningSpot spot) async {
    // Do not open Kakao/OSM/DiningCode place links: Naver Map cannot reliably
    // resolve their external POI IDs and may display "알 수 없는 장소".
    // Always pass "상호명 + 시·군·구 + 읍·면·동" as a normal search query.
    final appUri = nearbyFoodNaverAppUri(spot.name, spot.address);
    final webUri = nearbyFoodNaverWebUri(spot.name, spot.address);
    try {
      final opened = await launchUrl(
        appUri,
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // Naver Map is not installed or the device cannot handle nmap://.
    }
    try {
      final opened = await launchUrl(
        webUri,
        mode: LaunchMode.externalApplication,
      );
      if (opened) return;
    } catch (_) {
      // Both app and browser unavailable.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('네이버지도 검색을 열 수 없습니다.')),
      );
    }
  }

  Future<void> _openReviews(_DiningSpot spot) async {
    String normalize(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final key = normalize(spot.name) + '|' + normalize(spot.address);
    if (spot.address.trim().isEmpty || key.length > 400) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('매장 주소를 확인할 수 없어 리뷰를 연결할 수 없습니다.')));
      return;
    }
    await showModalBottomSheet<void>(context: context, isScrollControlled: true,
      useSafeArea: true, showDragHandle: true,
      builder: (_) => ActivitySpotReviewSheet(placeId: widget.place.id,
        activity: 'food', spotKey: key, spotName: spot.name));
  }

  Future<void> _openOriginalRank() async {
    final parts = widget.place.address.trim().split(RegExp(r'\s+'));
    final end = parts.indexWhere((part) => RegExp(r'(읍|면|동|리)
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FoodRecommendationForm(place: widget.place),
    );
    if (!mounted) return;
    if (submitted == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('맛집을 추천했습니다. 관리자 승인 후 공개됩니다.')),
      );
      setState(() => result = _fetch());
    }
  }

  Widget _spotTile(_DiningSpot spot) {
    final scheme = Theme.of(context).colorScheme;
    final status = foodOpenState(spot.openingHours, DateTime.now().toUtc());
    final statusText = switch (status) {
      FoodOpenState.open => '영업중',
      FoodOpenState.closed => '영업종료',
      FoodOpenState.unknown => formatFoodOpeningHours(spot.openingHours).isEmpty
          ? '영업시간 정보 없음' : '영업상태 확인 필요',
    };
    final statusForeground = switch (status) {
      FoodOpenState.open => const Color(0xFF187A37),
      FoodOpenState.closed => const Color(0xFFC03236),
      FoodOpenState.unknown => scheme.onSurfaceVariant,
    };
    final statusBackground = switch (status) {
      FoodOpenState.open => const Color(0xFFE5F5EA),
      FoodOpenState.closed => const Color(0xFFFFECEC),
      FoodOpenState.unknown => scheme.surfaceContainerHighest,
    };
    final description = <String>[
      spot.category, spot.distanceM.toString() + 'm',
      if (spot.score != null) '점수 ' + spot.score.toString() + '점',
      if (spot.source == 'community') '회원 추천',
    ].join(' · ');
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: scheme.surfaceContainerLow,
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: spot.rank == null
            ? Icon(Icons.place_outlined, size: 24, color: scheme.onSurfaceVariant)
            : CircleAvatar(
                radius: 17,
                backgroundColor: scheme.primaryContainer,
                child: Text(spot.rank.toString(), style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.bold,
                  color: scheme.onPrimaryContainer,
                )),
              ),
        title: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 7,
          runSpacing: 4,
          children: [
            Text(spot.name, style: const TextStyle(
              fontSize: 14, fontWeight: FontWeight.w700,
            )),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                color: statusBackground,
              ),
              child: Text(statusText, style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: statusForeground,
              )),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                description
                    + (spot.address.isEmpty ? '' : '\n' + spot.address)
                    + (spot.comment.isEmpty ? '' : '\n추천 이유: ' + spot.comment),
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
              NearbyFoodHoursText(openingHours: spot.openingHours),
              TextButton.icon(onPressed: () => _openReviews(spot),
                icon: const Icon(Icons.star_border, size: 18),
                label: const Text('리뷰·사진·별점'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero)),
            ],
          ),
        ),
        trailing: IconButton(tooltip: '네이버지도', icon: const Icon(Icons.open_in_new, size: 18), onPressed: () => _openSpot(spot)),
        onTap: () => _openReviews(spot),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: FutureBuilder<List<_DiningSpot>>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('주변 음식점과 카페를 자동 검색하고 있습니다.'),
                ],
              ));
            }
            if (snapshot.hasError) return Center(child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('주변맛집을 불러오지 못했습니다.'),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => setState(() => result = _fetch()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('다시 불러오기'),
                ),
              ],
            ));
            final rows = snapshot.data ?? const <_DiningSpot>[];
            if (rows.isEmpty) {
              return const Center(child: Text(
                '반경 1.5km 내 확인된 맛집 순위가 없습니다.',
              ));
            }
            final scored = rows.where((item) => item.rank != null).toList()
              ..sort((a,b) => a.rank!.compareTo(b.rank!));
            final other = rows.where((item) => item.rank == null).toList();
            final muted = Theme.of(context).colorScheme.onSurfaceVariant;
            return ListView(
              children: [
                if (scored.length < 20) Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  child: Text('확인된 맛집 ${scored.length}곳 · 미확인 매장은 순위에 포함하지 않습니다.', style: TextStyle(fontSize: 12, color: muted)),
                ),
                if (scored.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 5, 8, 8),
                    child: Text('다이닝코드 원본 검색 순서',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                  ...scored.map(_spotTile),
                ],
                if (other.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 15, 8, 8),
                    child: Text('순위 미확인 매장·회원 추천 (순위 아님)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                        color: muted)),
                  ),
                  ...other.map(_spotTile),
                ],
              ],
            );
          },
        ),
      ),
      const Divider(height: 12),
      TextButton.icon(onPressed: _openOriginalRank, icon: const Icon(Icons.open_in_new, size: 17), label: const Text('다이닝코드 원본 검색 열기')),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: _recommend,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('내 맛집 추천하기'),
          ),
        ),
      ),
    ],
  );
}

/// Displays the published schedule itself, independently of the current
/// open/closed badge. A closed restaurant must still show its hours.
class NearbyFoodHoursText extends StatelessWidget {
  const NearbyFoodHoursText({super.key, required this.openingHours});
  final String? openingHours;

  @override
  Widget build(BuildContext context) {
    final hours = formatFoodOpeningHours(openingHours);
    if (hours.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('영업시간: $hours',
              style: const TextStyle(fontSize: 12, height: 1.4,
                  fontWeight: FontWeight.w700)),
          Text('등록 영업시간 기준 · 변동 가능',
              style: TextStyle(fontSize: 10.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
).hasMatch(part));
    final fallback = (end >= 0 ? parts.take(end + 1) : parts.take(3)).join(' ');
    final query = (_sourceQuery?.trim().isNotEmpty ?? false) ? _sourceQuery! : fallback;
    final uri = Uri.https('www.diningcode.com', '/list.dc', {'query': query});
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('다이닝코드 검색을 열 수 없습니다.')));
  }

  Future<void> _recommend() async {
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => FoodRecommendationForm(place: widget.place),
    );
    if (!mounted) return;
    if (submitted == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('맛집을 추천했습니다. 관리자 승인 후 공개됩니다.')),
      );
      setState(() => result = _fetch());
    }
  }

  Widget _spotTile(_DiningSpot spot) {
    final scheme = Theme.of(context).colorScheme;
    final status = foodOpenState(spot.openingHours, DateTime.now().toUtc());
    final statusText = switch (status) {
      FoodOpenState.open => '영업중',
      FoodOpenState.closed => '영업종료',
      FoodOpenState.unknown => formatFoodOpeningHours(spot.openingHours).isEmpty
          ? '영업시간 정보 없음' : '영업상태 확인 필요',
    };
    final statusForeground = switch (status) {
      FoodOpenState.open => const Color(0xFF187A37),
      FoodOpenState.closed => const Color(0xFFC03236),
      FoodOpenState.unknown => scheme.onSurfaceVariant,
    };
    final statusBackground = switch (status) {
      FoodOpenState.open => const Color(0xFFE5F5EA),
      FoodOpenState.closed => const Color(0xFFFFECEC),
      FoodOpenState.unknown => scheme.surfaceContainerHighest,
    };
    final description = <String>[
      spot.category, spot.distanceM.toString() + 'm',
      if (spot.score != null) '점수 ' + spot.score.toString() + '점',
      if (spot.source == 'community') '회원 추천',
    ].join(' · ');
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: scheme.surfaceContainerLow,
      child: ListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: spot.rank == null
            ? Icon(Icons.place_outlined, size: 24, color: scheme.onSurfaceVariant)
            : CircleAvatar(
                radius: 17,
                backgroundColor: scheme.primaryContainer,
                child: Text(spot.rank.toString(), style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.bold,
                  color: scheme.onPrimaryContainer,
                )),
              ),
        title: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 7,
          runSpacing: 4,
          children: [
            Text(spot.name, style: const TextStyle(
              fontSize: 14, fontWeight: FontWeight.w700,
            )),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                color: statusBackground,
              ),
              child: Text(statusText, style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: statusForeground,
              )),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                description
                    + (spot.address.isEmpty ? '' : '\n' + spot.address)
                    + (spot.comment.isEmpty ? '' : '\n추천 이유: ' + spot.comment),
                style: const TextStyle(fontSize: 12, height: 1.4),
              ),
              NearbyFoodHoursText(openingHours: spot.openingHours),
              TextButton.icon(onPressed: () => _openReviews(spot),
                icon: const Icon(Icons.star_border, size: 18),
                label: const Text('리뷰·사진·별점'),
                style: TextButton.styleFrom(padding: EdgeInsets.zero)),
            ],
          ),
        ),
        trailing: IconButton(tooltip: '네이버지도', icon: const Icon(Icons.open_in_new, size: 18), onPressed: () => _openSpot(spot)),
        onTap: () => _openReviews(spot),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: FutureBuilder<List<_DiningSpot>>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('주변 음식점과 카페를 자동 검색하고 있습니다.'),
                ],
              ));
            }
            if (snapshot.hasError) return Center(child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('주변맛집을 불러오지 못했습니다.'),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: () => setState(() => result = _fetch()),
                  icon: const Icon(Icons.refresh),
                  label: const Text('다시 불러오기'),
                ),
              ],
            ));
            final rows = snapshot.data ?? const <_DiningSpot>[];
            if (rows.isEmpty) {
              return const Center(child: Text(
                '반경 1.5km 내 확인된 맛집 순위가 없습니다.',
              ));
            }
            final scored = rows.where((item) => item.score != null).toList();
            final other = rows.where((item) => item.score == null && item.source == 'community').toList();
            final muted = Theme.of(context).colorScheme.onSurfaceVariant;
            return ListView(
              children: [
                if (scored.length < 20) Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                  child: Text('확인된 맛집 ${scored.length}곳 · 미확인 매장은 순위에 포함하지 않습니다.', style: TextStyle(fontSize: 12, color: muted)),
                ),
                if (scored.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(8, 5, 8, 8),
                    child: Text('다이닝코드 원본 검색 순서',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                  ...scored.map(_spotTile),
                ],
                if (other.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 15, 8, 8),
                    child: Text('순위 미확인 매장·회원 추천 (순위 아님)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                        color: muted)),
                  ),
                  ...other.map(_spotTile),
                ],
              ],
            );
          },
        ),
      ),
      const Divider(height: 12),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.tonalIcon(
            onPressed: _recommend,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('내 맛집 추천하기'),
          ),
        ),
      ),
    ],
  );
}

/// Displays the published schedule itself, independently of the current
/// open/closed badge. A closed restaurant must still show its hours.
class NearbyFoodHoursText extends StatelessWidget {
  const NearbyFoodHoursText({super.key, required this.openingHours});
  final String? openingHours;

  @override
  Widget build(BuildContext context) {
    final hours = formatFoodOpeningHours(openingHours);
    if (hours.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('영업시간: $hours',
              style: const TextStyle(fontSize: 12, height: 1.4,
                  fontWeight: FontWeight.w700)),
          Text('등록 영업시간 기준 · 변동 가능',
              style: TextStyle(fontSize: 10.5,
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
