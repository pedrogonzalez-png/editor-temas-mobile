import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'theme_core.dart';

const widgetKeys = ['clock','weather','calendar','worldClock','media','visualizer','resources','userCard','todo','notes','timers','images','customImage','imageCard','imageCard2','imageCard3','imageCard4','imageCard5','imageCard6','sticker','customText'];
const layoutFields = ['enable','placementStrategy','x','y','z','sizeMode','size','cardWidth','cardHeight','height','width','shape','rotation','vertical','ringSize'];
const localFields = [...layoutFields,'path','fontSize','clockCount','content'];
const imageKeys = ['customImage','imageCard','imageCard2','imageCard3','imageCard4','imageCard5','imageCard6','sticker'];
const terminalFields = ['background','foreground','cursor','selection_background','selection_foreground','color0','color1','color2','color3','color4','color5','color6','color7','color8','color9','color10','color11','color12','color13','color14','color15'];
Json map(dynamic value) => value is Map ? Map<String,dynamic>.from(value) : <String,dynamic>{};
Json ensure(Json parent,String key) { final value=parent[key]; if(value is Map<String,dynamic>) return value; return parent[key]=map(value); }
double number(dynamic x,double fallback)=>x is num&&x.isFinite?x.toDouble():fallback;
String baseName(String path)=>path.split('/').last;
bool isVideo(String path)=>RegExp(r'\.(mp4|webm|mkv|mov)$',caseSensitive:false).hasMatch(path);
Json readObject(dynamic value) { if(value is String) {try{return map(jsonDecode(value));}catch(_){return {};}}return map(value);}
Json blankCollage()=>{'enable':false,'gap':30,'margin':30,'radius':30,'primaryId':1,'nextId':2,'tree':'{"t":"leaf","id":1,"img":""}'};

class DesktopStore {
  DesktopStore(this.dir);
  final Directory dir;
  late Json data;
  Future<void> _writes=Future<void>.value();
  Future<void> init() async {
    data=map(jsonDecode(await rootBundle.loadString('assets/desktop_seed.json')));
    final f=File('${dir.path}/desktop.json');
    if(await f.exists()) {
      final local=map(jsonDecode(await f.readAsString()));
      // Seed additions survive app upgrades; existing user values take precedence.
      data.addAll(local);
    }
    ensure(data,'selectedWallpapers');ensure(data,'themeImages');ensure(data,'monitors');
    ensure(data,'monitorSettings');ensure(data,'widgetExtras');
  }
  Future<void> save() {
    final snapshot=pretty(data);
    final next=_writes.catchError((Object _){}).then((_)async{
      final f=File('${dir.path}/desktop.json'),tmp=File('${dir.path}/desktop.tmp');
      await tmp.writeAsString(snapshot,flush:true);
      await tmp.rename(f.path);
    });
    _writes=next;
    return next;
  }
  Json get terminal=>ensure(data,'terminal');
  Json get links=>ensure(ensure(data,'links'),'wallpapers');
  Json get media=>ensure(data,'media');
  Json get layouts=>ensure(data,'layouts');
  Json get widgets=>ensure(data,'widgets');
  List<String> wallpapers(String id)=>links.entries.where((e)=>e.value==id).map((e)=>e.key).toList();
  String wallpaper(String id) {
    final path=ensure(data,'selectedWallpapers')[id];
    if(path is String&&links[path]==id)return path;
    final list=wallpapers(id);
    return list.isEmpty?'':list.first;
  }
  void bind(String id,String path){if(path.isEmpty)return;links[path]=id;ensure(data,'selectedWallpapers')[id]=path;}
  Json contrast(String id)=>ensure(ensure(ensure(data,'contrast'),'schemes'),id);
  Json collage(String id){
    final root=ensure(data,'collage');
    final profiles=readObject(root['themeProfiles']);
    return profiles[id] is Map?map(profiles[id]):blankCollage();
  }
  void putCollage(String id,Json value){
    final root=ensure(data,'collage'), profiles=readObject(root['themeProfiles']);
    profiles[id]=clone(value);root['themeProfiles']=jsonEncode(profiles);
  }
  Json profile(String id,String path,String monitor){
    // A pathless theme stays editable in the app; attach a wallpaper before export.
    final key=path.isEmpty?'@draft/$id':path;
    final Json profiles=monitor=='DP-2'?ensure(layouts,'profiles'):ensure(ensure(ensure(layouts,'monitorProfiles'),key),monitor);
    final Json target=monitor=='DP-2'?ensure(profiles,key):profiles;
    for(final name in widgetKeys){
      if(target[name] is Map)continue;
      final base=map(widgets[name]);final entry=<String,dynamic>{};
      for(final field in (monitor=='DP-2'?layoutFields:localFields)) {
        final v=base[field];if(v is String||v is bool||v is num)entry[field]=v;
      }
      if(imageKeys.contains(name)&&base['path'] is String)entry['path']=base['path'];
      entry.addAll({'enable':false,'x':24,'y':60,'z':name=='visualizer'?-1000:0,'placementStrategy':'free'});
      if(monitor!='DP-2'){
        for(final f in ['cardWidth','cardHeight','size']){
          if(entry[f] is num)entry[f]=number(entry[f],180).clamp(1,f=='cardWidth'?300:f=='cardHeight'?240:180);
        }
      }
      target[name]=entry;
    }
    return target;
  }
  void attachDraft(String id,String path){
    final legacy=ensure(layouts,'profiles'), independent=ensure(layouts,'monitorProfiles');
    final key='@draft/$id';
    if(legacy.containsKey(key)&&!legacy.containsKey(path))legacy[path]=legacy.remove(key);
    if(independent.containsKey(key)&&!independent.containsKey(path))independent[path]=independent.remove(key);
  }
  String? localPath(String path){
    if(!path.startsWith('@mobile/'))return null;
    final name=path.substring(8);
    if(!RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(name)||name=='.'||name=='..')return null;
    return '${dir.path}/media/$name';
  }
  Future<String?> pickMedia({bool video=false})async{
    final r=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:video?['png','jpg','jpeg','webp','mp4','webm','mkv','mov']:['png','jpg','jpeg','webp'],withData:false);
    if(r==null)return null;
    final file=r.files.single;
    if(file.size>48*1024*1024||file.path==null)throw const FormatException('Arquivo indisponível ou maior que 48 MiB.');
    final ext=file.extension?.toLowerCase()??'';
    if(!['png','jpg','jpeg','webp','mp4','webm','mkv','mov'].contains(ext))throw const FormatException('Formato não suportado.');
    final name='${DateTime.now().microsecondsSinceEpoch}-${baseName(file.name).replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'),'_')}';
    final key='@mobile/$name';final dest=File(localPath(key)!);
    await dest.parent.create(recursive:true);await File(file.path!).copy(dest.path);
    media[key]={'kind':isVideo(key)?'video':'image'};
    return key;
  }
  Json terminalProfile(String id,Json scheme,String mode){
    final profiles=ensure(terminal,'profiles');
    if(profiles[id] is Map<String,dynamic>)return profiles[id];
    final s=map(scheme[mode]);final ansi=s['term'] as List;
    return profiles[id]={'name':scheme['name'],'cover':'','colors':{'background':s['surface'],'foreground':s['on_surface'],'cursor':accent(scheme,mode,'primary'),'selection_background':accent(scheme,mode,'secondary'),'selection_foreground':s['on_accent'],for(var i=0;i<16;i++)'color$i':ansi[i]}};
  }
  Future<Json> bundle(String id,Json scheme,String mode) async {
    final paths=wallpapers(id);
    final l=ensure(layouts,'profiles'),m=ensure(layouts,'monitorProfiles');
    final result=<String,dynamic>{'format':'end4-mobile-theme','version':1,'id':id,'scheme':clone(scheme),'mode':mode,
      'terminal':map(ensure(terminal,'profiles')[id]),'contrast':map(ensure(ensure(data,'contrast'),'schemes')[id]),
      'wallpapers':{for(final path in paths)path:id},'selectedWallpaper':wallpaper(id),
      'layouts':{for(final path in paths)if(l.containsKey(path))path:l[path]},
      'monitorProfiles':{for(final path in paths)if(m.containsKey(path))path:m[path]},
      'collage':collage(id),'themeImages':map(ensure(data,'themeImages')[id]),
      'appearance':map(data['appearance']),'background':{for(final e in map(data['background']).entries)if(!['wallpaperPath','lockWall'].contains(e.key))e.key:e.value},'menuHidden':widgets['menuHidden'], 'desktopMode':terminal['desktopMode'],
      'widgetExtras':map(ensure(data,'widgetExtras')[id])};
    // References to desktop originals stay intact. Only user-added mobile media is embedded.
    final keys=<String>{};
    void scan(dynamic v){
      if(v is String){if(v.startsWith('@mobile/'))keys.add(v);else if(v.startsWith('{')){try{scan(jsonDecode(v));}catch(_){}}}
      else if(v is List){for(final x in v)scan(x);}
      else if(v is Map){for(final e in v.entries){scan(e.key);scan(e.value);}}
    }
    scan(result);
    int total=0;final embedded=<String,String>{};
    for(final key in keys){final local=localPath(key);if(local==null)throw FormatException('Mídia inválida: $key');final f=File(local);if(!await f.exists())throw FormatException('Mídia ausente: $key');total+=await f.length();if(total>80*1024*1024)throw const FormatException('Mídias ultrapassam 80 MiB. Exporte menos vídeos por tema.');embedded[key]=base64Encode(await f.readAsBytes());}
    result['media']=embedded;
    return result;
  }

  Future<Json?> pickBundle()async{
    final r=await FilePicker.platform.pickFiles(type:FileType.custom,allowedExtensions:['json'],withData:false);
    if(r==null)return null;
    final file=r.files.single;
    if(file.path==null||file.size>120*1024*1024)throw const FormatException('Pacote inválido ou maior que 120 MiB.');
    final b=map(jsonDecode(await File(file.path!).readAsString()));
    if(b['format']!='end4-mobile-theme'||b['version']!=1||b['id'] is! String||!idPattern.hasMatch(b['id']))throw const FormatException('Formato de pacote inválido.');
    validate(map(b['scheme']));
    return b;
  }
  Future<void> importBundle(Json b)async{
    final id=b['id'] as String;
    final terminalData=map(b['terminal']);
    if(terminalData.isNotEmpty){
      final c=map(terminalData['colors']);
      if(terminalFields.any((f)=>c[f] is! String||!hexPattern.hasMatch(c[f])))throw const FormatException('Paleta Kitty inválida.');
    }
    final w=map(b['wallpapers']),l=map(b['layouts']),m=map(b['monitorProfiles']);
    if(w.values.any((v)=>v!=id)||l.keys.any((k)=>!w.containsKey(k))||m.keys.any((k)=>!w.containsKey(k)))throw const FormatException('Vínculo de layout inválido.');
    final embedded=map(b['media']);
    int size=0;
    final pending=<String,List<int>>{};
    for(final e in embedded.entries){
      if(localPath(e.key)==null||e.value is! String||!RegExp(r'\.(png|jpg|jpeg|webp|mp4|webm|mkv|mov)$',caseSensitive:false).hasMatch(e.key))throw const FormatException('Mídia inválida.');
      final bytes=base64Decode(e.value);size+=bytes.length;if(size>80*1024*1024)throw const FormatException('Mídias excedem o limite.');
      pending[e.key]=bytes;
    }
    // Remap imported files to new local names, so an existing theme's media is never overwritten.
    final rename=<String,String>{for(final key in pending.keys)key:'@mobile/${DateTime.now().microsecondsSinceEpoch}-${baseName(key)}'};
    dynamic remap(dynamic value){
      if(value is String){
        if(value.startsWith('@mobile/')){if(!rename.containsKey(value))throw const FormatException('Mídia referenciada ausente.');return rename[value]!;}
        if(value.startsWith('{')){dynamic decoded;try{decoded=jsonDecode(value);}catch(_){return value;}if(decoded is Map)return jsonEncode(remap(decoded));}
        return value;
      }
      if(value is Map)return <String,dynamic>{for(final e in value.entries)(remap(e.key) as String):remap(e.value)};
      if(value is List)return value.map(remap).toList();
      return value;
    }
    final x=map(remap({...b}..remove('media')));
    final col=map(x['collage']);
    if(col.isNotEmpty){
      final ids=<int>{};
      void check(Json n,int depth){
        if(depth>6)throw const FormatException('Mosaico inválido.');
        if(n['t']=='leaf'){final v=n['id'];if(v is! int||v<1||!ids.add(v))throw const FormatException('Peça inválida.');}
        else if(n['t']=='split'&&['v','h'].contains(n['d'])&&n['r'] is num&&n['r']>=.15&&n['r']<=.85){check(map(n['a']),depth+1);check(map(n['b']),depth+1);}
        else{throw const FormatException('Mosaico inválido.');}
      }
      check(readObject(col['tree']),0);
      if(ids.length>6||!ids.contains(col['primaryId']))throw const FormatException('Peças inválidas.');
    }
    for(final e in pending.entries){
      final dest=File(localPath(rename[e.key]!)!);await dest.parent.create(recursive:true);await dest.writeAsBytes(e.value,flush:true);
      media[rename[e.key]!]={'kind':isVideo(rename[e.key]!)?'video':'image'};
    }
    links.addAll(map(x['wallpapers']));
    final path=x['selectedWallpaper'];if(path is String&&links[path]==id)bind(id,path);
    ensure(layouts,'profiles').addAll(map(x['layouts']));
    ensure(layouts,'monitorProfiles').addAll(map(x['monitorProfiles']));
    if(terminalData.isNotEmpty)ensure(terminal,'profiles')[id]=x['terminal'];
    if(x['contrast'] is Map)ensure(ensure(data,'contrast'),'schemes')[id]=x['contrast'];
    if(col.isNotEmpty)putCollage(id,col);
    ensure(data,'themeImages')[id]=map(x['themeImages']);
    ensure(data,'widgetExtras')[id]=map(x['widgetExtras']);
    await save();
  }
  Future<void> exportFile(String name,Json value)async{
    await FilePicker.platform.saveFile(dialogTitle:'Exportar JSON',fileName:name,type:FileType.custom,allowedExtensions:['json'],bytes:Uint8List.fromList(utf8.encode(pretty(value))));
  }
}
