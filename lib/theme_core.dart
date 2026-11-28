import 'dart:convert';
import 'dart:math' as math;
import 'package:unorm_dart/unorm_dart.dart' as unorm;

typedef Json = Map<String, dynamic>;
const slots = ['primary', 'secondary', 'tertiary'];
const surfaceKeys = ['surface_dim','surface','surface_bright','surface_container_lowest','surface_container_low','surface_container','surface_container_high','surface_container_highest','on_surface','on_surface_variant','outline','outline_variant','error','on_accent'];
final hexPattern = RegExp(r'^#[0-9a-fA-F]{6}$');
final idPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,80}$');
const builtins = {'catppuccin','dracula','everforest','gruvbox','nord','onedark','rosepine','tokyonight'};
Json clone(Json data) => jsonDecode(jsonEncode(data)) as Json;
double clamp01(num x) => x.clamp(0,1).toDouble();
int roundEven(double n) { final f=n.floor(); final d=n-f; return d==0.5 ? (f.isEven?f:f+1) : n.round(); }
List<double> rgb(String h) => [1,3,5].map((i)=>int.parse(h.substring(i,i+2),radix:16)/255).toList();
String hx(List<double> c) => '#${c.map((n)=>roundEven(clamp01(n)*255).toRadixString(16).padLeft(2,'0')).join()}';
String blend(String a,String b,double t) { final x=rgb(a),y=rgb(b); return hx(List.generate(3,(i)=>x[i]*(1-t)+y[i]*t)); }
String roleMix(String a,String b,double t) { final x=rgb(a).map((v)=>(v*255).round()).toList(),y=rgb(b).map((v)=>(v*255).round()).toList(); return '#${List.generate(3,(i)=>roundEven(x[i]+(y[i]-x[i])*t).clamp(0,255).toInt().toRadixString(16).padLeft(2,'0')).join()}'; }
// Python colorsys HLS, including the original operation order.
List<double> hls(String color) { final c=rgb(color), r=c[0],g=c[1],b=c[2]; final hi=math.max(r,math.max(g,b)),lo=math.min(r,math.min(g,b)),sum=hi+lo,d=hi-lo,l=sum/2; if(d==0) return [0,l,0]; final s=l<=0.5?d/sum:d/(2.0-hi-lo); final rc=(hi-r)/d,gc=(hi-g)/d,bc=(hi-b)/d; final h=r==hi?bc-gc:g==hi?2.0+rc-bc:4.0+gc-rc; return [(h/6)%1,l,s]; }
double _hue(double m1,double m2,double h) { h=h%1; if(h<1/6) return m1+(m2-m1)*h*6; if(h<0.5) return m2; if(h<2/3) return m1+(m2-m1)*(2/3-h)*6; return m1; }
String fromHls(double h,double l,double s) { l=clamp01(l);s=clamp01(s);if(s==0)return hx([l,l,l]); final m2=l<=0.5?l*(1+s):l+s-l*s,m1=2*l-m2;return hx([_hue(m1,m2,h+1/3),_hue(m1,m2,h),_hue(m1,m2,h-1/3)]); }
String shift(String c,{double? sat,double? light}) {final a=hls(c);return fromHls(a[0],light??a[1],sat??a[2]);}
String schemeId(String name) { if(name.trim().isEmpty||name.runes.length>70) throw const FormatException('Nome do tema obrigatório (até 70 caracteres)'); var slug=unorm.nfkd(name).replaceAll(RegExp(r'[\u0300-\u036f\u1ab0-\u1aff\u1dc0-\u1dff\u20d0-\u20ff\ufe20-\ufe2f]'),'').toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]+'),'-').replaceAll(RegExp(r'^[-_]+|[-_]+$'),''); if(slug.length>48)slug=slug.substring(0,48); if(slug.isEmpty)throw const FormatException('Nome sem caracteres utilizáveis'); return slug; }
void validate(Json data) { if(data['name'] is! String || (data['name'] as String).trim().isEmpty || data['defaults'] is! Map) throw const FormatException('Tema sem nome ou defaults válidos'); for(final mode in ['dark','light']) { final b=data[mode]; if(b is! Map) throw FormatException('Modo $mode ausente'); for(final key in surfaceKeys) { if(b[key] is! String || !hexPattern.hasMatch(b[key])) throw FormatException('$mode.$key inválido'); } final a=b['accents']; final t=b['term']; if(a is! Map || a.isEmpty || a.values.any((v)=>v is! String||!hexPattern.hasMatch(v)))throw FormatException('$mode.accents inválido'); if(t is! List||t.length!=16||t.any((v)=>v is! String||!hexPattern.hasMatch(v)))throw FormatException('$mode.term inválido'); for(final slot in slots) {if(!a.containsKey(data['defaults'][slot]))throw FormatException('defaults.$slot inválido');} } }
void checkColors(List<String> colors) {if(colors.length!=3||colors.any((c)=>!hexPattern.hasMatch(c)))throw const FormatException('Três cores HEX válidas são necessárias');}
Json makeMode(List<String> c,bool dark) {
  final base=dark?'#15151a':'#f9f7f5', raised=dark?'#25252c':'#ebe7e3', text=dark?'#f7f5f3':'#18191d', sub=dark?'#cbc8c8':'#4a4a50';
  final l=dark?0.68:0.43,s=dark?0.72:0.68;
  const originals={'red':'#e05562','orange':'#eb9254','yellow':'#e8c65e','green':'#74c67a','teal':'#6abfb8','cyan':'#70bbdb','blue':'#6c8de8','purple':'#b68be3'};
  final a=<String,String>{for(final e in originals.entries)e.key:shift(e.value,light:l),for(var i=0;i<3;i++)'custom_${slots[i]}':shift(c[i],sat:s,light:l)};
  final p=(dark?[0.0,.10,.23,.33,.45,.60]:[0.0,.09,.22,.35,.48,.65]).map((t)=>blend(base,raised,t)).toList();
  final b=dark?<String,dynamic>{'surface_dim':'#101015','surface':p[1],'surface_bright':blend(raised,text,.14),'surface_container_lowest':'#111116','surface_container_low':p[1],'surface_container':p[2],'surface_container_high':p[4],'surface_container_highest':blend(raised,text,.13),'on_surface':text,'on_surface_variant':sub,'outline':blend(sub,base,.37),'outline_variant':blend(raised,text,.20),'error':'#f49ba0','on_accent':'#15151a'}:<String,dynamic>{'surface_dim':blend(base,'#5c5553',.14),'surface':base,'surface_bright':'#ffffff','surface_container_lowest':'#ffffff','surface_container_low':blend(base,raised,.16),'surface_container':blend(base,raised,.40),'surface_container_high':blend(base,raised,.68),'surface_container_highest':raised,'on_surface':text,'on_surface_variant':sub,'outline':blend(sub,base,.36),'outline_variant':blend(raised,sub,.17),'error':'#b32635','on_accent':'#ffffff'};
  b['accents']=a; b['term']=[b['surface'],a['red'],a['green'],a['yellow'],a['blue'],a['purple'],a['cyan'],text,b['surface_container_highest'],a['red'],a['green'],a['yellow'],a['blue'],a['purple'],a['teal'],text];return b;
}
Json createScheme(String name,List<String> c) {schemeId(name);checkColors(c);final data=<String,dynamic>{'name':name.trim(),'defaults':{for(final s in slots)s:'custom_$s'},'dark':makeMode(c,true),'light':makeMode(c,false)};validate(data);return data;}
Json editColors(Json data,List<String> c,String sourceMode) {validate(data);checkColors(c);if(!['dark','light'].contains(sourceMode))throw const FormatException('Modo inválido');final out=clone(data);for(final mode in ['dark','light']) {for(var i=0;i<3;i++){final k='custom_${slots[i]}';final a=hls(c[i]);out[mode]['accents'][k]=mode==sourceMode?c[i].toLowerCase():fromHls(a[0],mode=='dark' ? .68 : .43,a[2].clamp(.40,mode=='dark' ? .85 : .82).toDouble());out['defaults'][slots[i]]=k;}}validate(out);return out;}
Json saveDefaults(Json data,String primary,String secondary){final d=clone(data);d['defaults']['primary']=primary;d['defaults']['secondary']=secondary;validate(d);return d;}
String accent(Json d,String mode,String slot)=>d[mode]['accents'][d['defaults'][slot]] as String;
String pretty(Json data)=>'${const JsonEncoder.withIndent('  ').convert(data)}\n';
