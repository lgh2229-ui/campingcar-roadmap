import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../utils/dining_screenshot_parser.dart';

class DiningScreenshotLab extends StatefulWidget {
  const DiningScreenshotLab({super.key});
  @override State<DiningScreenshotLab> createState()=>_DiningScreenshotLabState();
}
class _DiningScreenshotLabState extends State<DiningScreenshotLab>{
  final link=TextEditingController();
  final rows=<int,Map<String,dynamic>>{};
  bool loading=true,allowed=false,busy=false;
  String raw='',error='';
  String get key=>'dining_ocr_draft_'+(Supabase.instance.client.auth.currentUser?.id??'');
  @override void initState(){super.initState();init();}
  Future<void> init()async{
    try{
      final db=Supabase.instance.client;
      final uid=db.auth.currentUser?.id;
      if(uid==null)throw StateError('로그인이 필요합니다.');
      final p=await db.from('profiles').select('role,username').eq('id',uid).maybeSingle().timeout(const Duration(seconds:15));
      if(p?['role']!='admin'||p?['username']!='administrator')throw StateError('관리자만 이용할 수 있습니다.');
      final prefs=await SharedPreferences.getInstance();
      final saved=prefs.getString(key);
      if(!mounted)return;
      if(saved!=null){
        final data=jsonDecode(saved) as Map;
        link.text=(data['source_link']??'').toString();
        for(final r in (data['entries'] as List? ?? [])){
          final m=Map<String,dynamic>.from(r as Map);
          rows[m['rank'] as int]=m;
        }
      }
      setState(()=>allowed=true);
    }catch(e){if(mounted)setState(()=>error=e.toString());}
    finally{if(mounted)setState(()=>loading=false);}
  }
  @override void dispose(){link.dispose();super.dispose();}
  void msg(String s){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(s)));}
  Map<String,dynamic> draft(){
    final url=Uri.tryParse(link.text.trim());
    final q=url!=null&&url.scheme=='https'&&url.host=='share.diningcode.com'&&url.path=='/list'?url.queryParameters:<String,String>{};
    final items=rows.values.toList()..sort((a,b)=>(a['rank'] as int).compareTo(b['rank'] as int));
    return {'source':'diningcode_screenshot_pilot','source_link':link.text.trim(),
      'latitude':double.tryParse(q['lat']??''),'longitude':double.tryParse(q['lng']??''),
      'radius_m':int.tryParse(q['distance']??''),'order':q['order'],
      'draft_only':true,'checked_at':DateTime.now().toIso8601String(),'entries':items};
  }
  Future<void> save()async{
    try{
      final prefs=await SharedPreferences.getInstance();
      await prefs.setString(key,jsonEncode(draft()));
      msg('관리자 휴대폰에 시험용 초안을 저장했습니다.');
    }catch(e){msg('초안 저장 실패: '+e.toString());}
  }
  Future<void> scan({int? rank})async{
    if(busy||!allowed)return;
    setState(()=>busy=true);
    TextRecognizer? recognizer;
    try{
      final List<XFile> files;
      if(rank==null){files=await ImagePicker().pickMultiImage(limit:20);}
      else{final image=await ImagePicker().pickImage(source:ImageSource.gallery);files=image==null?[]:[image];}
      if(files.isEmpty)return;
      recognizer=TextRecognizer(script:TextRecognitionScript.korean);
      final blocks=<String>[];
      for(final f in files.take(20)){
        final result=await recognizer.processImage(InputImage.fromFilePath(f.path));
        blocks.add(result.text);
      }
      if(!mounted)return;
      setState(()=>raw=blocks.join('\n\n'));
      if(rank==null){
        final candidates=parseDiningRankCandidates(raw);
        int added=0;
        setState((){
          for(final r in candidates){
            final n=r['rank'] as int;
            if(!rows.containsKey(n)){rows[n]=r;added++;}
          }
        });
        msg('새 순위 후보 '+added.toString()+'건. 원본과 대조 후 수정하세요.');
      }else{
        final item=rows[rank];
        if(item!=null){
          final detail=parseDiningDetailCandidate(raw);
          await edit(rank,initial:{...item,for(final e in detail.entries)if(e.value.isNotEmpty)e.key:e.value},detailScan:true);
        }
      }
    }catch(e){msg('사진 인식 실패: '+e.toString());}
    finally{
      await recognizer?.close();
      if(mounted)setState(()=>busy=false);
    }
  }
  Future<void> edit(int rank,{Map<String,dynamic>? initial,bool detailScan=false})async{
    final data=initial??rows[rank]??{};
    final fields=<String,TextEditingController>{for(final k in ['name','score','address','phone','hours','menu'])
      k:TextEditingController(text:(data[k]??'').toString())};
    try{
      final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:Text(rank.toString()+'위 후보 확인·수정'),
        content:SizedBox(width:440,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          if(detailScan)const Text('선택한 상세사진이 이 매장인지 확인하세요. 오늘 영업시간을 매일 일정으로 간주하지 않습니다.'),
          for(final field in {'name':'상호','score':'다코점수','address':'주소','phone':'전화','hours':'영업시간·휴무 (화면 원문)','menu':'메뉴·가격 (직접 확인)'}.entries)
            TextField(controller:fields[field.key],maxLines:field.key=='hours'||field.key=='menu'?4:1,
              keyboardType:field.key=='score'?TextInputType.number:TextInputType.text,
              decoration:InputDecoration(labelText:field.value)),
        ]))),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('취소')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('초안 반영'))]));
      if(accepted!=true||!mounted)return;
      if(fields['name']!.text.trim().isEmpty){msg('상호를 입력하세요.');return;}
      final scoreText=fields['score']!.text.trim(),score=int.tryParse(scoreText);
      if(scoreText.isNotEmpty&&(score==null||score<0||score>100)){msg('점수를 확인하세요.');return;}
      setState(()=>rows[rank]={'rank':rank,for(final k in ['name','address','phone','hours','menu'])k:fields[k]!.text.trim(),
        if(score!=null)'score':score,'hours_scope':'확인한 화면 범위만','reviewed_locally':true});
      await save();
    }finally{for(final c in fields.values){c.dispose();}}
  }
  Future<void> addRank()async{
    final available=List.generate(20,(i)=>i+1).where((r)=>!rows.containsKey(r)).toList();
    if(available.isEmpty)return;
    final r=await showDialog<int>(context:context,builder:(ctx)=>SimpleDialog(title:const Text('누락된 실제 순위 선택'),
      children:[for(final n in available)SimpleDialogOption(onPressed:()=>Navigator.pop(ctx,n),child:Text(n.toString()+'위'))]));
    if(r!=null&&mounted)await edit(r);
  }
  @override Widget build(BuildContext context){
    final items=rows.values.toList()..sort((a,b)=>(a['rank'] as int).compareTo(b['rank'] as int));
    return Scaffold(appBar:AppBar(title:const Text('맛집 화면 인식 시험')),
      body:loading?const Center(child:CircularProgressIndicator()):!allowed?Center(child:Text(error.isEmpty?'관리자 권한 필요':error)):
      ListView(padding:const EdgeInsets.all(16),children:[
        const Text('관리자 전용 · 휴대폰 내부 한글 인식',style:TextStyle(fontWeight:FontWeight.bold)),
        const Text('직접 선택한 검색·상세 화면만 읽습니다. 원본 순위는 다시 매기지 않습니다. 실제 서비스 DB에는 공개하지 않습니다.'),
        TextField(controller:link,keyboardType:TextInputType.url,decoration:const InputDecoration(labelText:'다이닝코드 검색 공유 링크 (선택)')),
        const SizedBox(height:12),
        FilledButton.icon(onPressed:busy?null:()=>scan(),icon:const Icon(Icons.document_scanner_outlined),label:const Text('검색 순위 화면 선택·인식')),
        if(busy)const LinearProgressIndicator(),
        Row(children:[Expanded(child:Text('인식 후보 '+items.length.toString()+'/20',style:Theme.of(context).textTheme.titleMedium)),
          TextButton(onPressed:busy?null:addRank,child:const Text('누락 순위 추가'))]),
        for(final row in items)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text(row['rank'].toString()+'위 · '+row['name'].toString(),style:const TextStyle(fontWeight:FontWeight.bold)),
          if(row['score']!=null)Text('다코점수 '+row['score'].toString()+'점'),
          Text('주소: '+((row['address']??'').toString().isEmpty?'미확인':row['address'].toString())),
          Text('영업시간: '+((row['hours']??'').toString().isEmpty?'미확인':row['hours'].toString())),
          if((row['menu']??'').toString().isNotEmpty)Text('메뉴: '+row['menu'].toString()),
          Wrap(spacing:8,children:[
            TextButton.icon(onPressed:busy?null:()=>scan(rank:row['rank'] as int),icon:const Icon(Icons.photo_outlined),label:const Text('상세사진 인식')),
            TextButton(onPressed:busy?null:()=>edit(row['rank'] as int),child:const Text('수정')),
            TextButton(onPressed:busy?null:()async{setState(()=>rows.remove(row['rank']));await save();},child:const Text('삭제')),
          ]),
        ]))),
        if(raw.isNotEmpty)ExpansionTile(title:const Text('최근 인식 원문 (확인용)'),children:[SelectableText(raw)]),
        OutlinedButton(onPressed:busy?null:save,child:const Text('시험용 초안 저장')),
        OutlinedButton(onPressed:busy?null:()async{await Clipboard.setData(ClipboardData(text:const JsonEncoder.withIndent('  ').convert(draft())));msg('검토용 JSON을 복사했습니다.');},child:const Text('검토용 데이터 복사')),
        const Text('화면 인식은 오인식할 수 있습니다. 메뉴·가격, 실제 거리와 주간 영업시간을 직접 확인해야 합니다.'),
      ]));
  }
}
