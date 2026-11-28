import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'kitty_palette.dart';
import 'widget_preview.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'theme_core.dart';
import 'theme_store.dart';
import 'desktop_store.dart';
import 'main.dart' show Paints, color, Pill;

const labels={'clock':'Relógio','weather':'Clima','calendar':'Calendário','worldClock':'Relógio mundial','media':'Música','visualizer':'Visualizador','resources':'Recursos','userCard':'Cartão de usuário','todo':'Tarefas','notes':'Notas','timers':'Cronômetros','images':'Conversor de imagens','customImage':'Imagem personalizada','imageCard':'Cartão de imagem','imageCard2':'Cartão de imagem 2','imageCard3':'Cartão de imagem 3','imageCard4':'Cartão de imagem 4','imageCard5':'Cartão de imagem 5','imageCard6':'Cartão de imagem 6','sticker':'Sticker','customText':'Texto personalizado'};
class DesktopEditor extends StatefulWidget {
  const DesktopEditor({super.key,required this.store,required this.mode,this.startWithCanvas=false});
  final ThemeStore store;final String mode;final bool startWithCanvas;
  @override State<DesktopEditor> createState()=>_DesktopEditorState();
}
class _DesktopEditorState extends State<DesktopEditor> {
  DesktopStore get d=>widget.store.desktop;
  String get id=>widget.store.selected!;
  Json get scheme=>widget.store.themes[id]!;
  Paints get p=>Paints(scheme,widget.mode);
  String page='Wallpapers',monitor='DP-2',selectedWidget='imageCard';
  String? terminalId;
  int leafId=1;
  bool busy=false;
  bool snap=true;
  bool showGrid=false;
  bool cleanPreview=false;
  bool canvasOnly=false, panCanvas=false,showMediaTray=false;
  final canvasKey=GlobalKey();
  final canvasTransform=TransformationController();
  Size _viewportSize=Size.zero;
  final Map<int,Offset> _touches={};
  bool _multiTouch=false;
  int? _mousePan;
  String? _editKey;
  Json? _editBefore;
  bool get _mobile=>Platform.isAndroid||Platform.isIOS;
  bool get _gestureLocked=>_multiTouch||_touches.length>1;
  void _beginWidgetEdit(String key){_editKey=key;_editBefore=Map<String,dynamic>.from(ensure(profile,key));}
  void _endWidgetEdit(String key){if(_editKey!=key)return;_editKey=null;_editBefore=null;lastPointer=null;resizeStart=null;resizeSize=null;if(!_gestureLocked)finishMove(key);}
  void _cancelWidgetEdit(){final key=_editKey,before=_editBefore;_editKey=null;_editBefore=null;lastPointer=null;resizeStart=null;resizeSize=null;if(key!=null&&before!=null)change((){final e=ensure(profile,key);e..clear()..addAll(before);});}

  Offset? lastPointer, resizeStart;
  Size? resizeSize;
  String? resizeMode;
  Timer? _saveTimer;
  Timer? _previewTicker;
  final tabs=['Wallpapers','Widgets','Mosaicos','Terminal','Imagens','Aparência','Exportar'];
  static const tabIcons={'Wallpapers':Icons.wallpaper_outlined,'Widgets':Icons.widgets_outlined,'Mosaicos':Icons.grid_view_rounded,'Terminal':Icons.terminal,'Imagens':Icons.image_outlined,'Aparência':Icons.palette_outlined,'Exportar':Icons.file_upload_outlined};
  static const pageSubtitles={'Wallpapers':'Biblioteca e vínculos do tema','Widgets':'Composição do desktop','Mosaicos':'Organização das divisões','Terminal':'Perfil e paleta do Kitty','Imagens':'Avatar, cartões e Fastfetch','Aparência':'Contraste e superfícies','Exportar':'Arquivos compatíveis com o PC'};
  void navigate(String name){setState((){page=name;canvasOnly=name=='Widgets';panCanvas=false;canvasTransform.value=Matrix4.identity();});}
  Widget navItem(String name,{required bool wide}){
    final active=page==name;
    return Padding(padding:EdgeInsets.only(right:wide?0:6,bottom:wide?5:0),child:Material(color:active?p.secondaryContainer:Colors.transparent,borderRadius:BorderRadius.circular(12),child:InkWell(borderRadius:BorderRadius.circular(12),onTap:()=>navigate(name),child:Padding(padding:EdgeInsets.symmetric(horizontal:wide?12:10,vertical:wide?11:8),child:Row(mainAxisSize:MainAxisSize.min,children:[Icon(tabIcons[name],size:19,color:active?p.primary:p.foreground),const SizedBox(width:7),Text(name,style:TextStyle(color:active?p.text:p.foreground,fontSize:13,fontWeight:active?FontWeight.w600:FontWeight.w400))])))));
  }
  Widget tool(IconData icon,String tip,VoidCallback? action,{bool selected=false})=>Tooltip(message:tip,child:Material(color:selected?p.secondaryContainer:p.role('surface_container'),borderRadius:BorderRadius.circular(12),child:InkWell(onTap:action,borderRadius:BorderRadius.circular(12),child:SizedBox(width:40,height:40,child:Icon(icon,size:20,color:selected?p.primary:p.foreground)))));

  String get path=>d.wallpaper(id);
  Json get monitorSizes=>ensure(d.data,'monitors');
  Json get currentMonitor=>map(monitorSizes[monitor]);
  double get mw=>number(currentMonitor['width'],monitor=='DP-2'?3440:1366).clamp(320,7680).toDouble();
  double get mh=>number(currentMonitor['height'],monitor=='DP-2'?1440:768).clamp(240,4320).toDouble();
  Json get profile=>d.profile(id,path,monitor);
  Json get collage=>d.collage(id);
  Json get tree=>readObject(collage['tree']);
  @override void initState(){super.initState();_previewTicker=Timer.periodic(const Duration(seconds:30),(_){if(mounted&&lastPointer==null&&resizeStart==null&&page=='Widgets')setState((){});});monitorSizes.putIfAbsent('DP-2',()=>{'width':3440,'height':1440});monitorSizes.putIfAbsent('HDMI-A-2',()=>{'width':1366,'height':768});terminalId=id;if(widget.startWithCanvas){page='Widgets';canvasOnly=true;}}
  void message(String text){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));}
  Future<void> persist()async{try{await d.save();}catch(e){message('Falha ao salvar: $e');}}
  void change(VoidCallback f){if(!mounted)return;setState(f);_saveTimer?.cancel();_saveTimer=Timer(const Duration(milliseconds:320),persist);}
  @override void dispose(){_saveTimer?.cancel();_previewTicker?.cancel();canvasTransform.dispose();d.save().catchError((Object _){});super.dispose();}
  Future<void> task(Future<void> Function() f)async{
    if(busy)return;setState(()=>busy=true);try{await f();_saveTimer?.cancel();await d.save();}catch(e){message(e.toString());}finally{if(mounted)setState(()=>busy=false);}
  }
  Widget btn(String text,VoidCallback? f,{bool primary=false,IconData? icon})=>Pill(label:text,onTap:busy?null:f,background:primary?p.primary:p.secondaryContainer,foreground:primary?p.onPrimary:p.text,icon:icon);
  Widget card(String title,List<Widget> children)=>Container(margin:const EdgeInsets.only(bottom:12),padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:p.panel,borderRadius:BorderRadius.circular(23),border:Border.all(color:p.border.withAlpha(100))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Text(title,style:TextStyle(fontSize:18,fontWeight:FontWeight.w600,color:p.text)),const SizedBox(height:12),...children]));
  Widget actions(List<Widget> children)=>Wrap(spacing:8,runSpacing:8,children:children);
  Widget toggle(String label,bool value,ValueChanged<bool> f)=>SwitchListTile(contentPadding:EdgeInsets.zero,title:Text(label),value:value,activeColor:p.primary,onChanged:busy?null:f);
  Widget range(String label,double v,double min,double max,ValueChanged<double> f)=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[Expanded(child:Text(label)),Text(v.toStringAsFixed(max<=10?2:0))]),Slider(min:min,max:max,value:v.clamp(min,max).toDouble(),activeColor:p.primary,onChanged:busy?null:f)]);
  Widget select(String label,String value,List<String> values,ValueChanged<String> f)=>InputDecorator(decoration:InputDecoration(labelText:label,border:OutlineInputBorder(borderRadius:BorderRadius.circular(12))),child:DropdownButtonHideUnderline(child:DropdownButton<String>(isExpanded:true,value:values.contains(value)?value:null,items:values.toSet().map((x)=>DropdownMenuItem(value:x,child:Text(x,overflow:TextOverflow.ellipsis))).toList(),onChanged:busy?null:(v){if(v!=null)f(v);})));
  Future<String?> input(String title,String value,{bool numeric=false})async{
    String result=value;
    return showDialog<String>(context:context,builder:(ctx)=>AlertDialog(backgroundColor:p.panel,title:Text(title),content:TextFormField(initialValue:value,autofocus:true,keyboardType:numeric?const TextInputType.numberWithOptions(decimal:true,signed:true):TextInputType.text,onChanged:(x)=>result=x),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,result),child:const Text('Salvar'))]));
  }
  Widget media(String key,{BoxFit fit=BoxFit.cover}) {
    final local=d.localPath(key)??(Platform.isLinux&&key.startsWith('/')?key:null);
    final preview=map(d.media[key])['preview'];
    if(local!=null&&!isVideo(key)&&File(local).existsSync())return Image.file(File(local),fit:fit,errorBuilder:(_,__,___)=>placeholder(key));
    if(preview is String&&preview.isNotEmpty)return Image.asset(preview,fit:fit,errorBuilder:(_,__,___)=>placeholder(key));
    return placeholder(key);
  }
  Widget placeholder(String key)=>Container(color:p.secondaryContainer,alignment:Alignment.center,child:FittedBox(fit:BoxFit.scaleDown,child:Column(mainAxisSize:MainAxisSize.min,children:[Icon(isVideo(key)?Icons.movie_outlined:Icons.image_outlined,color:p.foreground),if(key.isNotEmpty)Text(baseName(key),maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:10,color:p.foreground))])));
  Future<String?> chooseMedia({bool video=false})async{
    final paths={...d.links.keys,...d.media.keys}.where((x)=>video||!isVideo(x)).toList();
    final choice=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Selecionar imagem ou wallpaper'),content:SizedBox(width:500,height:420,child:GridView.builder(gridDelegate:const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:2,childAspectRatio:1.3,crossAxisSpacing:8,mainAxisSpacing:8),itemCount:paths.length,itemBuilder:(_,i)=>InkWell(onTap:()=>Navigator.pop(ctx,paths[i]),child:ClipRRect(borderRadius:BorderRadius.circular(12),child:Stack(fit:StackFit.expand,children:[media(paths[i]),Align(alignment:Alignment.bottomCenter,child:Container(color:Colors.black54,width:double.infinity,padding:const EdgeInsets.all(4),child:Text(baseName(paths[i]),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontSize:11))))]))))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,'@pick'),child:const Text('Importar arquivo'))]));
    if(choice=='@pick')return d.pickMedia(video:video);
    return choice;
  }
  Widget pageContent()=>canvasOnly&&page=='Widgets'?expandedCanvas():Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1000),child:ListView(key:PageStorageKey(page),padding:const EdgeInsets.all(12),children:switch(page){'Wallpapers'=>wallpaperPage(),'Widgets'=>widgetPage(),'Mosaicos'=>collagePage(),'Terminal'=>terminalPage(),'Imagens'=>imagePage(),'Aparência'=>appearancePage(),_=>exportPage()})));
  Widget pageHeading()=>Padding(padding:const EdgeInsets.fromLTRB(14,8,14,8),child:Row(children:[Container(width:38,height:38,decoration:BoxDecoration(color:p.secondaryContainer,borderRadius:BorderRadius.circular(12)),child:Icon(tabIcons[page],color:p.primary,size:21)),const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(page,style:TextStyle(fontSize:20,color:p.text,fontWeight:FontWeight.w600)),Text(pageSubtitles[page]!,style:TextStyle(fontSize:11,color:p.foreground))])),if(page=='Widgets')tool(canvasOnly?Icons.tune:Icons.dashboard_customize_outlined,canvasOnly?'Propriedades':'Editor visual',()=>setState(()=>canvasOnly=!canvasOnly),selected:canvasOnly)]));
  @override Widget build(BuildContext context)=>Scaffold(backgroundColor:p.background,body:SafeArea(child:LayoutBuilder(builder:(context,box){
    final wide=box.maxWidth>=740;
    final content=Column(children:[pageHeading(),Expanded(child:pageContent())]);
    return Column(children:[
      Padding(padding:const EdgeInsets.fromLTRB(8,6,12,8),child:Row(children:[IconButton(tooltip:'Voltar aos temas',onPressed:()=>Navigator.pop(context),icon:Icon(Icons.arrow_back,color:p.foreground)),const SizedBox(width:4),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(scheme['name'] as String,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:p.text,fontSize:20,fontWeight:FontWeight.w600)),Text('Editor de temas',style:TextStyle(fontSize:11,color:p.foreground))])),if(wide)Padding(padding:const EdgeInsets.only(right:12),child:Text('Salvamento local automático',style:TextStyle(fontSize:12,color:p.foreground))),btn('Salvar',()=>task(()async{message('Tema salvo localmente.');}),primary:true,icon:Icons.check)])),
      if(busy)LinearProgressIndicator(color:p.primary,minHeight:2),
      if(!wide)Container(height:50,margin:const EdgeInsets.symmetric(horizontal:12),padding:const EdgeInsets.all(4),decoration:BoxDecoration(color:p.panel,borderRadius:BorderRadius.circular(17)),child:ListView(scrollDirection:Axis.horizontal,children:[for(final name in tabs)navItem(name,wide:false)])),
      Expanded(child:wide?Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Container(width:176,margin:const EdgeInsets.fromLTRB(12,8,0,12),padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:p.panel,borderRadius:BorderRadius.circular(23),border:Border.all(color:p.border.withAlpha(100))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Padding(padding:const EdgeInsets.fromLTRB(10,8,10,12),child:Text('PERSONALIZAÇÃO',style:TextStyle(fontSize:10,letterSpacing:1,color:p.foreground))),Expanded(child:ListView(children:[for(final name in tabs)navItem(name,wide:true)]))])),Expanded(child:content)]):content)
    ]);
  })));
  List<Widget> wallpaperPage()=>[
    card('Wallpapers do tema',[
      AspectRatio(aspectRatio:mw/mh,child:ClipRRect(borderRadius:BorderRadius.circular(17),child:media(path))),
      const SizedBox(height:8),Text(path.isEmpty?'Sem wallpaper vinculado':baseName(path)),
      actions([btn('Adicionar wallpaper',()=>task(()async{final k=await chooseMedia(video:true);if(k!=null){d.attachDraft(id,k);d.bind(id,k);}}),primary:true,icon:Icons.add),if(path.isNotEmpty)btn('Desvincular',()=>change((){d.links.remove(path);ensure(d.data,'selectedWallpapers').remove(id);}))]),
      const SizedBox(height:8),
      if(d.wallpapers(id).isNotEmpty)SizedBox(height:110,child:ListView(scrollDirection:Axis.horizontal,children:[for(final k in d.wallpapers(id))Padding(padding:const EdgeInsets.only(right:8),child:InkWell(onTap:()=>change(()=>d.bind(id,k)),child:Container(width:140,decoration:BoxDecoration(border:Border.all(color:k==path?p.primary:p.border,width:2),borderRadius:BorderRadius.circular(12)),clipBehavior:Clip.antiAlias,child:Stack(fit:StackFit.expand,children:[media(k),Align(alignment:Alignment.bottomCenter,child:Container(color:Colors.black54,padding:const EdgeInsets.all(4),width:double.infinity,child:Text(baseName(k),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontSize:11))))]))))])),
    ]),
    card('Biblioteca',[
      GridView.builder(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),itemCount:d.media.length,gridDelegate:const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent:220,childAspectRatio:1.3,crossAxisSpacing:8,mainAxisSpacing:8),itemBuilder:(_,i){final k=d.media.keys.elementAt(i);return InkWell(onTap:()=>task(()async{if(d.links[k]!=null&&d.links[k]!=id){final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Trocar vínculo?'),content:Text('Este wallpaper pertence a ${d.links[k]}. Vincular a $id?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Vincular'))]));if(ok!=true)return;}d.attachDraft(id,k);d.bind(id,k);}),child:ClipRRect(borderRadius:BorderRadius.circular(12),child:Stack(fit:StackFit.expand,children:[media(k),if(isVideo(k))const Positioned(top:4,right:4,child:Icon(Icons.movie,color:Colors.white)),Align(alignment:Alignment.bottomCenter,child:Container(color:Colors.black54,width:double.infinity,padding:const EdgeInsets.all(4),child:Text(baseName(k),overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white,fontSize:11))))])));}),
      const SizedBox(height:8),const Text('Vídeos originais usam miniaturas estáticas. Novos arquivos selecionados são copiados localmente para exportação.')
    ])
  ];
  Future<void> changeMonitor()async{
    final name=await input('Nome do monitor no Hyprland',monitor);
    if(name==null||!RegExp(r'^[A-Za-z0-9_-]{1,60}$').hasMatch(name))return;
    final w=await input('Largura lógica',mw.toStringAsFixed(0),numeric:true);if(w==null)return;
    final h=await input('Altura lógica',mh.toStringAsFixed(0),numeric:true);if(h==null)return;
    final width=int.tryParse(w),height=int.tryParse(h);
    if(width==null||height==null||width<320||width>7680||height<240||height>4320){message('Dimensões inválidas.');return;}
    change((){monitorSizes[name]={'width':width,'height':height};monitor=name;});
  }
  Size widgetSize(String key,Json e){
    e={...map(d.widgets[key]),...map(map(map(d.data['widgetExtras'])[id])[key]),...e};
    if(key=='worldClock')return worldClockSize(e);
    if(key=='clock'){final style=e['style'];if(style=='pixel')return map(e['pixel'])['orientation']=='vertical'?const Size(276,264):const Size(420,150);if(style=='cookie')return const Size(276,276);if(style=='digital'){final digital=map(e['digital']),font=map(map(e['digital'])['font']);final px=number(font['size'],64);return Size((px*(digital['vertical']==true?1.6:3.3)+24).clamp(120,mw).toDouble(),(px*(digital['vertical']==true?2:1)+38).clamp(90,mh).toDouble());}}
    if(key=='customText'){final px=number(e['fontSize'],24);final text='${e['content']??'Your text'}';return Size((text.length*px*.55+32).clamp(90,mw).toDouble(),(px*1.3+32).clamp(48,mh).toDouble());}
    if(key.startsWith('imageCard')){final mode='${e['sizeMode']??'1x2'}';final fallbackW=mode=='1x1'?132.0:(mode=='1x2'||mode=='2x2')?276.0:420.0;final fallbackH=mode=='2x2'||mode=='2x3'?252.0:120.0;final w=number(e['cardWidth'],0),h=number(e['cardHeight'],0);return Size((w>0?w:fallbackW).clamp(90,mw).toDouble(),(h>0?h:fallbackH).clamp(90,mh).toDouble());}
    if(['notes','todo','images'].contains(key))return const Size(276,252);
    if(['resources','timers'].contains(key))return e['vertical']==true?const Size(132,384):const Size(420,120);
    if(['customImage','sticker'].contains(key)){final size=number(e['size'],180).clamp(24,math.min(mw,mh)).toDouble();return Size(size,size);}
    if(key=='visualizer')return Size(mw,number(e['height'],216).clamp(24,mh).toDouble());
    final match=RegExp(r'^(\d)x(\d)$').firstMatch('${e['sizeMode']}');
    if(match!=null)return Size(double.parse(match[2]!)*144-12,double.parse(match[1]!)*132-12);
    return Size(e['vertical']==true?132:276,e['vertical']==true?276:132);
  }
  Widget widgetGraphic(String key,Json e){
    final extras=map(map(map(d.data['widgetExtras'])[id])[key]);
    final merged={'blurWidgets':d.widgets['blurWidgets'],'shadow':d.widgets['shadow'],'displayName':Platform.isLinux?(Platform.environment['USER']??'User'):'User',...map(d.widgets[key]),...extras,...e};
    final images=map(map(d.data['themeImages'])[id]);
    String originalImage(String field,String suffix){final v='${images[field]??''}';if(v.isNotEmpty)return v;if(Platform.isLinux){final home=Platform.environment['HOME'];if(home!=null){final path='$home/Pictures/SidebarThemes/$id$suffix.webp';if(File(path).existsSync())return path;}}return '';}
    return WidgetPreview(kind:key,entry:merged,p:p,size:widgetSize(key,e),image:(src)=>media(src,fit:key=='sticker'?BoxFit.contain:BoxFit.cover),wallpaper:path,avatar:originalImage('icon',''),banner:originalImage('card','-card'));
  }
  Offset desktopPoint(Offset global){
    final box=canvasKey.currentContext?.findRenderObject();
    if(box is! RenderBox)return Offset.zero;
    final v=box.globalToLocal(global);
    return Offset(v.dx/box.size.width*mw,v.dy/box.size.height*mh);
  }
  Future<void> bindWallpaper(String src)async{
    if(d.links[src]!=null&&d.links[src]!=id){final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Trocar vínculo?'),content:Text('Este wallpaper pertence a ${d.links[src]}. Vincular a $id?'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Vincular'))]));if(ok!=true||!mounted)return;}
    change((){d.attachDraft(id,src);d.bind(id,src);});
  }
  void dropOnCanvas(String key,Offset global){
    if(key.startsWith('@media:')){final src=key.substring(7),point=desktopPoint(global);final entries=profile.entries.where((a)=>imageKeys.contains(a.key)&&map(a.value)['enable']==true).toList()..sort((a,b)=>number(map(b.value)['z'],0).compareTo(number(map(a.value)['z'],0)));for(final a in entries){final e=map(a.value),size=widgetSize(a.key,e);final x=number(e['x'],24).clamp(0,math.max(0,mw-size.width)).toDouble(),y=number(e['y'],60).clamp(0,math.max(0,mh-size.height)).toDouble();if(!isVideo(src)&&Rect.fromLTWH(x,y,size.width,size.height).contains(point)){change((){selectedWidget=a.key;ensure(profile,a.key)['path']=src;});return;}}bindWallpaper(src);return;}
    if(!widgetKeys.contains(key))return;
    final point=desktopPoint(global);final e=ensure(profile,key),size=widgetSize(key,e);
    change((){selectedWidget=key;e.addAll({'enable':true,'placementStrategy':'free','x':(point.dx-size.width/2).clamp(0,math.max(0,mw-size.width)).round(),'y':(point.dy-size.height/2).clamp(0,math.max(0,mh-size.height)).round()});});
  }
  void moveWidget(String key,Offset delta){
    final e=ensure(profile,key),size=widgetSize(key,e);
    setState((){e['x']=(number(e['x'],24)+delta.dx).clamp(0,math.max(0,mw-size.width));e['y']=(number(e['y'],60)+delta.dy).clamp(0,math.max(0,mh-size.height));e['placementStrategy']='free';});
  }
  void finishMove(String key){change((){final e=ensure(profile,key),size=widgetSize(key,e);double pos(String field,double bound){final v=number(e[field],0);return (snap?(v/24).round()*24:v).clamp(0,math.max(0,bound)).toDouble();}e['x']=pos('x',mw-size.width).round();e['y']=pos('y',mh-size.height).round();});}
  void resizeWidget(String key,Offset delta){
    final e=ensure(profile,key),start=resizeSize;if(start==null)return;
    final maxW=math.max(90.0,mw-number(e['x'],0)),maxH=math.max(90.0,mh-number(e['y'],0));
    setState((){
      if(key.startsWith('imageCard')){e['cardWidth']=(start.width+delta.dx).clamp(90,maxW).round();e['cardHeight']=(start.height+delta.dy).clamp(90,maxH).round();}
      else if(key=='worldClock'){final count=number(e['clockCount'],4).clamp(1,4).toInt();final full=e['vertical']==true?132.0:count*144.0-12;final w=start.width+delta.dx;e['sizeMode']=(w-full).abs()<(w-276).abs()?'4x1':'2x2';}
      else if(['calendar','userCard'].contains(key)){e['sizeMode']=snapCardMode(key,start,delta,resizeMode??'2x2');}
      else if(e.containsKey('sizeMode')){final w=start.width+delta.dx,h=start.height+delta.dy;e['sizeMode']=w<204?'1x1':h<186?(w>=348?'1x3':'1x2'):(w>=348?'2x3':'2x2');}
      else if(['customImage','sticker'].contains(key)||e.containsKey('size')){e['size']=(start.width+delta.dx).clamp(24,math.min(maxW,maxH)).round();}
      else if(key=='visualizer'||e.containsKey('height')){e['height']=(start.height+delta.dy).clamp(24,maxH).round();}
    });
  }
  Widget canvas()=>LayoutBuilder(builder:(context,c){
    final scale=c.maxWidth/mw;
    final entries=profile.entries.where((e)=>widgetKeys.contains(e.key)&&map(e.value)['enable']==true).toList()..sort((a,b)=>number(map(a.value)['z'],0).compareTo(number(map(b.value)['z'],0)));
    return DragTarget<String>(onWillAcceptWithDetails:(v)=>!cleanPreview&&(widgetKeys.contains(v.data)||v.data.startsWith('@media:')),onAcceptWithDetails:(v)=>dropOnCanvas(v.data,v.offset),builder:(context,candidates,rejected)=>ClipRRect(borderRadius:BorderRadius.circular(17),child:SizedBox(key:canvasKey,height:mh*scale,child:Stack(fit:StackFit.expand,children:[
      media(path),
      if(showGrid&&!cleanPreview)IgnorePointer(child:CustomPaint(painter:_CanvasGrid(step:24*scale,color:p.text.withAlpha(65)))),
      for(final item in entries)Builder(builder:(context){
        final k=item.key,e=map(item.value),size=widgetSize(k,e);
        final x=number(e['x'],24).clamp(0,math.max(0,mw-size.width)).toDouble(),y=number(e['y'],60).clamp(0,math.max(0,mh-size.height)).toDouble();
        final canResize=k.startsWith('imageCard')||['calendar','userCard','customImage','sticker','visualizer'].contains(k)||e.containsKey('size')||e.containsKey('sizeMode')||e.containsKey('height');
        return Positioned(left:x*scale,top:y*scale,width:math.min(size.width,mw)*scale,height:math.min(size.height,mh)*scale,child:Stack(fit:StackFit.expand,clipBehavior:Clip.none,children:[
          GestureDetector(behavior:HitTestBehavior.opaque,onTap:cleanPreview?null:(){if(!_gestureLocked)setState(()=>selectedWidget=k);},onPanStart:panCanvas||cleanPreview?null:(event){if(_gestureLocked)return;_beginWidgetEdit(k);lastPointer=desktopPoint(event.globalPosition);setState((){selectedWidget=k;final a=ensure(profile,k);a['x']=x;a['y']=y;});},onPanUpdate:panCanvas||cleanPreview?null:(event){if(_gestureLocked||_editKey!=k||lastPointer==null)return;final point=desktopPoint(event.globalPosition);final previous=lastPointer!;lastPointer=point;moveWidget(k,point-previous);},onPanEnd:panCanvas||cleanPreview?null:(_)=>_endWidgetEdit(k),onPanCancel:panCanvas||cleanPreview?null:()=>_endWidgetEdit(k),child:widgetGraphic(k,e)),
          if(selectedWidget==k&&!cleanPreview)IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(borderRadius:BorderRadius.circular(math.min(12.0,30*scale)),border:Border.all(color:p.primary.withAlpha(220),width:1)))),
          if(selectedWidget==k&&canResize&&!panCanvas&&!cleanPreview)Positioned(right:0,bottom:0,child:GestureDetector(behavior:HitTestBehavior.opaque,onPanStart:(event){if(_gestureLocked)return;_beginWidgetEdit(k);resizeStart=desktopPoint(event.globalPosition);resizeSize=size;resizeMode='${e['sizeMode']??'2x2'}';},onPanUpdate:(event){if(!_gestureLocked&&_editKey==k&&resizeStart!=null)resizeWidget(k,desktopPoint(event.globalPosition)-resizeStart!);},onPanEnd:(_)=>_endWidgetEdit(k),onPanCancel:()=>_endWidgetEdit(k),child:Container(width:math.min(24.0,math.min(size.width,size.height)*scale*.55),height:math.min(24.0,math.min(size.width,size.height)*scale*.55),decoration:BoxDecoration(color:p.primary,shape:BoxShape.circle,border:Border.all(color:p.onPrimary)),child:FittedBox(child:Icon(Icons.open_in_full,size:13,color:p.onPrimary))))),
        ]));
      }),
      if(candidates.isNotEmpty)IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(border:Border.all(color:p.primary,width:2))))
    ]))));
  });
  Widget dragTile(String data,Widget preview,Widget child){
    final feedback=Material(color:Colors.transparent,child:SizedBox(width:132,height:90,child:preview));
    return (Platform.isLinux || Platform.isWindows || Platform.isMacOS)?Draggable<String>(data:data,dragAnchorStrategy:pointerDragAnchorStrategy,feedback:feedback,child:child):LongPressDraggable<String>(data:data,dragAnchorStrategy:pointerDragAnchorStrategy,feedback:feedback,child:child);
  }
  Widget widgetTray()=>SizedBox(height:116,child:ListView.separated(scrollDirection:Axis.horizontal,itemCount:widgetKeys.length,separatorBuilder:(_,__)=>const SizedBox(width:8),itemBuilder:(context,i){
    final key=widgetKeys[i],e=ensure(profile,key),on=e['enable']==true;
    return dragTile(key,widgetGraphic(key,e),Material(color:on?p.secondaryContainer:p.role('surface_container'),borderRadius:BorderRadius.circular(17),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>change((){selectedWidget=key;if(!on)e['enable']=true;}),child:Container(width:124,padding:const EdgeInsets.all(7),decoration:BoxDecoration(borderRadius:BorderRadius.circular(17),border:Border.all(color:selectedWidget==key?p.primary:p.border.withAlpha(110),width:selectedWidget==key?1.5:1)),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Expanded(child:Stack(fit:StackFit.expand,children:[Center(child:widgetGraphic(key,e)),if(on)Positioned(top:0,right:0,child:Icon(Icons.check_circle,color:p.primary,size:16))])),const SizedBox(height:6),Text(labels[key]!,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,color:p.text,fontWeight:FontWeight.w600)),Text(on?'No desktop':'Arraste para adicionar',maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:10,color:p.foreground))])))));
  }));
  Widget mediaTray()=>SizedBox(height:116,child:ListView(scrollDirection:Axis.horizontal,children:[
    Padding(padding:const EdgeInsets.only(right:8),child:Material(color:p.secondaryContainer,borderRadius:BorderRadius.circular(17),child:InkWell(borderRadius:BorderRadius.circular(17),onTap:()=>task(()async{await d.pickMedia(video:true);}),child:SizedBox(width:92,child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[Icon(Icons.add_photo_alternate_outlined,color:p.primary,size:28),const SizedBox(height:6),Text('Importar',style:TextStyle(color:p.text,fontSize:12))]))))),
    for(final src in d.media.keys)Padding(padding:const EdgeInsets.only(right:8),child:dragTile('@media:$src',media(src),Container(width:124,padding:const EdgeInsets.all(4),decoration:BoxDecoration(color:p.role('surface_container'),borderRadius:BorderRadius.circular(17),border:Border.all(color:src==path?p.primary:p.border.withAlpha(110))),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[Expanded(child:ClipRRect(borderRadius:BorderRadius.circular(12),child:Stack(fit:StackFit.expand,children:[media(src),if(isVideo(src))const Positioned(top:4,right:4,child:Icon(Icons.movie_outlined,color:Colors.white,size:17))]))),Padding(padding:const EdgeInsets.all(4),child:Text(baseName(src),maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:11,color:p.text)))]))))
  ]));
  void _transformViewport(Offset from,Offset to,double factor){
    if(_viewportSize.isEmpty)return;
    final old=canvasTransform.value.getMaxScaleOnAxis();
    final next=(old*factor).clamp(1.0,10.0).toDouble();
    final scene=canvasTransform.toScene(from),delta=to-scene*next;
    final dx=delta.dx.clamp(-_viewportSize.width*(next-1),0.0).toDouble();
    final dy=delta.dy.clamp(-_viewportSize.height*(next-1),0.0).toDouble();
    canvasTransform.value=Matrix4.identity()..translate(dx,dy)..scale(next);
  }
  void zoomBy(double factor){final center=_viewportSize.center(Offset.zero);_transformViewport(center,center,factor);}
  void _viewportDown(PointerDownEvent e){
    if(e.kind==PointerDeviceKind.touch){_touches[e.pointer]=e.localPosition;if(_touches.length>=2){_multiTouch=true;_cancelWidgetEdit();}}
    else if(panCanvas&&(e.buttons&kPrimaryMouseButton)!=0){_mousePan=e.pointer;}
  }
  void _viewportMove(PointerMoveEvent e){
    if(_touches.containsKey(e.pointer)){
      final old=_touches[e.pointer]!;final before=_touches.values.toList();_touches[e.pointer]=e.localPosition;final after=_touches.values.toList();
      if(before.length==2){final a=(before[0]+before[1])/2.0,b=(after[0]+after[1])/2.0;final distance=(before[0]-before[1]).distance;if(distance>1){_transformViewport(a,b,(after[0]-after[1]).distance/distance);}}
      else if(before.length==1&&panCanvas&&!_multiTouch){_transformViewport(old,e.localPosition,1);}
    }else if(_mousePan==e.pointer){_transformViewport(e.localPosition-e.localDelta,e.localPosition,1);}
  }
  void _viewportEnd(PointerEvent e){_touches.remove(e.pointer);if(_touches.isEmpty)_multiTouch=false;if(_mousePan==e.pointer)_mousePan=null;}
  Widget _gestureViewport(double w)=>Listener(behavior:HitTestBehavior.opaque,onPointerDown:_viewportDown,onPointerMove:_viewportMove,onPointerUp:_viewportEnd,onPointerCancel:_viewportEnd,onPointerSignal:(e){if(e is PointerScrollEvent){_transformViewport(e.localPosition,e.localPosition,math.exp(-e.scrollDelta.dy/250));}},child:ClipRect(child:ValueListenableBuilder<Matrix4>(valueListenable:canvasTransform,builder:(_,matrix,child)=>Transform(alignment:Alignment.topLeft,transform:matrix,child:child),child:Center(child:SizedBox(width:w,child:canvas())))));
  Widget expandedCanvas()=>Padding(padding:const EdgeInsets.fromLTRB(12,0,12,10),child:Column(children:[
    Container(padding:const EdgeInsets.all(8),decoration:BoxDecoration(color:p.panel,borderRadius:BorderRadius.circular(17)),child:Column(children:[
      Row(children:[Icon(Icons.monitor_outlined,color:p.foreground,size:18),const SizedBox(width:8),Expanded(child:DropdownButtonHideUnderline(child:DropdownButton<String>(isExpanded:true,isDense:true,value:monitor,items:[for(final name in monitorSizes.keys)DropdownMenuItem(value:name,child:Text(name,overflow:TextOverflow.ellipsis,style:TextStyle(fontSize:12,color:p.text)))],onChanged:(v){if(v!=null)setState((){monitor=v;canvasTransform.value=Matrix4.identity();});}))),const SizedBox(width:8),Text('${mw.toInt()} × ${mh.toInt()}',style:TextStyle(color:p.foreground,fontSize:11)),const SizedBox(width:4),tool(Icons.settings_outlined,'Configurar monitor',changeMonitor)]),
      const SizedBox(height:8),SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[tool(Icons.open_with,'Mover tela',()=>setState(()=>panCanvas=true),selected:panCanvas),const SizedBox(width:4),tool(Icons.ads_click,'Editar widgets',()=>setState(()=>panCanvas=false),selected:!panCanvas),const SizedBox(width:4),tool(Icons.grid_on,'Mostrar grade',()=>setState(()=>showGrid=!showGrid),selected:showGrid),const SizedBox(width:4),tool(Icons.grid_4x4,'Encaixar em 24 px',()=>setState(()=>snap=!snap),selected:snap),const SizedBox(width:4),tool(Icons.visibility_outlined,'Prévia limpa',()=>setState(()=>cleanPreview=!cleanPreview),selected:cleanPreview),const SizedBox(width:8),if(!_mobile)...[tool(Icons.remove,'Diminuir zoom',()=>zoomBy(1/1.5)),const SizedBox(width:4),tool(Icons.add,'Aumentar zoom',()=>zoomBy(1.5)),const SizedBox(width:4)],tool(Icons.fit_screen_outlined,'Encaixar',()=>setState(()=>canvasTransform.value=Matrix4.identity()))]))
    ])),
    const SizedBox(height:8),
    Expanded(child:Container(clipBehavior:Clip.antiAlias,decoration:BoxDecoration(color:p.role('surface_container_lowest'),borderRadius:BorderRadius.circular(17),border:Border.all(color:p.border.withAlpha(130))),child:LayoutBuilder(builder:(_,box){_viewportSize=Size(box.maxWidth,box.maxHeight);final w=math.min(box.maxWidth,box.maxHeight*mw/mh);return _gestureViewport(w);}))),
    const SizedBox(height:8),
    Container(padding:const EdgeInsets.fromLTRB(10,6,6,8),decoration:BoxDecoration(color:p.panel,borderRadius:BorderRadius.circular(17)),child:Column(children:[
      Row(children:[Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(labels[selectedWidget]!,style:TextStyle(fontSize:14,fontWeight:FontWeight.w600,color:p.text),maxLines:1,overflow:TextOverflow.ellipsis),Text(map(profile[selectedWidget])['enable']==true?'Selecionado no desktop':'Escolha um widget',style:TextStyle(fontSize:11,color:p.foreground))])),tool(Icons.tune,'Configurar widget',()=>setState(()=>canvasOnly=false)),const SizedBox(width:4),tool(Icons.delete_outline,'Remover do canvas',()=>change(()=>ensure(profile,selectedWidget)['enable']=false))]),
      const SizedBox(height:8),Row(children:[btn('Widgets',()=>setState(()=>showMediaTray=false),primary:!showMediaTray,icon:Icons.widgets_outlined),const SizedBox(width:6),btn('Imagens',()=>setState(()=>showMediaTray=true),primary:showMediaTray,icon:Icons.image_outlined)]),const SizedBox(height:8),showMediaTray?mediaTray():widgetTray()
    ]))
  ]));
  List<Widget> widgetPage(){
    final e=ensure(profile,selectedWidget);final size=widgetSize(selectedWidget,e);
    void set(String field,dynamic v)=>change(()=>e[field]=v);
    return [
      card('Layout por monitor',[
        select('Monitor',monitor,monitorSizes.keys.toList(),(x)=>setState(()=>monitor=x)),
        const SizedBox(height:8),actions([btn('Configurar monitor',changeMonitor),btn(snap?'Grade 24 px: ligada':'Grade: livre',()=>setState(()=>snap=!snap))]),
        const SizedBox(height:8),Text('${mw.toInt()} × ${mh.toInt()} · ${path.isEmpty?'Rascunho sem wallpaper':baseName(path)}'),
        const SizedBox(height:8),canvas(),const SizedBox(height:8),btn('Editar diretamente na tela',()=>setState((){canvasOnly=true;panCanvas=false;canvasTransform.value=Matrix4.identity();}),primary:true,icon:Icons.open_in_full),const SizedBox(height:6),const Text('Segure um widget na biblioteca e solte sobre o desktop. Arraste para mover e use a alça para redimensionar.')
      ]),
      card('Widgets',[
        widgetTray(),const SizedBox(height:8),
        GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,childAspectRatio:3.0,crossAxisSpacing:6,mainAxisSpacing:6,children:[for(final k in widgetKeys)InkWell(onTap:()=>setState(()=>selectedWidget=k),child:Container(padding:const EdgeInsets.only(left:8),decoration:BoxDecoration(color:p.secondaryContainer,borderRadius:BorderRadius.circular(12),border:Border.all(color:selectedWidget==k?p.primary:p.border)),child:Row(children:[Expanded(child:Text(labels[k]!,style:const TextStyle(fontSize:12),maxLines:2)),Checkbox(value:map(profile[k])['enable']==true,activeColor:p.primary,onChanged:(v)=>change(()=>ensure(profile,k)['enable']=v??false))])))])
      ]),
      card(labels[selectedWidget]!,[
        toggle('Ativado',e['enable']==true,(v)=>set('enable',v)),
        range('Posição X',number(e['x'],24),0,mw,(v)=>set('x',v.round())),
        range('Posição Y',number(e['y'],60),0,mh,(v)=>set('y',v.round())),
        actions([btn('Frente',()=>change(()=>e['z']=profile.values.fold<double>(0,(a,b)=>math.max(a,number(map(b)['z'],0)))+1)),btn('Fundo',()=>change(()=>e['z']=profile.values.fold<double>(0,(a,b)=>math.min(a,number(map(b)['z'],0)))-1))]),
        if(selectedWidget.startsWith('imageCard'))...[
          range('Largura',size.width,90,mw,(v)=>set('cardWidth',v.round())),
          range('Altura',size.height,90,mh,(v)=>set('cardHeight',v.round()))
        ]else if(e.containsKey('size'))range('Tamanho',number(e['size'],180),24,math.min(mw,mh),(v)=>set('size',v.round())),
        if(e.containsKey('sizeMode'))select('Formato','${e['sizeMode']}', selectedWidget=='worldClock'?['2x2','4x1']:['1x1','1x2',if(!['calendar','userCard'].contains(selectedWidget))'1x3','2x2','2x3'],(v)=>set('sizeMode',v)),
        if(selectedWidget=='worldClock')range('Relógios',number(e['clockCount'],4),1,4,(v)=>set('clockCount',v.round())),
        if(e.containsKey('height'))range('Altura',number(e['height'],216),24,mh,(v)=>set('height',v.round())),
        if(e.containsKey('shape'))btn('Forma: ${e['shape']}',()=>task(()async{final v=await input('Nome da forma QML','${e['shape']}');if(v!=null)e['shape']=v;})),
        if(e.containsKey('ringSize'))range('Tamanho do anel',number(e['ringSize'],380),24,math.min(mw,mh),(v)=>set('ringSize',v.round())),
        if(e.containsKey('rotation'))range('Rotação',number(e['rotation'],0),-180,180,(v)=>set('rotation',v)),
        if(e.containsKey('vertical'))toggle('Vertical',e['vertical']==true,(v)=>set('vertical',v)),
        if(imageKeys.contains(selectedWidget))...[
          SizedBox(height:100,child:media('${e['path']??''}')),
          btn('Escolher imagem',()=>task(()async{final k=await chooseMedia();if(k!=null)e['path']=k;}))
        ],
        if(selectedWidget=='customText')btn('Editar texto',()=>task(()async{final value=await input('Texto','${e['content']??''}');if(value!=null)e['content']=value;})),
        const SizedBox(height:8),btn('Propriedades avançadas',()=>showExtra(selectedWidget)),
        if(monitor=='DP-2')toggle('Mostrar no menu do desktop',!(d.widgets['menuHidden'] as List? ?? []).contains(selectedWidget),(v)=>change((){final list=List<dynamic>.from(d.widgets['menuHidden'] as List? ?? []);list.remove(selectedWidget);if(!v)list.add(selectedWidget);d.widgets['menuHidden']=list;}))
      ])
    ];
  }
  Future<void> showExtra(String key)async{
    final fields=ensure(ensure(d.data,'widgetExtras'),id);
    final current=map(fields[key]);final base=map(d.widgets[key]);final merged=clone(base)..addAll(current);
    final edits=await showDialog<Json>(context:context,builder:(ctx)=>AlertDialog(title:Text('Propriedades · ${labels[key]}'),content:SizedBox(width:500,height:460,child:SingleChildScrollView(child:Column(children:[for(final entry in merged.entries.where((x)=>!localFields.contains(x.key))) _PropertyField(name:entry.key,value:entry.value,onChanged:(v)=>merged[entry.key]=v)]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,merged),child:const Text('Salvar'))]));
    if(edits!=null)change(()=>fields[key]={for(final e in edits.entries)if(!localFields.contains(e.key))e.key:e.value});
  }
  List<Json> leaves(Json n)=>n['t']=='split'?[...leaves(map(n['a'])),...leaves(map(n['b']))]:[n];
  Json transformLeaf(Json n,int target,Json Function(Json) f){
    if(n['t']!='split')return n['id']==target?f(n):n;
    return {...n,'a':transformLeaf(map(n['a']),target,f),'b':transformLeaf(map(n['b']),target,f)};
  }
  Json removeLeaf(Json n,int target){
    if(n['t']!='split')return n;
    final a=map(n['a']),b=map(n['b']);
    if(a['t']=='leaf'&&a['id']==target)return b;
    if(b['t']=='leaf'&&b['id']==target)return a;
    return {...n,'a':removeLeaf(a,target),'b':removeLeaf(b,target)};
  }
  void updateTree(Json n,{Json? extra}){final c=collage;c['tree']=jsonEncode(n);if(extra!=null)c.addAll(extra);d.putCollage(id,c);}
  void ratioAt(String route,double delta){final copy=tree;Json at=copy;for(final c in route.split('')){at=ensure(at,c);}at['r']=(number(at['r'],.5)+delta).clamp(.15,.85);change(()=>updateTree(copy));}
  Widget mosaic(Json n,{bool thumbnail=false,String route=''}){
    if(n['t']!='split'){
      final key=n['id'] is int?n['id'] as int:1;final src='${n['img']??''}';
      final tile=Container(clipBehavior:Clip.antiAlias,decoration:BoxDecoration(color:p.secondaryContainer,borderRadius:BorderRadius.circular(thumbnail?4:number(collage['radius'],30)/8),border:Border.all(color:!thumbnail&&key==leafId?p.primary:p.border,width:thumbnail?1:2)),child:Stack(fit:StackFit.expand,children:[if(!thumbnail)ClipRect(child:LayoutBuilder(builder:(_,box)=>Transform.translate(offset:Offset(number(n['cropPanX'],0)*box.maxWidth,number(n['cropPanY'],0)*box.maxHeight),child:Transform.scale(alignment:Alignment(number(n['cropX'],.5)*2-1,number(n['cropY'],.5)*2-1),scale:number(n['cropZoom'],1).clamp(.15,6).toDouble(),child:media(src.isEmpty?path:src))))),if(!thumbnail)Align(alignment:Alignment.center,child:Text('$key${key==collage['primaryId']?' ★':''}',style:const TextStyle(color:Colors.white,backgroundColor:Colors.black54)))]));
      if(thumbnail)return tile;
      return DragTarget<String>(onWillAcceptWithDetails:(v)=>v.data.startsWith('@media:'),onAcceptWithDetails:(v)=>change((){leafId=key;updateTree(transformLeaf(tree,key,(x)=>{...x,'img':v.data.substring(7)}));}),builder:(tileContext,c,r)=>GestureDetector(onTap:()=>setState(()=>leafId=key),onPanStart:(_)=>setState(()=>leafId=key),onPanUpdate:(e){final box=tileContext.findRenderObject();if(box is! RenderBox||box.size.isEmpty)return;final current=leaves(tree).firstWhere((x)=>x['id']==key,orElse:()=>n);change(()=>updateTree(transformLeaf(tree,key,(x)=>{...x,'cropPanX':(number(current['cropPanX'],0)+e.delta.dx/box.size.width).clamp(-20,20),'cropPanY':(number(current['cropPanY'],0)+e.delta.dy/box.size.height).clamp(-20,20)})));},child:tile));
    }
    final ratio=number(n['r'],.5).clamp(.15,.85).toDouble();final horizontal=n['d']=='v';
    return LayoutBuilder(builder:(context,box){final gap=thumbnail?2.0:math.max(10.0,number(collage['gap'],30)/8),length=horizontal?box.maxWidth:box.maxHeight;final separator=thumbnail?SizedBox(width:gap,height:gap):GestureDetector(behavior:HitTestBehavior.opaque,onPanUpdate:(e)=>ratioAt(route,(horizontal?e.delta.dx:e.delta.dy)/math.max(1,length-gap)),child:Container(width:horizontal?gap:null,height:horizontal?null:gap,color:p.border.withAlpha(90),alignment:Alignment.center,child:Icon(horizontal?Icons.drag_indicator:Icons.drag_handle,color:p.foreground,size:10)));
    return Flex(direction:horizontal?Axis.horizontal:Axis.vertical,children:[Expanded(flex:(ratio*1000).round(),child:mosaic(map(n['a']),thumbnail:thumbnail,route:'${route}a')),separator,Expanded(flex:((1-ratio)*1000).round(),child:mosaic(map(n['b']),thumbnail:thumbnail,route:'${route}b'))]);});
  }
  void preset(Json spec){
    int next=1;final old=leaves(tree);
    Json assign(Json n){if(n['t']=='split')return {...n,'a':assign(map(n['a'])),'b':assign(map(n['b']))};final i=next++;return i<=old.length?{...old[i-1],'id':i}:{'t':'leaf','id':i,'img':''};}
    final n=assign(spec);change((){leafId=1;updateTree(n,extra:{'primaryId':1,'nextId':next,'enable':true});});
  }
  List<Widget> ratioControls(Json n,[String key='']){
    if(n['t']!='split')return [];
    return [range('Divisão ${key.isEmpty?'principal':key}',number(n['r'],.5),.15,.85,(v)=>change((){final copy=tree;Json at=copy;for(final c in key.split('')){at=ensure(at,c);}at['r']=v;updateTree(copy);})),...ratioControls(map(n['a']),'${key}a'),...ratioControls(map(n['b']),'${key}b')];
  }
  List<Widget> collagePage(){
    final c=collage,n=tree,all=leaves(n);
    final leaf=all.firstWhere((x)=>x['id']==leafId,orElse:()=>all.first);
    final current=leaf['id'] is int?leaf['id'] as int:1;
    void set(String k,dynamic v)=>change((){c[k]=v;d.putCollage(id,c);});
    void leafSet(String k,dynamic v)=>change(()=>updateTree(transformLeaf(n,current,(x)=>{...x,k:v})));
    void split(String direction){if(all.length>=6)return;final next=number(c['nextId'],2).toInt();change((){updateTree(transformLeaf(n,current,(x)=>{'t':'split','d':direction,'r':.5,'a':x,'b':{'t':'leaf','id':next,'img':x['img']??''}}),extra:{'nextId':next+1});leafId=next;});}
    return [
      card('Mosaico do tema',[
        toggle('Ativar mosaico',c['enable']==true,(v)=>set('enable',v)),
        AspectRatio(aspectRatio:mw/mh,child:Container(color:p.background,padding:EdgeInsets.all(number(c['margin'],30)/8),child:mosaic(n))),
        const SizedBox(height:8),const Text('Arraste as divisórias para mudar o tamanho e as imagens para preencher os cartões.'),mediaTray(),
        range('Espaçamento',number(c['gap'],30),0,100,(v)=>set('gap',v.round())),
        range('Margem',number(c['margin'],30),0,100,(v)=>set('margin',v.round())),
        range('Arredondamento',number(c['radius'],30),0,100,(v)=>set('radius',v.round())),
        ...ratioControls(n),
        actions([btn('Dividir vertical',all.length>=6?null:()=>split('v')),btn('Dividir horizontal',all.length>=6?null:()=>split('h')),btn('Remover',all.length<=1?null:()=>change((){final next=removeLeaf(n,current);leafId=leaves(next).first['id'] as int;updateTree(next,extra:{if(c['primaryId']==current)'primaryId':leafId});})),btn('Resetar',()=>change((){d.putCollage(id,blankCollage());leafId=1;}))]),
        const SizedBox(height:8),Text('Peça $current · ${all.length}/6'),
        actions([btn('Imagem da peça',()=>task(()async{final k=await chooseMedia();if(k!=null)leafSet('img',k);})),btn('Principal',()=>set('primaryId',current),primary:c['primaryId']==current)]),
        range('Zoom',number(leaf['cropZoom'],1),.15,6,(v)=>leafSet('cropZoom',v)),
        range('Centro X',number(leaf['cropX'],.5),0,1,(v)=>leafSet('cropX',v)),
        range('Centro Y',number(leaf['cropY'],.5),0,1,(v)=>leafSet('cropY',v)),
        range('Deslocamento X',number(leaf['cropPanX'],0),-20,20,(v)=>leafSet('cropPanX',v)),
        range('Deslocamento Y',number(leaf['cropPanY'],0),-20,20,(v)=>leafSet('cropPanY',v)),
      ]),
      card('Layouts de mosaico',[
        GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:3,childAspectRatio:1.6,crossAxisSpacing:8,mainAxisSpacing:8,children:[for(final e in map(d.data['presets']).entries)InkWell(onTap:()=>preset(map(e.value)),child:Column(children:[Expanded(child:mosaic(map(e.value),thumbnail:true)),Text(e.key,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10))]))])
      ])
    ];
  }
  List<Widget> terminalPage(){
    final profiles=ensure(d.terminal,'profiles');
    final key=terminalId??id;
    final entry=key==id?d.terminalProfile(id,scheme,widget.mode):ensure(profiles,key);
    final colors=ensure(entry,'colors');
    Color c(String field){final h=colors[field];return h is String&&hexPattern.hasMatch(h)?color(h):p.text;}
    final fg=c('foreground'),bg=c('background');
    return [
      card('Temas do terminal Kitty',[
        select('Perfil',key,profiles.keys.toList(),(v)=>setState(()=>terminalId=v)),
        const SizedBox(height:8),actions([btn('Perfil deste tema',()=>setState(()=>terminalId=id),primary:key==id),btn('Novo perfil',()=>task(()async{final name=await input('Nome do novo perfil','');if(name==null)return;final slug=schemeId(name);if(profiles.containsKey(slug))throw const FormatException('Perfil já existe.');profiles[slug]=clone(d.terminalProfile(id,scheme,widget.mode))..['name']=name;terminalId=slug;})),btn('Renomear',()=>task(()async{final v=await input('Nome do perfil','${entry['name']}');if(v!=null&&v.trim().isNotEmpty)entry['name']=v.trim();}))]),
        toggle('Usar cores do desktop',d.terminal['desktopMode']==true,(v)=>change(()=>d.terminal['desktopMode']=v)),
        Container(height:180,clipBehavior:Clip.antiAlias,decoration:BoxDecoration(color:bg,borderRadius:BorderRadius.circular(12)),child:Stack(fit:StackFit.expand,children:[if('${entry['cover']??''}'.isNotEmpty)Opacity(opacity:.22,child:media('${entry['cover']}')),Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('~  ❯ fastfetch',style:TextStyle(fontFamily:'monospace',fontSize:14,color:c('cursor'))),Text('Arch Linux / Kitty\nHyprland · end4-pC\nCPU     ████████░░\nRAM     █████░░░░░',style:TextStyle(fontFamily:'monospace',fontSize:13,color:fg)),const Spacer(),Row(children:[for(var i=0;i<8;i++)Expanded(child:Container(height:14,color:c('color$i')))]),Row(children:[for(var i=8;i<16;i++)Expanded(child:Container(height:14,color:c('color$i')))])]))])),
        const SizedBox(height:8),actions([btn('Capa',()=>task(()async{final k=await chooseMedia();if(k!=null)entry['cover']=k;})),btn('Remover capa',()=>change(()=>entry['cover']='')),btn('Gerar da paleta do desktop',()=>change((){final s=map(scheme[widget.mode]);colors.addAll({'background':s['surface'],'foreground':s['on_surface'],'cursor':accent(scheme,widget.mode,'primary'),'selection_background':accent(scheme,widget.mode,'secondary'),'selection_foreground':s['on_accent'],for(var i=0;i<16;i++)'color$i':(s['term'] as List)[i]});})),btn('Gerar pela capa',()=>task(()async{
          final cover='${entry['cover']??''}';if(cover.isEmpty)throw const FormatException('Escolha uma capa primeiro.');
          final local=d.localPath(cover);final asset=map(d.media[cover])['preview'];
          final bytes=local!=null?await File(local).readAsBytes():asset is String?(await rootBundle.load(asset)).buffer.asUint8List():throw const FormatException('Capa original indisponível no celular. Importe a imagem.');
          final proposed=await kittyPaletteFromImage(bytes);
          if(!mounted)return;
          final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Prévia da paleta da capa'),content:Wrap(spacing:6,runSpacing:6,children:[for(final v in proposed.values)Container(width:36,height:36,decoration:BoxDecoration(color:color(v as String),borderRadius:BorderRadius.circular(8)))]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Usar cores'))]));if(ok==true)colors.addAll(proposed);
        })),btn('Vincular ao tema atual',()=>change((){profiles[id]=clone(entry);d.terminal['active']=id;terminalId=id;}),primary:true)])
      ]),
      card('Cores do terminal',[
        for(final f in terminalFields)ListTile(dense:true,contentPadding:EdgeInsets.zero,leading:Container(width:36,height:36,decoration:BoxDecoration(color:c(f),borderRadius:BorderRadius.circular(12),border:Border.all(color:p.border))),title:Text(switch(f){'background'=>'Fundo','foreground'=>'Texto','cursor'=>'Cursor','selection_background'=>'Seleção','selection_foreground'=>'Texto selecionado',_=>'ANSI ${f.substring(5)}'}),subtitle:Text('${colors[f]??''}'),trailing:const Icon(Icons.edit_outlined,size:18),onTap:()=>task(()async{final v=await input('Cor HEX','${colors[f]??'#ffffff'}');if(v==null)return;final h=v.startsWith('#')?v:'#$v';if(!hexPattern.hasMatch(h))throw const FormatException('HEX inválido');colors[f]=h.toUpperCase();}))
      ])
    ];
  }
  List<Widget> imagePage(){
    final images=ensure(ensure(d.data,'themeImages'),id);
    return [card('Imagens do tema',[
      for(final e in {'icon':'Ícone da sidebar','card':'Cartão da sidebar','fastfetch':'Imagem Fastfetch'}.entries)...[
        Text(e.value),const SizedBox(height:6),SizedBox(height:150,child:ClipRRect(borderRadius:BorderRadius.circular(17),child:media('${images[e.key]??''}'))),
        actions([btn('Escolher',()=>task(()async{final k=await chooseMedia();if(k!=null)images[e.key]=k;})),btn('Remover',()=>change(()=>images.remove(e.key)))]),const SizedBox(height:12)
      ]
    ])];
  }
  List<Widget> appearancePage(){
    final contrast=d.contrast(id),appearance=ensure(d.data,'appearance'),transparency=ensure(appearance,'transparency'),bg=ensure(d.data,'background');
    void setContrast(String k,dynamic v)=>change(()=>contrast[k]=v);
    return [
      card('Contraste do tema',[
        toggle('Automático',contrast['automatic']!=false,(v)=>setContrast('automatic',v)),
        range('Opacidade',number(contrast['opacity'],70),35,100,(v)=>change((){contrast['opacity']=v.round();contrast['automatic']=false;contrast['preset']='custom';})),
        range('Força do texto',number(contrast['text'],85),0,100,(v)=>change((){contrast['text']=v.round();contrast['automatic']=false;contrast['preset']='custom';})),
        actions([for(final name in ['suave','medio','forte','custom'])btn(name,()=>change((){contrast['preset']=name;contrast['automatic']=false;final values={'suave':[55,65],'medio':[72,82],'forte':[92,100]}[name];if(values!=null){contrast['opacity']=values[0];contrast['text']=values[1];}}),primary:contrast['preset']==name)])
      ]),
      card('Aparência global',[
        toggle('Transparência',transparency['enable']==true,(v)=>change(()=>transparency['enable']=v)),
        toggle('Transparência automática',transparency['automatic']==true,(v)=>change(()=>transparency['automatic']=v)),
        range('Transparência do fundo',number(transparency['backgroundTransparency'],.2),0,1,(v)=>change(()=>transparency['backgroundTransparency']=v)),
        range('Transparência do conteúdo',number(transparency['contentTransparency'],.2),0,1,(v)=>change(()=>transparency['contentTransparency']=v)),
        toggle('Tintura extra',appearance['extraBackgroundTint']==true,(v)=>change(()=>appearance['extraBackgroundTint']=v)),
        toggle('Desfoque',bg['showBlur']==true,(v)=>change(()=>bg['showBlur']=v)),
        range('Raio de desfoque',number(bg['blurRadius'],32),0,100,(v)=>change(()=>bg['blurRadius']=v)),
        toggle('Grade',bg['showGrid']==true,(v)=>change(()=>bg['showGrid']=v)),
        toggle('Guias de encaixe',bg['showSnapLines']==true,(v)=>change(()=>bg['showSnapLines']=v))
      ])
    ];
  }
  List<Widget> exportPage()=>[
    card('Exportar tema',[
      Text('Tema: ${scheme['name']} · ${d.wallpapers(id).length} wallpapers'),
      const SizedBox(height:8),const Text('O esquema simples usa o JSON original. O pacote completo inclui perfis, layouts, mosaico, imagens e os arquivos novos selecionados no celular. Mídias já existentes no PC mantêm seus caminhos.'),
      const SizedBox(height:12),actions([
        btn('Exportar esquema',()=>task(()async{await d.exportFile('$id.json',scheme);})),
        btn('Exportar completo',()=>task(()async{if(path.isEmpty)throw const FormatException('Vincule um wallpaper antes de exportar o layout.');await d.exportFile('$id-mobile.json',await d.bundle(id,scheme,widget.mode));}),primary:true),
        btn('Importar pacote',()=>task(()async{
          final bundle=await d.pickBundle();if(bundle==null||!mounted)return;
          final key=bundle['id'] as String;
          if(builtins.contains(key))throw const FormatException('ID de tema interno.');
          if(widget.store.themes.containsKey(key)){
            final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Substituir tema?'),content:Text('O tema $key será atualizado. O esquema de cores anterior fica no backup local.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancelar')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Importar'))]));if(ok!=true)return;
          }
          await d.importBundle(bundle);await widget.store.save(key,map(bundle['scheme']));terminalId=key;leafId=1;message('Pacote importado.');
        })),
        btn('Salvar localmente',()=>task(()async{message('Tema salvo.');}))
      ])
    ])
  ];
}
// Editable advanced values: preserve the original type and nested objects.
class _PropertyField extends StatelessWidget{
  const _PropertyField({required this.name,required this.value,required this.onChanged});
  final String name;final dynamic value;final ValueChanged<dynamic> onChanged;
  @override Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(bottom:8),child:TextFormField(initialValue:value is String?value:jsonEncode(value),decoration:InputDecoration(labelText:name,border:const OutlineInputBorder()),maxLines:value is Map||value is List?3:1,onChanged:(s){if(value is String){onChanged(s);return;}try{final v=jsonDecode(s);if(value is bool&&v is bool||value is num&&v is num||value is Map&&v is Map||value is List&&v is List)onChanged(v);}catch(_){}}));
}

class _CanvasGrid extends CustomPainter{final double step;final Color color;_CanvasGrid({required this.step,required this.color});@override void paint(Canvas c,Size s){if(step<=0)return;final gap=step*math.max(1,(6/step).ceil());final p=Paint()..color=color..strokeWidth=.55;final r=math.max(.7,math.min(2.5,step*5/24));for(double x=0;x<s.width;x+=gap){for(double y=0;y<s.height;y+=gap){c.drawLine(Offset(x-r,y),Offset(x+r,y),p);c.drawLine(Offset(x,y-r),Offset(x,y+r),p);}}p.color=color.withAlpha(90);c.drawLine(Offset(s.width/2,0),Offset(s.width/2,s.height),p);c.drawLine(Offset(0,s.height/2),Offset(s.width,s.height/2),p);}@override bool shouldRepaint(covariant _CanvasGrid old)=>old.step!=step||old.color!=color;}
