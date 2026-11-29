import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import '../utils/tmap_route_link.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/place.dart';
import '../models/recreation_activities.dart';
import '../models/place_review.dart';
import 'place_marker_icons.dart';
import 'linked_place_note.dart';
import 'nearby_diningcode_section.dart';


/// Blue means the service was selected for this place, not that camping is legally permitted.
/// Unknown camping permission uses a caution icon; confirmed bans remain neutral.
bool placeServiceShowsAvailable(Place place, String service) {
  final listed = service == '노지/차박'
      ? place.services.contains('노지/차박') || place.services.contains('캠핑장')
      : service == '전기차 충전기'
          ? place.services.contains('노지/차박') &&
              place.services.contains('전기차 충전기')
          : place.services.contains(service);
  if (!listed) return false;
  final value = (place.prices[service] ??
          (service == '노지/차박' ? place.prices['캠핑장'] : null) ?? '')
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '');

  // Highlight the registered camping checkbox even when overnight admission
  // is unknown; never imply permission when the notes explicitly forbid it.
  if (service == '노지/차박') {
    const blocked = <String>[
      '이용불가', '사용불가', '서비스불가', '제공불가',
      '차박금지', '차박불가', '차박미허용', '차박/취사불가',
      '야영금지', '야영불가', '캠핑금지', '숙박금지',
      '주차불가', '운영중단', '운영종료', '이용금지', '폐쇄', '미운영',
    ];
    return !blocked.any(value.contains);
  }

  const unavailable = <String>[
    '이용불가', '사용불가', '서비스불가', '제공불가',
    '차박금지', '야영금지', '운영중단', '운영종료',
    '이용금지', '폐쇄', '미운영',
    '허용여부미확인', '허용미확인', '차박여부미확인',
    '이용가능여부미확인', '이용여부미확인',
    '사용가능여부미확인', '서비스가능여부미확인',
    '운영여부미확인', '시설유무미확인',
    '이용가능여부확인필요', '허용여부확인필요',
    '차박여부확인필요',
  ];
  return !unavailable.any(value.contains);
}

/// A listed camping location can be blue while the entry/camping permission is unknown.
/// Such locations use an information symbol rather than a confirmed check mark.
bool placeCampingAccessNeedsConfirmation(Place place) {
  if (place.name.contains('노지 후보')) return true;
  final raw = place.prices['노지/차박'] ?? place.prices['캠핑장'] ?? '';
  final value = raw.toLowerCase().replaceAll(RegExp(r'\s+'), '');
  return value.contains('미확인') ||
      value.contains('현장확인') ||
      value.contains('현장안내') ||
      value.contains('확인필요') ||
      value.contains('문의필요');
}

/// Shared detail sheet for regular users and administrators.
class PlaceDetailSheet extends StatefulWidget {
  const PlaceDetailSheet({
    super.key,
    required this.place,
    required this.scrollController,
    required this.reviews,
    required this.initiallySaved,
    required this.isAdministrator,
    required this.onSetSaved,
    required this.onReview,
    required this.onEdit,
    required this.onDelete,
    required this.onOpenAddress,
    required this.onPhotoTap,
    required this.photoBuilder,
    required this.reviewBuilder,
    this.reservationUrl = '',
    this.heightCompatibility,
    this.onActivityTap,
  });

  final Place place;
  final ScrollController scrollController;
  final List<PlaceReview> reviews;
  final bool initiallySaved;
  final bool isAdministrator;
  final Future<bool> Function(bool) onSetSaved;
  final VoidCallback onReview;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onOpenAddress;
  final void Function(int) onPhotoTap;
  final Widget Function(String) photoBuilder;
  final Widget Function(PlaceReview) reviewBuilder;
  final String reservationUrl;
  final Widget? heightCompatibility;
  final Future<void> Function(String)? onActivityTap;

  @override
  State<PlaceDetailSheet> createState() => _PlaceDetailSheetState();
}

class _PlaceDetailSheetState extends State<PlaceDetailSheet> {
  late bool saved = widget.initiallySaved;
  bool saving = false;
  bool showAllActivities = false;
  bool _openingActivity = false;
  String _naverRoadAddress = '';
  String _naverLotAddress = '';
  bool get _hasNumberedAddress {
    final text=widget.place.address;
    if(text.contains('미확인'))return false;
    return RegExp(r'(?:로|길)\s*\d+(?:-\d+)?|(?:동|리|읍|면)\s*(?:산\s*)?\d+(?:-\d+)?').hasMatch(text);
  }
  Future<void> _resolveIncompleteAddress() async {
    if(_hasNumberedAddress)return;
    try {
      final res=await Supabase.instance.client.functions.invoke(
        'korean-reverse-address',
        body:{'latitude':widget.place.latitude,'longitude':widget.place.longitude},
      ).timeout(const Duration(seconds:6));
      if(res.data is! Map || !mounted)return;
      final data=Map<String,dynamic>.from(res.data as Map);
      final road=(data['roadAddr']??'').toString().trim();
      final lot=(data['jibunAddr']??'').toString().trim();
      if(road.isNotEmpty || lot.isNotEmpty){
        setState((){
          _naverRoadAddress=road;
          _naverLotAddress=lot;
        });
      }
    }catch(_){
      // Original supplied address and actual GPS pin are never overwritten.
    }
  }
  final Map<String, int> _nearbyActivityCounts = {};
  int _activityLookupNumber = 0;

  @override
  void initState() {
    super.initState();
    _loadNearbyActivityCounts();
    _resolveIncompleteAddress();
  }

  /// The badge counts cached searches and geographically verified POIs.
  /// Water-play POIs may still require safety and access verification.
  Future<void> _loadNearbyActivityCounts() async {
    final request = ++_activityLookupNumber;
    try {
      // A restricted RPC exposes only result counts. The cached research
      // table is RLS-protected and must not be queried directly by members.
      final rows = await Supabase.instance.client.rpc(
        'get_nearby_activity_counts',
        params: {'p_place_id': widget.place.id},
      );
      final counts = <String, int>{};
      for (final row in rows as List) {
        final activity = (row['activity'] ?? '').toString();
        final count = (row['spot_count'] as num?)?.toInt() ?? 0;
        if (activity.isNotEmpty && count > 0) counts[activity] = count;
      }
      if (!mounted || request != _activityLookupNumber) return;
      setState(() {
        _nearbyActivityCounts
          ..clear()
          ..addAll(counts);
      });
    } catch (_) {
      // The detail UI still works when the network is unavailable.
    }
  }

  void _openNearbyFood() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        // With edge-to-edge Android navigation, the modal can extend behind
        // the translucent gesture / system navigation area. Reserve an actual
        // bottom touch clearance (at least 64 dp) so '내 맛집 추천하기' stays
        // fully visible and clickable above the phone navigation bar.
        final navigationInset = MediaQuery.viewPaddingOf(sheetContext).bottom;
        final bottomClearance = math.max(64.0, navigationInset + 24.0);
        return FractionallySizedBox(
          heightFactor: 0.84,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, bottomClearance),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.restaurant_menu_rounded, size: 22),
                SizedBox(width: 9),
                Text('주변맛집', style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w800,
                )),
              ]),
              const SizedBox(height: 6),
              const Text('반경 1km · 자동 검색 · 점수 확인 매장 우선 · 최대 20곳',
                style: TextStyle(fontSize: 12)),
              const SizedBox(height: 12),
              Expanded(child: NearbyDiningCodeSection(
                key: ValueKey('nearby-food-results-' + widget.place.id),
                place: widget.place,
              )),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _onActivitySelected(String activity) async {
    if (_openingActivity || widget.onActivityTap == null) return;
    _openingActivity = true;
    try {
      await widget.onActivityTap!(activity);
    } finally {
      _openingActivity = false;
      if (mounted) await _loadNearbyActivityCounts();
    }
  }

  // Canonical options currently supported by the map and registration flow.
  static const coreServices = <String>[
    '노지/차박', '공중화장실', '급수', '블랙탱크 비움',
    '전기차 충전기',
  ];
  static const businessServices = <String>[
    '매매', 'A/S', '제작', '부품·용품',
  ];
  static const extraBusinessAliases = <String>[
    '수리', '정비', '장착', '상담',
  ];
  static const serviceTitles = <String, String>{
    '노지/차박': '노지 / 차박 · 캠핑장',
    '공중화장실': '화장실',
    '급수': '청수 / 급수',
    '블랙탱크 비움': '블랙탱크',
    '전기': '전기',
    '전기차 충전기': '전기차 충전기',
    '캠핑장': '캠핑장',
    '부품·용품': '부품 / 용품',
    'A/S': 'A/S · 수리',
    '수리': '수리',
    '정비': '정비',
    '장착': '장착',
    '상담': '상담',
  };
  static const serviceIcons = <String, IconData>{
    '노지/차박': Icons.directions_car_outlined,
    '공중화장실': Icons.wc_outlined,
    '급수': Icons.water_drop_outlined,
    '블랙탱크 비움': Icons.plumbing_outlined,
    '전기': Icons.bolt_outlined,
    '전기차 충전기': Icons.ev_station_outlined,
    '캠핑장': Icons.terrain_outlined,
    'A/S': Icons.build_outlined,
    '매매': Icons.directions_car_filled_outlined,
    '제작': Icons.handyman_outlined,
    '부품·용품': Icons.construction_outlined,
    '수리': Icons.build_outlined,
    '관광지': Icons.place_outlined,
    '산책': Icons.directions_walk_outlined,
    '등산': Icons.terrain_outlined,
    '낚시': Icons.anchor_outlined,
    '해루질': Icons.water_outlined,
    '수상레포츠': Icons.sailing_outlined,
    '지상레포츠': Icons.sports_soccer_outlined,
    '카지노': Icons.casino_outlined,
    '자전거': Icons.directions_bike_outlined,
    '수영': Icons.pool_outlined,
    '서핑': Icons.waves_outlined,
    '카약·SUP': Icons.sailing_outlined,
    '스노클링': Icons.scuba_diving_outlined,
    '스키·눈썰매': Icons.ac_unit_outlined,
    '골프': Icons.golf_course_outlined,
    '온천·스파': Icons.hot_tub_outlined,
    '문화체험': Icons.museum_outlined,
    '시장·쇼핑': Icons.storefront_outlined,
    '주변맛집': Icons.restaurant_menu_rounded,
  };

  Color get muted => Theme.of(context).colorScheme.onSurfaceVariant;
  Color get stroke => Theme.of(context).colorScheme.outlineVariant;

  Widget heading(IconData icon, String name) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Icon(icon, size: 20),
          const SizedBox(width: 9),
          Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget panel(Widget content) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: stroke),
        ),
        child: content,
      );

  bool isConfirmedAvailable(String service) =>
      placeServiceShowsAvailable(widget.place, service);

  Widget serviceCard(String service, {bool business = false, bool activity = false}) {
    final p = widget.place;
    final listed = service == '노지/차박'
        ? p.services.contains('노지/차박') || p.services.contains('캠핑장')
        : service == '전기차 충전기'
            ? p.services.contains('노지/차박') &&
                p.services.contains('전기차 충전기')
            : p.services.contains(service);
    final foundCount = activity ? (_nearbyActivityCounts[service] ?? 0) : 0;
    final active = service == '주변맛집' || isConfirmedAvailable(service) || (activity && foundCount > 0);
    final price = (p.prices[service] ??
        (service == '노지/차박' ? p.prices['캠핑장'] : null) ?? '').trim();
    // The blue card marks a registered service, not guaranteed permission.
    final entryUnverified = service == '노지/차박' &&
        placeCampingAccessNeedsConfirmation(p);
    final uncertain = listed && !active;
    final display = activity && service == '주변맛집'
        ? '반경 1km · 자동 검색'
        : activity && foundCount > 0
        ? '주변 $foundCount곳 확인'
        : !listed
        ? (activity ? '눌러서 주변 확인' : (business || service == '전기차 충전기') ? '정보 없음' : '이용불가')
        : price.isNotEmpty
            ? price
            : activity
                ? '활동 정보 등록'
                : service == '전기차 충전기'
                    ? '충전 가능 · 요금 별도 확인'
                : business
                    ? '서비스 가능'
                    : '요금 확인 필요';

    // Use exactly the same blue treatment for verified facilities and
    // services, irrespective of whether there is a numeric price.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final blueBackground = isDark
        ? const Color(0xFF173451)
        : const Color(0xFFEAF4FF);
    final blueBorder = isDark
        ? const Color(0xFF4D86C1)
        : const Color(0xFFB8D9FF);
    final blueText = isDark
        ? const Color(0xFF9BCBFF)
        : const Color(0xFF205FA1);
    final ink = active ? blueText : muted;
    return InkWell(
      onTap: activity
          ? () => service == '주변맛집'
              ? _openNearbyFood()
              : _onActivitySelected(service)
          : null,
      borderRadius: BorderRadius.circular(14),
      child: Container(
      constraints: BoxConstraints(minHeight: activity ? 73 : 100),
      padding: EdgeInsets.all(activity ? 10 : 14),
      decoration: BoxDecoration(
        color: active ? blueBackground : Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: active ? blueBorder : stroke),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (service == '블랙탱크 비움' || service == '전기차 충전기')
            PlaceMarkerIcons.servicePictogram(service,
              size: activity ? 17 : 19)
          else
            Icon(serviceIcons[service] ?? Icons.miscellaneous_services_outlined,
              color: ink, size: activity ? 17 : 19),
          const SizedBox(width: 7),
          Expanded(child: Text(
            serviceTitles[service] ?? service,
            style: TextStyle(
              fontSize: activity ? 12 : 12.5, color: ink, fontWeight: FontWeight.w600,
            ),
          )),
          if (active)
            Icon(service == '주변맛집' ? Icons.chevron_right_rounded
                : entryUnverified ? Icons.info_outline_rounded
                : Icons.check_circle_rounded, size: 17, color: blueText),
        ]),
        SizedBox(height: activity ? 5 : 11),
        Text(
          display,
          style: TextStyle(
            fontSize: activity ? 12 : 14,
            height: activity ? 1.2 : 1.4,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? blueText : uncertain
                ? Theme.of(context).colorScheme.onSurface
                : muted,
          ),
        ),
      ]),
      ),
    );
  }

  Widget serviceGrid(List<String> services, {bool business = false, bool activity = false}) =>
      LayoutBuilder(builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: services
              .map((service) => SizedBox(
                    width: itemWidth,
                    child: serviceCard(service, business: business, activity: activity),
                  ))
              .toList(),
        );
      });

  Widget infoRow(IconData icon, String title, String detail,
      {VoidCallback? onTap}) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Icon(icon, size: 20, color: muted),
          ),
          const SizedBox(width: 13),
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontSize: 12, color: muted)),
              const SizedBox(height: 4),
              Text(detail,
                  style: const TextStyle(
                      fontSize: 14, height: 1.45, fontWeight: FontWeight.w500)),
            ],
          )),
          if (onTap != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Icon(Icons.chevron_right, size: 18, color: muted),
            ),
        ]),
      ),
    );
  }

  Future<void> openLink(String raw) async {
    final uri = Uri.tryParse(raw.startsWith('http') ? raw : 'https://' + raw);
    if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('예약 페이지를 열 수 없습니다.')),
      );
    }
  }

  Future<void> callPhone(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('전화 앱을 열 수 없습니다.')),
      );
    }
  }

  /// Launch navigation to the user's saved pin, never to a geocoded road name.
  Future<void> openPinnedNavigation(String provider) async {
    final p = widget.place;
    final lat = p.latitude.toStringAsFixed(8);
    final lon = p.longitude.toStringAsFixed(8);
    final label = Uri.encodeComponent(p.name);
    final List<Uri> links;
    switch (provider) {
      case '티맵':
        links = tmapRouteLinks(
          name: p.name.trim().isEmpty ? p.address : p.name,
          latitude: p.latitude,
          longitude: p.longitude,
          android: defaultTargetPlatform == TargetPlatform.android,
        );
      case '카카오맵':
        // Official Kakao Maps URL always sets destination by supplied coords.
        links = [Uri.parse('https://map.kakao.com/link/to/$label,$lat,$lon')];
      case '네이버지도':
        links = [
          Uri.parse('nmap://navigation?dlat=$lat&dlng=$lon&dname=$label&appname=kr.co.campingcarroadmap.app'),
          Uri.parse('nmap://route/car?dlat=$lat&dlng=$lon&dname=$label&appname=kr.co.campingcarroadmap.app'),
        ];
      default:
        return;
    }
    for (final uri in links) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Missing third-party app or unsupported URL scheme.
      }
    }
    // Preserve the user's actual target even if the destination app is absent.
    await Clipboard.setData(ClipboardData(text: '$lat, $lon'));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('$provider를 열 수 없어 지정 좌표를 복사했습니다. 앱 설치 상태를 확인해 주세요.'),
    ));
  }

  /// One compact address action menu instead of four permanent detail buttons.
  /// Navigation continues to use the saved pin coordinates, never a fuzzy
  /// address/geocoding search that might choose a different parking lot.
  void _showAddressActions(String displayAddress, bool hasFullAddress) {
    final place = widget.place;
    final lat = place.latitude.toStringAsFixed(8);
    final lon = place.longitude.toStringAsFixed(8);
    final copyAddress = hasFullAddress && displayAddress.trim().isNotEmpty;
    final copyValue = copyAddress ? displayAddress.trim() : '$lat, $lon';

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        Widget navTile(String app, IconData icon) => ListTile(
          leading: Icon(icon, color: Theme.of(sheetContext).colorScheme.primary),
          title: Text(app),
          subtitle: const Text('저장된 핀 위치로 길찾기'),
          onTap: () {
            Navigator.of(sheetContext).pop();
            openPinnedNavigation(app);
          },
        );
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
            ),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 3, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('주소 복사·길찾기',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text(place.name, style: const TextStyle(fontSize: 14)),
                    Text(copyAddress ? displayAddress : '정확한 지정 위치: $lat, $lon',
                      style: TextStyle(fontSize: 12,
                        color: Theme.of(sheetContext).colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
              ListTile(
                leading: Icon(Icons.copy_outlined,
                  color: Theme.of(sheetContext).colorScheme.primary),
                title: Text(copyAddress ? '주소 복사하기' : '좌표 복사하기'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  await Clipboard.setData(ClipboardData(text: copyValue));
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(copyAddress ? '한국 주소를 복사했습니다.' : '지정된 좌표를 복사했습니다.'),
                  ));
                },
              ),
              if (copyAddress)
                ListTile(
                  leading: Icon(Icons.travel_explore_outlined,
                    color: Theme.of(sheetContext).colorScheme.primary),
                  title: const Text('지번주소로 지도에서 검색'),
                  subtitle: const Text('저장된 좌표가 틀린 경우 주소 자체로 찾습니다'),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final url = Uri.https('map.kakao.com', '/', {'q': copyValue});
                    try {
                      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
                    } catch (_) {
                      // Preserve the address for manual navigation on failure.
                    }
                    await Clipboard.setData(ClipboardData(text: copyValue));
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('지도를 열 수 없어 주소를 복사했습니다.')));
                  },
                ),
              navTile('티맵', Icons.directions_car_outlined),
              navTile('네이버지도', Icons.map_outlined),
              navTile('카카오맵', Icons.near_me_outlined),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> toggleSaved() async {
    if (saving) return;
    setState(() => saving = true);
    final target = !saved;
    final success = await widget.onSetSaved(target);
    if (!mounted) return;
    setState(() {
      if (success) saved = target;
      saving = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.place;
    // A saved numbered Korean address takes priority over reverse-geocoding
    // of a potentially misplaced pin. The pin may be on a river or road.
    final displayAddress = _hasNumberedAddress
        ? p.address.trim()
        : _naverLotAddress.isNotEmpty
            ? _naverLotAddress
            : _naverRoadAddress.isNotEmpty
                ? _naverRoadAddress
                : p.address.trim();
    final detailedAddress = _naverRoadAddress.isNotEmpty ||
        _naverLotAddress.isNotEmpty || _hasNumberedAddress;
    final name = p.name.replaceFirst(
      RegExp(r'^\[(승인 대기|승인 반려)\]\s*'), '',
    );
    final note = p.note
        .split('\n')
        .where((line) => !line.startsWith('[예약링크]'))
        .join('\n')
        .replaceAll(r'\n', '\n')
        .trim();
    // Always render the four main business services, even when not selected.
    // Unknown future services are shown rather than silently dropped.
    final otherServices = p.services.where((service) =>
        !coreServices.contains(service) &&
        !businessServices.contains(service) &&
        !extraBusinessAliases.contains(service) &&
        service != '캠핑장' &&
        !recreationActivities.contains(service) &&
        !mergedOrNonTourismActivities.contains(service)).toList();
    final businessExtras = p.services.where((service) =>
        extraBusinessAliases.contains(service)).toList();
    final facilities = <String>[...coreServices, ...otherServices.where(
      (service) => service == '전기',
    )];
    final businesses = <String>[...businessServices, ...businessExtras];
    // Keep the food tile among the tourism/leisure tiles, even collapsed.
    // It is a nearby query, not a new Place.services registration tag.
    final activities = <String>[
      ...(showAllActivities
          ? recreationActivities
          : recreationActivities.take(8)),
      '주변맛집',
    ];
    final others = otherServices.where((service) =>
        service != '전기').toList();
    final hasOperation = p.hours.isNotEmpty ||
        p.reservation.isNotEmpty || p.phone.isNotEmpty || p.maxHeightMm != null;
    final created = p.createdAt?.toLocal();
    final createdLabel = created == null ? '' :
        created.year.toString() + '.' +
        created.month.toString().padLeft(2, '0') + '.' +
        created.day.toString().padLeft(2, '0');

    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 34),
      children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('장소 상세정보',
              style: TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w600)),
          IconButton(
            tooltip: '닫기',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close, size: 20),
          ),
        ]),
        const SizedBox(height: 2),
        Text(name,
            style: const TextStyle(
                fontSize: 23, height: 1.28, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        if (p.services.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: p.services.take(4).map((service) => Chip(
              backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
              side: BorderSide(color: stroke),
              visualDensity: VisualDensity.compact,
              label: Text(serviceTitles[service] ?? service,
                  style: const TextStyle(fontSize: 12)),
            )).toList(),
          ),
        const SizedBox(height: 12),
        if (displayAddress.isNotEmpty) ...[
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('place-address-action'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => _showAddressActions(displayAddress, detailedAddress),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(Icons.location_on_outlined, size: 20, color: muted),
                  const SizedBox(width: 7),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(detailedAddress ? '한국 주소 · 누르면 복사·길찾기' : '주소 일부만 확인됨 · 누르면 길찾기',
                        style: TextStyle(fontSize: 12, color: muted)),
                      const SizedBox(height: 2),
                      Text(displayAddress, style: const TextStyle(
                        fontSize: 14, height: 1.45, fontWeight: FontWeight.w600)),
                      if (_naverRoadAddress.isNotEmpty && _naverLotAddress.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text('도로명: $_naverRoadAddress',
                            style: TextStyle(fontSize: 12, color: muted)),
                        ),
                    ],
                  )),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right, color: muted),
                ]),
              ),
            ),
          ),
        ],
        // Only sites without a complete Korean address need a prominent pin.
        // Tapping the pin opens the same copy/navigation selector.
        if (!detailedAddress)
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('place-coordinates-action'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => _showAddressActions(displayAddress, false),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  border: Border.all(color: stroke),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  Icon(Icons.my_location, size: 18,
                    color: Theme.of(context).colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('상세주소 미확인 · 지정한 정확한 핀 위치',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                      const SizedBox(height: 2),
                      Text('${p.latitude.toStringAsFixed(7)}, ${p.longitude.toStringAsFixed(7)}',
                        style: TextStyle(color: muted, fontSize: 12)),
                      Text('좌표를 누르면 복사·길찾기를 선택할 수 있습니다',
                        style: TextStyle(color: muted, fontSize: 11)),
                    ],
                  )),
                  Icon(Icons.chevron_right, color: muted),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 9),
        if (p.photoUrls.isNotEmpty) ...[
          const SizedBox(height: 14),
          SizedBox(
            height: 160,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: p.photoUrls.length,
              separatorBuilder: (_, __) => const SizedBox(width: 9),
              itemBuilder: (_, index) => InkWell(
                onTap: () => widget.onPhotoTap(index),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: widget.photoBuilder(p.photoUrls[index]),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        heading(Icons.fact_check_outlined, '이용 가능 시설'),
        serviceGrid(facilities),
        const SizedBox(height: 24),
        heading(Icons.handyman_outlined, '캠핑카 서비스'),
        serviceGrid(businesses, business: true),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 24),
          heading(Icons.grid_view_rounded, '기타 서비스'),
          serviceGrid(others, business: true),
        ],
        const SizedBox(height: 24),
        heading(Icons.schedule_outlined, '운영 정보'),
        panel(Column(
          children: [
            if (!hasOperation)
              Text('운영 정보가 아직 등록되지 않았습니다.',
                  style: TextStyle(color: muted)),
            if (p.hours.isNotEmpty) infoRow(Icons.access_time, '운영시간', p.hours),
            if (p.hours.isNotEmpty && p.reservation.isNotEmpty)
              Divider(color: stroke, height: 16),
            if (p.reservation.isNotEmpty)
              infoRow(Icons.event_available_outlined, '예약 안내', p.reservation),
            if (widget.reservationUrl.isNotEmpty) Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => openLink(widget.reservationUrl),
                icon: const Icon(Icons.open_in_new, size: 17),
                label: const Text('예약 페이지 열기'),
              ),
            ),
            if (p.phone.isNotEmpty) ...[
              if (p.hours.isNotEmpty || p.reservation.isNotEmpty)
                Divider(color: stroke, height: 16),
              infoRow(Icons.phone_outlined, '문의전화', p.phone,
                  onTap: () => callPhone(p.phone)),
            ],
            if (p.maxHeightMm != null) ...[
              if (p.hours.isNotEmpty || p.reservation.isNotEmpty || p.phone.isNotEmpty)
                Divider(color: stroke, height: 16),
              infoRow(Icons.height, '진입 높이 제한',
                  (p.maxHeightMm! / 1000).toStringAsFixed(2) + 'm'),
              if (widget.heightCompatibility != null) widget.heightCompatibility!,
            ],
          ],
        )),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 24),
          heading(Icons.info_outline, '이용 안내 및 주의사항'),
          panel(LinkedPlaceNote(text: note)),
        ],
        const SizedBox(height: 24),
        heading(Icons.explore_outlined, '주변 관광·레저'),
        serviceGrid(activities, activity: true),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => setState(() => showAllActivities = !showAllActivities),
            icon: Icon(showAllActivities ? Icons.expand_less : Icons.expand_more, size: 18),
            label: Text(showAllActivities ? '접기' : '활동 더 보기'),
          ),
        ),
        Text('관광·레저는 반경 3km, 주변맛집은 반경 1km 이내를 확인할 수 있습니다.', style: TextStyle(fontSize: 12, color: muted)),
        Text('현장 이용 가능 여부, 허가, 운영시간 및 요금은 방문 전 확인하세요.',
            style: TextStyle(fontSize: 12, height: 1.4, color: muted)),
         if (!p.isApproved) ...[
          const SizedBox(height: 16),
          panel(Text(
            p.isPending
                ? '관리자가 등록 내용을 확인 중입니다. 승인되면 지도에 공개됩니다.'
                : '등록 상태를 확인해주세요.',
          )),
        ],
        if (p.isApproved) ...[
          const SizedBox(height: 24),
          Row(children: [
            Expanded(child: OutlinedButton.icon(
              onPressed: saving ? null : toggleSaved,
              icon: Icon(saved ? Icons.star : Icons.star_border),
              label: Text(saved ? '저장됨' : '저장하기'),
            )),
            const SizedBox(width: 10),
            Expanded(child: FilledButton.tonalIcon(
              onPressed: widget.onReview,
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: const Text('검증 리뷰'),
            )),
          ]),
          if (widget.isAdministrator) ...[
            const SizedBox(height: 24),
            Row(children: [
              Icon(Icons.admin_panel_settings_outlined, size: 18, color: muted),
              const SizedBox(width: 7),
              Text('관리자 전용',
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: muted)),
            ]),
            const SizedBox(height: 9),
            Row(children: [
              Expanded(child: OutlinedButton.icon(
                onPressed: widget.onEdit,
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('장소 수정'),
              )),
              const SizedBox(width: 10),
              Expanded(child: OutlinedButton.icon(
                onPressed: widget.onDelete,
                style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error),
                icon: const Icon(Icons.delete_outline, size: 17),
                label: const Text('장소 삭제'),
              )),
            ]),
          ],
          const SizedBox(height: 22),
          Divider(color: stroke),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: heading(Icons.reviews_outlined, '검증 리뷰')),
            Text(widget.reviews.length.toString() + '건',
                style: TextStyle(fontSize: 12, color: muted)),
          ]),
          if (widget.reviews.isEmpty) Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(children: [
              Icon(Icons.chat_bubble_outline, color: muted, size: 30),
              const SizedBox(height: 10),
              Text('아직 등록된 검증 리뷰가 없습니다.',
                  style: TextStyle(fontSize: 13, color: muted)),
            ]),
          ),
          ...widget.reviews.map(widget.reviewBuilder),
        ],
        if (p.ownerNickname.trim().isNotEmpty || createdLabel.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            '등록자 ' +
                (p.ownerNickname.trim().isEmpty ? '닉네임 없음' : p.ownerNickname) +
                (createdLabel.isEmpty ? '' : '  ·  ' + createdLabel),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: muted),
          ),
        ],
      ],
    );
  }
}
