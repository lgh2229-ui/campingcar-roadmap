import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../config/app_config.dart';
import 'package:latlong2/latlong.dart';
import '../models/admin_review_task.dart';
import '../models/app_user.dart';
import '../models/place.dart';
import '../repositories/app_data_repository.dart';
import '../repositories/auth_repository.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.user, required this.auth, required this.data, required this.onLogout, this.initialEditPlaceId});
  final AppUser user;
  final AuthRepository auth;
  final AppDataRepository data;
  final Future<void> Function() onLogout;
  final String? initialEditPlaceId;

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  List<Place> pending = [];
  List<AdminReviewTask> tasks = [];
  bool loading = true;
  bool _openedInitialEdit = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      pending = await widget.data.pendingPlaces();
      tasks = await widget.data.adminReviewTasks();
      if (!_openedInitialEdit && widget.initialEditPlaceId != null) {
        final target = pending.where((p) => p.id == widget.initialEditPlaceId).toList();
        _openedInitialEdit = true;
        if (target.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _editPlace(target.first);
          });
        }
      }
    } catch (e) {
      if (mounted) _msg('관리자 데이터를 불러오지 못했습니다: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _msg(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> _editPlace(Place p) async {
    final name = TextEditingController(text: p.name.replaceFirst(RegExp(r'^\[(승인 대기|승인 반려)\]\s*'), ''));
    final address = TextEditingController(text: p.address);
    final latitude = TextEditingController(text: p.latitude.toStringAsFixed(6));
    final longitude = TextEditingController(text: p.longitude.toStringAsFixed(6));
    LatLng markerPosition=LatLng(p.latitude,p.longitude);
    final hours = TextEditingController(text: p.hours);
    final height = TextEditingController(text: p.maxHeightMm == null ? '' : (p.maxHeightMm! / 1000).toStringAsFixed(2));
    final phone = TextEditingController(text: p.phone);
    final note = TextEditingController(text: p.note);
    final services = <String>{'급수', '블랙탱크 비움', '노지/차박', '캠핑장', '공중화장실', '전기차 충전기', '전기', '매매', '수리', '제작', 'A/S', '부품·용품', ...p.services}.toList();
    final selected = p.services.toSet();
    final prices = <String, TextEditingController>{for (final s in services) s: TextEditingController(text: p.prices[s] ?? '')};
    String reservation = p.reservation.isEmpty ? '예약불필요' : p.reservation;
    final keptPhotos = <String>[...p.photoUrls];
    final newPhotos = <XFile>[];

    final save = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) => Scaffold(
      appBar: AppBar(title: const Text('등록 장소 수정')),
      body: SafeArea(bottom: false, child: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: '장소명')),
        TextField(controller: address, decoration: const InputDecoration(labelText: '주소')),
        Row(children: [Expanded(child: TextField(controller: latitude, keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true), decoration: const InputDecoration(labelText: '위도'))),const SizedBox(width:8),Expanded(child:TextField(controller:longitude,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),decoration:const InputDecoration(labelText:'경도')))]),
        const SizedBox(height: 12),
        SizedBox(width: double.infinity, child: FilledButton.icon(
          onPressed: () async {
            FocusScope.of(ctx).unfocus();
            final lat = double.tryParse(latitude.text.trim());
            final lon = double.tryParse(longitude.text.trim());
            final initial = lat != null && lon != null && lat.isFinite && lon.isFinite &&
                lat.abs() <= 90 && lon.abs() <= 180 ? LatLng(lat, lon) : markerPosition;
            final picked = await Navigator.of(ctx).push<_AdminLocationResult>(
              MaterialPageRoute(builder: (_) => _AdminLocationPicker(initial: initial)),
            );
            if (picked == null || !ctx.mounted) return;
            setS(() {
              markerPosition = picked.point;
              latitude.text = picked.point.latitude.toStringAsFixed(6);
              longitude.text = picked.point.longitude.toStringAsFixed(6);
              if (picked.jibun.isNotEmpty) {
                address.text = picked.jibun;
              } else if (initial.latitude.toStringAsFixed(6) != latitude.text ||
                         initial.longitude.toStringAsFixed(6) != longitude.text) {
                // Never keep the old parcel address after a move if lookup failed.
                address.clear();
              }
            });
            if (picked.jibun.isEmpty && ctx.mounted) {
              ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(
                content: Text('지번주소를 자동 확인하지 못했습니다. 주소를 직접 확인해 주세요.'),
              ));
            }
          },
          icon: const Icon(Icons.map_outlined),
          label: const Padding(padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('네이버지도 전체화면에서 위치 수정')),
        )),
        const Padding(padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('지도를 움직여 중앙 조준점을 맞추거나 원하는 지점을 눌러 선택하세요.')),
        ...services.map((s) => Row(children: [
          Checkbox(value: selected.contains(s), onChanged: (v) => setS(() { if (v == true) { selected.add(s); } else { selected.remove(s); } })),
          Expanded(flex: 2, child: Text(s)),
          Expanded(flex: 3, child: TextField(controller: prices[s], enabled: selected.contains(s), decoration: const InputDecoration(hintText: '금액 / 무료'))),
        ])),
        TextField(controller: hours, decoration: const InputDecoration(labelText: '운영시간')),
        DropdownButtonFormField<String>(initialValue: ['예약불필요','예약필수','전화문의'].contains(reservation) ? reservation : '예약불필요', items: ['예약불필요','예약필수','전화문의'].map((e) => DropdownMenuItem(value: e, child: Text(e))).toList(), onChanged: (v) => reservation = v ?? reservation, decoration: const InputDecoration(labelText: '예약 여부')),
        TextField(controller: height, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: '진입 최대 높이', suffixText: 'm')),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: '문의연락처')),
        TextField(controller: note, maxLines: 3, decoration: const InputDecoration(labelText: '이용방법 / 주의사항')),
        const SizedBox(height: 10),
        if (keptPhotos.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: keptPhotos.map((url) => Stack(children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.network(url, width: 92, height: 92, fit: BoxFit.cover)),
          Positioned(right: 0, top: 0, child: IconButton.filled(onPressed: () => setS(() => keptPhotos.remove(url)), icon: const Icon(Icons.close, size: 18), tooltip: '사진 삭제')),
        ])).toList()),
        if (newPhotos.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: newPhotos.map((file) => Stack(children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(File(file.path), width: 92, height: 92, fit: BoxFit.cover)),
          Positioned(right: 0, top: 0, child: IconButton.filled(onPressed: () => setS(() => newPhotos.remove(file)), icon: const Icon(Icons.close, size: 18), tooltip: '추가사진 삭제')),
        ])).toList()),
        OutlinedButton.icon(onPressed: () async { final picked = await ImagePicker().pickMultiImage(imageQuality: 82, limit: 6); setS(() { final room = 6 - keptPhotos.length - newPhotos.length; if (room > 0) newPhotos.addAll(picked.take(room)); }); }, icon: const Icon(Icons.add_photo_alternate_outlined), label: Text('사진 추가 (${keptPhotos.length + newPhotos.length}/6)')),
        const Text('사진은 최대 6장까지 유지·삭제·추가할 수 있습니다.', style: TextStyle(fontSize: 12)),
      ])),
      bottomNavigationBar: SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(children: [
          Expanded(child: OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소'))),
          const SizedBox(width: 12),
          Expanded(child: FilledButton(onPressed: () {
            final lat = double.tryParse(latitude.text.trim());
            final lon = double.tryParse(longitude.text.trim());
            if (name.text.trim().isEmpty || selected.isEmpty || address.text.trim().isEmpty ||
                lat == null || lon == null || !lat.isFinite || !lon.isFinite ||
                lat.abs() > 90 || lon.abs() > 180) {
              ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(content: Text('장소명·주소·시설·좌표를 확인해주세요.')));
              return;
            }
            Navigator.pop(ctx, true);
          }, child: const Text('저장'))),
        ]),
      )),
    ))));
    if (save != true) {
      if (widget.initialEditPlaceId != null && mounted) Navigator.of(context).pop(false);
      return;
    }
    if (name.text.trim().isEmpty || selected.isEmpty || address.text.trim().isEmpty) return _msg('장소명·주소·시설을 확인해주세요.');
    final editLat=double.tryParse(latitude.text.trim()), editLon=double.tryParse(longitude.text.trim());
    if(editLat==null||editLon==null||editLat.abs()>90||editLon.abs()>180)return _msg('위도·경도를 확인해주세요.');
    p.name = name.text.trim();
    p.address = address.text.trim();
    p.latitude=editLat;
    p.longitude=editLon;
    p.services = selected.toList();
    p.prices = {for (final s in selected) s: prices[s]!.text.trim()};
    p.hours = hours.text.trim();
    p.reservation = reservation;
    final meters = double.tryParse(height.text.trim());
    p.maxHeightMm = meters == null ? null : (meters * 1000).round();
    p.phone = phone.text.trim();
    p.note = note.text.trim();
    // An applicant may have no photos; editing must remain possible.
    // The review screen explicitly shows an attachment warning when empty.
    try {
      final uploaded = newPhotos.isEmpty ? <String>[] : await widget.data.uploadPlacePhotos(p.id, newPhotos.map((e) => File(e.path)).toList());
      await widget.data.updatePlace(p);
      for(final url in [...p.photoUrls]) {
        if(!keptPhotos.contains(url))await widget.data.deletePlacePhoto(p.id,url);
      }
      p.photoUrls = [...keptPhotos, ...uploaded];
      _msg('장소 정보를 수정했습니다.');
      if (widget.initialEditPlaceId != null && mounted) {
        Navigator.of(context).pop(true);
      } else {
        await _load();
      }
    } catch (e) {
      _msg('장소 수정에 실패했습니다: $e');
    }
  }

  Future<void> _approve(Place p) async {
    await widget.data.approvePlace(p.id);
    _msg('승인했습니다. 이제 일반 사용자에게 공개됩니다.');
    await _load();
  }

  Future<void> _reject(Place p) async {
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('등록 반려'), content: Text('${p.name}\n이 장소 등록을 반려할까요?'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('취소')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('반려'))]));
    if (ok != true) return;
    await widget.data.rejectPlace(p.id);
    _msg('반려했습니다.');
    await _load();
  }

  Future<void> _completeTask(AdminReviewTask task) async {
    await widget.data.completeAdminReviewTask(task.id);
    _msg('검증리뷰 확인 완료 처리했습니다.');
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('관리자 페이지 · ${widget.user.displayName}'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh)), IconButton(onPressed: widget.onLogout, icon: const Icon(Icons.logout))],
    ),
    body: loading
        ? const Center(child: CircularProgressIndicator())
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Card(child: ListTile(leading: const Icon(Icons.admin_panel_settings), title: const Text('관리자 모드'), subtitle: Text('아이디 ${widget.user.userId} · 닉네임 ${widget.user.displayName}'))),
              const SizedBox(height: 16),
              Text('장소 승인 대기 ${pending.length}건', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (pending.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('승인 대기 장소가 없습니다.'))),
              ...pending.map((p) => Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
                if (p.address.isNotEmpty) Text(p.address),
                Text(p.services.join(' · ')),
                if (p.maxHeightMm != null) Text('진입 최대 높이 ${(p.maxHeightMm! / 1000).toStringAsFixed(2)}m'),
                const SizedBox(height: 8),
                Row(children: [Expanded(child: OutlinedButton.icon(onPressed: () => _editPlace(p), icon: const Icon(Icons.edit), label: const Text('수정'))), const SizedBox(width: 6), Expanded(child: FilledButton.icon(onPressed: () => _approve(p), icon: const Icon(Icons.check), label: const Text('승인'))), const SizedBox(width: 6), Expanded(child: TextButton(onPressed: () => _reject(p), child: const Text('반려')))]),
              ])))),
              const SizedBox(height: 24),
              Text('검증리뷰 확인 사항 ${tasks.length}건', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (tasks.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('확인할 변경/이용불가 리뷰가 없습니다.'))),
              ...tasks.map((t) => Card(child: ListTile(
                leading: const Icon(Icons.report_problem_outlined),
                title: Text(t.reason),
                subtitle: Text('장소 ${t.placeId}\n${t.createdAt.toLocal()}'),
                isThreeLine: true,
                trailing: FilledButton.tonal(onPressed: () => _completeTask(t), child: const Text('확인 완료')),
              ))),
            ]),
          ),
  );
}

// Dedicated route: the native map never competes with a parent scroll view.
class _AdminLocationResult {
  const _AdminLocationResult(this.point, this.jibun);
  final LatLng point;
  final String jibun;
}

class _AdminLocationPicker extends StatefulWidget {
  const _AdminLocationPicker({required this.initial});
  final LatLng initial;
  @override
  State<_AdminLocationPicker> createState() => _AdminLocationPickerState();
}

class _AdminLocationPickerState extends State<_AdminLocationPicker> {
  NaverMapController? _controller;
  late LatLng _point;
  bool _hybrid = false;
  bool _moving = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _point = widget.initial;
  }

  void _cameraIdle() {
    final camera = _controller?.nowCameraPosition;
    if (!mounted || camera == null) return;
    setState(() {
      _point = LatLng(camera.target.latitude, camera.target.longitude);
      _moving = false;
    });
  }

  Future<void> _moveTo(NLatLng point) async {
    final controller = _controller;
    if (controller == null || _saving) return;
    setState(() => _moving = true);
    try {
      await controller.updateCamera(NCameraUpdate.scrollAndZoomTo(
        target: point, zoom: controller.nowCameraPosition.zoom,
      ));
    } catch (_) {
      if (mounted) setState(() => _moving = false);
    }
  }

  Future<void> _zoom(double delta) async {
    final controller = _controller;
    if (controller == null || _saving) return;
    final camera = controller.nowCameraPosition;
    setState(() => _moving = true);
    try {
      await controller.updateCamera(NCameraUpdate.scrollAndZoomTo(
        target: camera.target, zoom: (camera.zoom + delta).clamp(5.0, 20.0).toDouble(),
      ));
    } catch (_) {
      if (mounted) setState(() => _moving = false);
    }
  }

  Future<void> _apply() async {
    final controller = _controller;
    if (controller == null || _moving || _saving || !AppConfig.naverMapEnabled) return;
    final target = controller.nowCameraPosition.target;
    final point = LatLng(target.latitude, target.longitude);
    setState(() => _saving = true);
    var jibun = '';
    try {
      final response = await Supabase.instance.client.functions.invoke(
        'korean-reverse-address',
        body: {'latitude': point.latitude, 'longitude': point.longitude},
      ).timeout(const Duration(seconds: 11));
      if (response.data is Map) {
        jibun = (response.data['jibunAddr'] ?? '').toString().trim();
      }
    } catch (_) {
      // Let the admin enter the correct parcel manually; never fabricate it.
    }
    if (!mounted) return;
    Navigator.pop(context, _AdminLocationResult(point, jibun));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('장소 위치 수정')),
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text('지도를 이동·확대하여 중앙 조준점을 실제 주차 위치에 맞추세요.',
            textAlign: TextAlign.center)),
        Expanded(child: ValueListenableBuilder<bool>(
          valueListenable: AppConfig.naverMapReady,
          builder: (context, ready, child) {
            if (!AppConfig.naverMapEnabled) {
              return const Center(child: Text('네이버지도 연결을 확인해 주세요.'));
            }
            return Stack(fit: StackFit.expand, children: [
              AbsorbPointer(absorbing: _saving, child: NaverMap(
                forceGesture: true,
                options: NaverMapViewOptions(
                  mapType: _hybrid ? NMapType.hybrid : NMapType.basic,
                  initialCameraPosition: NCameraPosition(
                    target: NLatLng(widget.initial.latitude, widget.initial.longitude),
                    zoom: 16,
                  ),
                  rotationGesturesEnable: false,
                  tiltGesturesEnable: false,
                  consumeSymbolTapEvents: false,
                  logoMargin: const EdgeInsets.all(8),
                ),
                onMapReady: (controller) {
                  if (!mounted) return;
                  setState(() => _controller = controller);
                },
                onMapTapped: (_, p) => _moveTo(p),
                onMapLongTapped: (_, p) => _moveTo(p),
                onCameraChange: (_, __) {
                  if (mounted && !_moving && !_saving) setState(() => _moving = true);
                },
                onCameraIdle: _cameraIdle,
              )),
              const IgnorePointer(child: Center(child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(Icons.add, size: 44, color: Colors.white),
                  Icon(Icons.add, size: 34, color: Colors.red),
                  Icon(Icons.circle_outlined, size: 20, color: Colors.red),
                ],
              ))),
              Positioned(top: 10, right: 10, child: FilledButton.tonalIcon(
                onPressed: _saving ? null : () => setState(() => _hybrid = !_hybrid),
                icon: const Icon(Icons.layers_outlined),
                label: Text(_hybrid ? '일반지도' : '위성지도'),
              )),
              Positioned(right: 10, bottom: 36, child: Column(children: [
                FloatingActionButton.small(heroTag: null, onPressed: _saving || _controller == null ? null : () => _zoom(1),
                  tooltip: '확대', child: const Icon(Icons.add)),
                const SizedBox(height: 8),
                FloatingActionButton.small(heroTag: null, onPressed: _saving || _controller == null ? null : () => _zoom(-1),
                  tooltip: '축소', child: const Icon(Icons.remove)),
                const SizedBox(height: 8),
                FloatingActionButton.small(heroTag: null, onPressed: _saving || _controller == null ? null : () => _moveTo(
                  NLatLng(widget.initial.latitude, widget.initial.longitude)),
                  tooltip: '원래 위치로 이동', child: const Icon(Icons.my_location)),
              ])),
            ]);
          },
        )),
        Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('선택 좌표: ${_point.latitude.toStringAsFixed(6)}, ${_point.longitude.toStringAsFixed(6)}',
              textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('취소'))),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: FilledButton.icon(
                onPressed: _controller == null || _moving || _saving || !AppConfig.naverMapEnabled ? null : _apply,
                icon: const Icon(Icons.check),
                label: Text(_saving ? '주소 확인 중' : '이 위치 적용'),
              )),
            ]),
          ],
        )),
      ])),
    );
  }
}
