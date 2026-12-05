import 'package:flutter/material.dart';
import '../models/recreation_activities.dart';
import 'facility_fee_picker.dart';
import 'recreation_picker.dart';

const placePaidServices = ['블랙탱크 비움', '급수', '노지/차박', '공중화장실'];
const placeCheckOnlyServices = ['제작', '매매', '수리', 'A/S', '부품·용품', '전기차 충전기'];

Set<String> placeServiceSelection(Iterable<String> existing) {
  final result = existing.toSet();
  if (result.remove('캠핑장')) result.add('노지/차박');
  return result;
}

Map<String, TextEditingController> placeFeeControllers({
  Map<String, String> existing = const {},
  Iterable<String> services = const [],
}) => {
  for (final service in placePaidServices)
    service: TextEditingController(text: existing[service] ??
      (service == '노지/차박' ? existing['캠핑장'] : null) ?? ''),
  for (final service in services)
    if (!placePaidServices.contains(service) && service != '캠핑장' &&
        (existing[service]?.trim().isNotEmpty ?? false))
      service: TextEditingController(text: existing[service]),
};

String? validatePlaceServiceFees(Set<String> selected, Map<String, TextEditingController> prices) {
  if (selected.contains('전기차 충전기') && !selected.contains('노지/차박')) {
    return '전기차 충전은 차박 장소에서만 등록할 수 있습니다.';
  }
  for (final service in placePaidServices) {
    if (selected.contains(service) && (prices[service]?.text.trim().isEmpty ?? true)) {
      return '$service 요금 유형을 선택해주세요.';
    }
  }
  return null;
}

Map<String, String> selectedPlaceFees(Set<String> selected, Map<String, TextEditingController> prices) =>
    {for (final service in selected) if (prices[service]?.text.trim().isNotEmpty ?? false)
      service: prices[service]!.text.trim()};

/// Shared by registration, pending approval editing and published-place editing.
class PlaceServiceFields extends StatelessWidget {
  const PlaceServiceFields({super.key, required this.selected, required this.prices,
    required this.onChanged, this.enabled = true, this.existingServices = const []});
  final Set<String> selected;
  final Map<String, TextEditingController> prices;
  final VoidCallback onChanged;
  final bool enabled;
  final Iterable<String> existingServices;

  void _toggle(String service, bool checked) {
    if (checked) {
      selected.add(service);
    } else {
      selected.remove(service);
      prices[service]?.clear();
      if (service == '노지/차박') {
        selected.remove('전기차 충전기');
        prices['전기차 충전기']?.clear();
      }
    }
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final extra = {...existingServices, ...selected}.where((s) =>
        !placePaidServices.contains(s) && !placeCheckOnlyServices.contains(s) &&
        !recreationActivities.contains(s) && s != '캠핑장').toList();
    final checkOnly = [...placeCheckOnlyServices, ...extra.where((s) => !prices.containsKey(s))];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 18),
      const Text('서비스 항목 및 금액', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      const SizedBox(height: 6),
      for (final service in [...placePaidServices, ...extra.where(prices.containsKey)])
        Card(margin: const EdgeInsets.symmetric(vertical: 4), child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
          child: Row(children: [
            Checkbox(value: selected.contains(service), onChanged: enabled ? (v) => _toggle(service, v == true) : null),
            Expanded(flex: 2, child: Text(service == '노지/차박' ? '노지/차박·캠핑장' : service)),
            Expanded(flex: 3, child: FacilityFeePicker(service: service, controller: prices[service]!,
              enabled: enabled && selected.contains(service), onChanged: onChanged)),
          ]),
        )),
      const SizedBox(height: 8),
      GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: 2, childAspectRatio: 3.0, crossAxisSpacing: 8, mainAxisSpacing: 8,
        children: checkOnly.map((service) => Card(margin: EdgeInsets.zero, child: CheckboxListTile(
          dense: true, value: selected.contains(service),
          onChanged: enabled && (service != '전기차 충전기' || selected.contains('노지/차박') || selected.contains(service))
            ? (v) => _toggle(service, v == true) : null,
          title: Text(service == '부품·용품' ? '부품/용품' : service),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        ))).toList()),
      RecreationPicker(selected: selected, enabled: enabled,
        onToggle: (service) => _toggle(service, !selected.contains(service))),
    ]);
  }
}
