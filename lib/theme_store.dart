import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'theme_core.dart';
import 'desktop_store.dart';
class ThemeStore {
  final themes=<String,Json>{};
  late Directory dir;
  late DesktopStore desktop;
  String? selected;
  static const ids=['bibian','changli','doom','emilia','endfield','furina','godzilla','haimiya','hotline-miami','hsin','hiyuki','kiyoraku','pastis','shorekeeper','wuwa'];
  Future<void> init() async { final root=await getApplicationDocumentsDirectory(); dir=Directory('${root.path}/schemes');await dir.create(recursive:true);for(final id in ids){final d=jsonDecode(await rootBundle.loadString('assets/schemes/$id.json')) as Json;validate(d);themes[id]=d;}for(final f in await dir.list(followLinks:false).toList()){if(f is File&&f.path.endsWith('.json')){final id=f.uri.pathSegments.last.replaceFirst(RegExp(r'\.json$'),'');if(!idPattern.hasMatch(id))continue;try{final d=jsonDecode(await f.readAsString()) as Json;validate(d);themes[id]=d;}catch(_){/* ignore invalid local file, never overwrite it */}}}final f=File('${root.path}/selected.txt');if(await f.exists()){final id=(await f.readAsString()).trim();if(themes.containsKey(id))selected=id;}selected??='changli';desktop=DesktopStore(root);await desktop.init();}
  Future<void> select(String id)async{if(!themes.containsKey(id))throw const FormatException('Tema inexistente');final f=File('${dir.parent.path}/selected.txt');await f.writeAsString(id,flush:true);selected=id;}
  Future<void> save(String id,Json data,{bool newTheme=false})async{validate(data);if(!idPattern.hasMatch(id)||id.startsWith('_'))throw const FormatException('ID inválido');final f=File('${dir.path}/$id.json');if(newTheme&&(themes.containsKey(id)||builtins.contains(id)||await f.exists()))throw const FormatException('Tema já existe. Escolha outro nome.');if(await f.exists()){final backups=Directory('${dir.path}/.backups');await backups.create();await f.copy('${backups.path}/$id-${DateTime.now().microsecondsSinceEpoch}.json');}final tmp=File('${dir.path}/.$id-${DateTime.now().microsecondsSinceEpoch}.tmp');try{await tmp.writeAsString(pretty(data),flush:true);await tmp.rename(f.path);}finally{if(await tmp.exists())await tmp.delete();}themes[id]=clone(data);await select(id);}
}
