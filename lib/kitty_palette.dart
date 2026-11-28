import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'theme_core.dart';

Future<Json> kittyPaletteFromImage(Uint8List bytes) async {
  final codec=await ui.instantiateImageCodec(bytes);
  final frame=await codec.getNextFrame();
  final im=frame.image;
  try {
    final scale=math.min(256/im.width,144/im.height);
    final w=im.width*scale,h=im.height*scale;
    final recorder=ui.PictureRecorder();
    final canvas=ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xff000000),ui.BlendMode.src);
    canvas.drawImageRect(im,ui.Rect.fromLTWH(0,0,im.width.toDouble(),im.height.toDouble()),ui.Rect.fromLTWH((256-w)/2,(144-h)/2,w,h),ui.Paint()..filterQuality=ui.FilterQuality.medium);
    final picture=recorder.endRecording(),sample=await picture.toImage(256,144);
    try{
      final raw=await sample.toByteData(format:ui.ImageByteFormat.rawRgba);
      if(raw==null)throw const FormatException('Não foi possível ler a imagem.');
      final grouped=<String,List<double>>{},dark=<List<double>>[];
      for(var i=0;i<raw.lengthInBytes;i+=8){
        final c=[raw.getUint8(i).toDouble(),raw.getUint8(i+1).toDouble(),raw.getUint8(i+2).toDouble()];
        final h=hls(hx(c.map((x)=>x/255).toList()));
        if(h[1]>.14&&h[1]<.92&&h[2]>.15){
          final key='${(h[0]*24).floor()%24}:${math.min(2,(h[1]*3).floor())}';
          final weight=math.min(1.0,h[2]*.65+.35)*(.35+h[1]);
          final a=grouped.putIfAbsent(key,()=>[0,0,0,0]);
          for(var j=0;j<3;j++)a[j]+=c[j]*weight;
          a[3]+=weight;
        }
        if(h[1]>.04&&h[1]<.45)dark.add(c);
      }
      if(grouped.isEmpty)throw const FormatException('Não há cores suficientes nesta imagem.');
      final ranked=grouped.values.toList()..sort((a,b)=>b[3].compareTo(a[3]));
      final chosen=<List<double>>[];
      for(final a in ranked){
        final h=hls(hx(List.generate(3,(i)=>a[i]/a[3]/255)));
        if(chosen.every((x){final delta=(x[0]-h[0]).abs();return math.min(delta,1-delta)>.16;}))chosen.add(h);
        if(chosen.length==3)break;
      }
      if(chosen.length==1)chosen.add([(chosen.first[0]+.22)%1,.48,.30]);
      if(chosen.length==2)chosen.add([(chosen.first[0]+.095)%1,.53,.40]);
      String tone(List<double> x)=>fromHls(x[0],x[1].clamp(.48,.70).toDouble(),x[2].clamp(.30,.72).toDouble());
      final primary=tone(chosen[0]),secondary=tone(chosen[1]);
      List<double> avg=rgb(primary);
      if(dark.isNotEmpty){
        double l(List<double> c)=>.2126*c[0]+.7152*c[1]+.0722*c[2];
        dark.sort((a,b)=>l(a).compareTo(l(b)));
        final count=math.max(1,dark.length~/3);
        avg=List.generate(3,(j)=>(dark.take(count).fold<double>(0,(a,c)=>a+c[j])/count).floor()/255);
      }
      var bg=blend('#101218',hx(avg),.25);bg=blend('#0c0e13',bg,.50);
      bg=blend(bg,'#080a0d',.12);
      final hues=[.01,.35,.115,.61,.83,.51];
      final sem=List.generate(6,(i)=>blend(fromHls(hues[i],.59,.56),i.isOdd?secondary:primary,.14));
      final bright=sem.map((x)=>blend(x,'#ffffff',.23)).toList();
      var fg=blend('#f4f2f0',primary,.045);
      double lum(String x){final v=rgb(x).map((n)=>n<=.04045?n/12.92:math.pow((n+.055)/1.055,2.4).toDouble()).toList();return .2126*v[0]+.7152*v[1]+.0722*v[2];}
      final a=lum(fg),b=lum(bg);
      if((math.max(a,b)+.05)/(math.min(a,b)+.05)<7)fg='#f8f8f7';
      final term=[blend(bg,'#82929a',.13),...sem,blend(fg,bg,.10),blend(bg,fg,.35),...bright,'#ffffff'];
      return {for(final e in <String,String>{'background':bg,'foreground':fg,'cursor':primary,'selection_background':blend(bg,primary,.55),'selection_foreground':'#ffffff',for(var i=0;i<16;i++)'color$i':term[i]}.entries)e.key:e.value.toUpperCase()};
    }finally{sample.dispose();picture.dispose();}
  }finally{im.dispose();codec.dispose();}
}
