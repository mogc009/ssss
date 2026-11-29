import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class DownloadOptions extends StatefulWidget {
  const DownloadOptions({super.key});
  @override
  State<DownloadOptions> createState() => _DownloadOptionsState();
}

class _DownloadOptionsState extends State<DownloadOptions> {
  static const channel = MethodChannel('vidora/engine');
  Map<dynamic,dynamic> values = {};
  bool updating = false;
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    final result = await channel.invokeMapMethod('options');
    if(mounted) setState(()=>values=result ?? {});
  }
  void message(String text) {
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));
  }
  Future<void> option(String name,[Object? value]) async {
    try { await channel.invokeMethod(name,value); await load(); }
    catch(e) { message(e.toString()); }
  }
  Future<void> updateApp() async {
    const repo=String.fromEnvironment('RELEASE_REPO');
    const code=int.fromEnvironment('RELEASE_CODE');
    if(repo.isEmpty){message('رابط الإصدار بيتحدد عند البناء من GitHub'); return;}
    setState(()=>updating=true);
    final http=HttpClient()..connectionTimeout=const Duration(seconds:20);
    try {
      final req=await http.getUrl(Uri.https('api.github.com','/repos/$repo/releases/latest'));
      req.headers.set('User-Agent','ibetoo');
      final res=await req.close();
      if(res.statusCode!=200) throw Exception('تعذر الوصول للإصدار المنشور (${res.statusCode})');
      final release=jsonDecode(await utf8.decoder.bind(res).join()) as Map;
      final tag=release['tag_name'] as String;
      final number=RegExp(r'^v1\.1\.(\d+)$').firstMatch(tag)?.group(1);
      if(number==null || 1000+int.parse(number)<=code){message('عندك أحدث إصدار متاح'); return;}
      final url='https://github.com/$repo/releases/download/$tag/ibetoo.apk';
      if(!(release['assets'] as List).any((a)=>a['browser_download_url']==url)) throw Exception('ملف التحديث غير متاح');
      if(!mounted) return;
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:Text('تحديث ibetoo إلى $tag'),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('لاحقًا')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('تنزيل وتثبيت'))]));
      if(yes==true) {
        await channel.invokeMethod('fetchUpdate',url);
        await channel.invokeMethod('installUpdate');
      }
    } catch(e){message(e.toString());}
    finally {http.close(force:true); if(mounted) setState(()=>updating=false);}
  }
  @override
  Widget build(BuildContext context)=>Column(children:[
    SwitchListTile(title:const Text('تضمين الترجمة العربية والإنجليزية المتاحة'),value:values['subs']==true,onChanged:(v)=>option('subs',v)),
    ListTile(title:const Text('حد السرعة لكل تحميل'),trailing:DropdownButton<int>(value:values['rate'] as int? ?? 0,
      items:[for(final n in [0,128,512,1024,4096]) DropdownMenuItem(value:n,child:Text(n==0?'بلا حد':'$n KB/s'))],
      onChanged:(v)=>option('rate',v))),
    ListTile(title:const Text('مجلد التحميل'),subtitle:Text(values['tree']?.toString() ?? 'الموسيقى والأفلام · على أندرويد 9 اختار مجلد'),
      onTap:()=>option('folder'),trailing:values['tree']==null?null:IconButton(icon:const Icon(Icons.restore),onPressed:()=>option('clearFolder'))),
    ListTile(title:const Text('استيراد cookies.txt لحسابك'),subtitle:Text(values['cookies']==true?'ملف الجلسة موجود':'اختار ملف بصيغة Netscape'),
      onTap:()=>option('cookies'),trailing:values['cookies']==true?IconButton(icon:const Icon(Icons.delete_outline),onPressed:()=>option('clearCookies')):null),
    ListTile(title:Text(updating?'جارٍ فحص أو تنزيل التحديث…':'تحديث ibetoo من GitHub Releases'),onTap:updating?null:updateApp),
  ]);
}
