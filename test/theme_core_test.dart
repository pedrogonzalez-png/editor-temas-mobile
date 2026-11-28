import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:editor_temas_mobile/theme_core.dart';
void main(){
 final fixtures=jsonDecode(File('test/fixtures.json').readAsStringSync()) as List;
 for(var i=0;i<fixtures.length;i++){
  final f=fixtures[i] as Map;final c=List<String>.from(f['colors']);
  test('Gerador Python: fixture $i, ambos os modos',(){final d=createScheme('Teste',c);expect(d['dark'],equals(f['dark']));expect(d['light'],equals(f['light']));});
  test('Edição Python: fixture $i, preserva superfícies e ANSI',(){final original=jsonDecode(File('assets/schemes/changli.json').readAsStringSync()) as Json;final before=clone(original);for(final mode in ['dark','light']){final edited=editColors(original,c,mode);for(final m in ['dark','light']){for(var j=0;j<3;j++){expect(accent(edited,m,slots[j]),m==mode?c[j].toLowerCase():f[m=='dark'?'darkAdapt':'lightAdapt'][j]);}for(final k in surfaceKeys){expect(edited[m][k],before[m][k]);}expect(edited[m]['term'],before[m]['term']);}expect(edited['_help'],before['_help']);}expect(original,before);});
 }
 test('Identificador acentuado',(){expect(schemeId('Fênix Azul'), 'fenix-azul');expect(()=>schemeId('  '),throwsFormatException);});
 test('Validação dos 15 esquemas',(){final files=Directory('assets/schemes').listSync().whereType<File>().toList();expect(files.length,15);for(final f in files){validate(jsonDecode(f.readAsStringSync()) as Json);}});
 test('JSON roundtrip e defaults',(){final d=jsonDecode(File('assets/schemes/changli.json').readAsStringSync()) as Json;expect(jsonDecode(pretty(d)),d);final changed=saveDefaults(d,'red','blue');expect(changed['defaults']['primary'],'red');expect(changed['defaults']['secondary'],'blue');expect(changed['dark'],d['dark']);});
}
