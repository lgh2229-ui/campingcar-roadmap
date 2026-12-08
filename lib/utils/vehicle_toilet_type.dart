const vehicleToiletTypes = ['none','cassette','black','waterless'];
const vehicleToiletLabels = <String,String>{
 'none':'없음','cassette':'카트리지 화장실','black':'블랙탱크 화장실','waterless':'무수변기',
};
bool vehicleToiletHasCapacity(String type) => type=='cassette'||type=='black';
String normalizeVehicleToiletType(dynamic value) =>
    vehicleToiletTypes.contains(value) ? value as String : 'none';
