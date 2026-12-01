import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'price_thousands_formatter.dart';

const facilityFeeServices = {'노지/차박','공중화장실','급수','블랙탱크 비움'};
const campingFeeTypes = ['평일','주말','성수기','준성수기'];

int? feeAmount(String text) {
  final clean = text.trim().replaceAll(',', '').replaceFirst(RegExp(r'원$'), '').trim();
  if (!RegExp(r'^[0-9]+$').hasMatch(clean)) return null;
  final n = int.tryParse(clean);
  return n != null && n > 0 && n <= 100000000 ? n : null;
}
String formatFacilityAmount(int n) => PriceThousandsFormatter.formatStoredText('$n') + '원';
Map<String,int> parseCampingFees(String value) {
  final result = <String,int>{};
  for(final line in value.split(RegExp(r'[\n;·]'))) {
    final match=RegExp(r'^\s*(평일|주말|성수기|준성수기)\s*[:：]?\s*([0-9,]+)\s*원?\s*$').firstMatch(line);
    if(match!=null){final n=feeAmount(match.group(2)!);if(n!=null)result[match.group(1)!]=n;}
  }
  return result;
}
String encodeCampingFees(Map<String,int> values) =>
  ['유료',for(final type in campingFeeTypes)if(values.containsKey(type)) '$type '+formatFacilityAmount(values[type]!)].join('\n');

class FacilityFeePicker extends StatelessWidget {
  const FacilityFeePicker({super.key,required this.service,required this.controller,required this.enabled,required this.onChanged});
  final String service;
  final TextEditingController controller;
  final bool enabled;
  final VoidCallback onChanged;
  bool get toilet=>service=='공중화장실';
  String? get mode {
    final raw=controller.text.trim();
    if(['무료','0','0원'].contains(raw))return '무료';
    if(raw.contains('이용료')&&raw.contains('포함'))return toilet?'이용료에 포함':'유료';
    if(!toilet&&(raw.startsWith('유료')||feeAmount(raw)!=null||parseCampingFees(raw).isNotEmpty))return '유료';
    return null;
  }
  void _set(String value){controller.text=value;onChanged();}
  Future<void> _select(BuildContext context,String? value)async{
    if(value==null)return;
    if(value!='유료'){_set(value);return;}
    final result=await showDialog<String>(context:context,builder:(_)=>_PaidFacilityDialog(service:service,original:controller.text));
    if(result!=null&&context.mounted)_set(result);
  }
  @override Widget build(BuildContext context){
    final raw=controller.text.trim(),selected=mode;
    final options=toilet?['무료','이용료에 포함']:['무료','유료'];
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      DropdownButton<String>(isExpanded:true,value:selected,hint:const Text('요금 선택'),
        items:options.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
        onChanged:enabled?(v)=>_select(context,v):null),
      if(enabled&&selected=='유료')
        OutlinedButton(onPressed:()=>_select(context,'유료'),child:const Text('요금 입력·수정')),
      if(enabled&&raw.isNotEmpty&&selected!='무료')
        Text(selected==null?'기존 요금: $raw':raw,style:Theme.of(context).textTheme.bodySmall),
    ]);
  }
}
class _FeeRow {
  _FeeRow(this.type,String value):amount=TextEditingController(text:value);
  String? type;
  final TextEditingController amount;
}
class _PaidFacilityDialog extends StatefulWidget {
  const _PaidFacilityDialog({required this.service,required this.original});
  final String service,original;
  @override State<_PaidFacilityDialog> createState()=>_PaidFacilityDialogState();
}
class _PaidFacilityDialogState extends State<_PaidFacilityDialog>{
  final rows=<_FeeRow>[],removed=<_FeeRow>[];
  final single=TextEditingController();
  String category='이용료';
  String? error;
  bool get camping=>widget.service=='노지/차박';
  @override void initState(){
    super.initState();
    if(camping){
      final parsed=parseCampingFees(widget.original);
      for(final type in campingFeeTypes){
        if(parsed.containsKey(type))rows.add(_FeeRow(type,PriceThousandsFormatter.formatStoredText(parsed[type].toString())));
      }
      if(rows.isEmpty){
        final n=feeAmount(widget.original);
        rows.add(_FeeRow(null,n==null?'':PriceThousandsFormatter.formatStoredText('$n')));
      }
    }else{
      final raw=widget.original.trim();
      if(raw.contains('이용료')&&raw.contains('포함'))category='이용료에 포함';
      final n=feeAmount(raw.replaceFirst(RegExp(r'^유료\s*'), '').replaceFirst(RegExp(r'^이용료\s*[:：]?\s*'), ''));
      if(n!=null)single.text=PriceThousandsFormatter.formatStoredText('$n');
    }
  }
  @override void dispose(){
    for(final r in [...rows,...removed]){r.amount.dispose();}
    single.dispose();super.dispose();
  }
  void save(){
    if(camping){
      final values=<String,int>{};
      for(final r in rows){
        final type=r.type,amount=feeAmount(r.amount.text);
        if(type==null||amount==null||values.containsKey(type)){
          setState(()=>error='각 행의 요금 유형과 금액을 정확하게 입력해주세요.');return;
        }
        values[type]=amount;
      }
      Navigator.pop(context,encodeCampingFees(values));
    }else{
      if(category=='이용료에 포함'){Navigator.pop(context,'이용료에 포함');return;}
      final amount=feeAmount(single.text);
      if(amount==null){setState(()=>error='0원보다 큰 이용료를 입력해주세요.');return;}
      Navigator.pop(context,'유료 '+formatFacilityAmount(amount));
    }
  }
  Widget amountField(TextEditingController c)=>TextField(controller:c,keyboardType:TextInputType.number,
    inputFormatters:[FilteringTextInputFormatter.allow(RegExp(r'[0-9,]')),const PriceThousandsFormatter()],
    decoration:const InputDecoration(labelText:'금액',suffixText:'원',isDense:true));
  @override Widget build(BuildContext context)=>AlertDialog(
    title:Text(camping?'차박·캠핑장 요금':widget.service+' 요금'),
    content:SizedBox(width:420,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(widget.original.trim().isNotEmpty&&widget.original!='무료')
        Padding(padding:const EdgeInsets.only(bottom:12),child:Text('기존 요금: '+widget.original,style:Theme.of(context).textTheme.bodySmall)),
      if(camping)...[
        for(final r in rows)Padding(key:ObjectKey(r),padding:const EdgeInsets.only(bottom:10),child:Row(children:[
          Expanded(flex:5,child:DropdownButtonFormField<String>(value:r.type,isExpanded:true,
            decoration:const InputDecoration(labelText:'요금 유형',isDense:true),
            items:campingFeeTypes.map((type)=>DropdownMenuItem<String>(value:type,
              enabled:r.type==type||!rows.any((other)=>other!=r&&other.type==type),child:Text(type))).toList(),
            onChanged:(v)=>setState(()=>r.type=v))),
          const SizedBox(width:8),
          Expanded(flex:5,child:amountField(r.amount)),
          if(rows.length>1)IconButton(tooltip:'행 삭제',onPressed:()=>setState((){rows.remove(r);removed.add(r);}),icon:const Icon(Icons.remove_circle_outline)),
        ])),
        OutlinedButton.icon(onPressed:rows.length>=campingFeeTypes.length?null:()=>setState(()=>rows.add(_FeeRow(null,''))),
          icon:const Icon(Icons.add),label:const Text('행 추가')),
      ]else...[
        DropdownButtonFormField<String>(value:category,isExpanded:true,
          decoration:const InputDecoration(labelText:'요금 구분'),
          items:['이용료','이용료에 포함'].map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
          onChanged:(v)=>setState(()=>category=v??'이용료')),
        if(category=='이용료')amountField(single),
      ],
      if(error!=null)Padding(padding:const EdgeInsets.only(top:8),child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
    ]))),
    actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('취소')),FilledButton(onPressed:save,child:const Text('요금 적용'))]);
}
