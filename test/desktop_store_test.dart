import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:editor_temas_mobile/desktop_store.dart';
import 'package:editor_temas_mobile/theme_core.dart';
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Perfis independentes, mosaico e exportação preservam o formato',()async{
    final dir=await Directory.systemTemp.createTemp('end4_mobile_test');
    try{
      final store=DesktopStore(dir);await store.init();
      final path=store.wallpaper('changli');
      expect(path,isNotEmpty);
      final legacy=store.profile('changli',path,'DP-2');
      final second=store.profile('changli',path,'HDMI-A-2');
      expect(second.values.every((x)=>map(x)['enable']==false),isTrue);
      final original=map(legacy['calendar'])['x'];
      ensure(second,'calendar').addAll({'enable':true,'x':42});
      expect(map(legacy['calendar'])['x'],original);
      final c=store.collage('changli');
      expect(readObject(c['tree'])['t'],isNotNull);
      c['gap']=42;store.putCollage('changli',c);
      final scheme=map(jsonDecode(await rootBundle.loadString('assets/schemes/changli.json')));
      final bundle=await store.bundle('changli',scheme,'dark');
      expect(bundle['scheme'],scheme);
      expect(bundle['monitorProfiles'][path]['HDMI-A-2']['calendar']['x'],42);
      expect(bundle['collage']['gap'],42);
      await store.save();final again=DesktopStore(dir);await again.init();
      expect(again.profile('changli',path,'HDMI-A-2')['calendar']['x'],42);
      expect(again.collage('changli')['gap'],42);
    }finally{await dir.delete(recursive:true);}
  });
}
