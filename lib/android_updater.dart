import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

const _repo='pedrogonzalez-png/editor-temas-mobile';
const _assetName='EditorTemasMobile-android-arm64.apk';
const _bridge=MethodChannel('com.end4local.editor_temas_mobile/update');
class UpdateFailure implements Exception {
  final String message;
  const UpdateFailure(this.message);
}
class AndroidRelease {
  final int build, assetId, size;
  final String digest, name;
  const AndroidRelease(this.build,this.assetId,this.size,this.digest,this.name);
}
class AndroidUpdater {
  Future<String?> token()=>_bridge.invokeMethod<String>('readToken');
  Future<int> installedBuild()async=>(await _bridge.invokeMethod<int>('installedBuild'))??0;
  Future<void> disconnect()=>_bridge.invokeMethod<void>('deleteToken');
  Future<HttpClientRequest> _request(HttpClient client,Uri uri,String token,String accept)async {
    if(uri.scheme!='https')throw const UpdateFailure('Conexão de atualização inválida.');
    final req=await client.getUrl(uri).timeout(const Duration(seconds:20));
    req.followRedirects=false;
    req.headers.set('Accept',accept);
    req.headers.set('User-Agent','EditorTemasMobile');
    if(uri.host=='api.github.com'){
      req.headers.set('Authorization','Bearer $token');
      req.headers.set('X-GitHub-Api-Version','2022-11-28');
    }
    return req;
  }
  Future<Map<String,dynamic>?> _json(String path,String token,{bool allowMissing=false})async {
    final client=HttpClient()..connectionTimeout=const Duration(seconds:15);
    try{
      final req=await _request(client,Uri.https('api.github.com',path),token,'application/vnd.github+json');
      final res=await req.close().timeout(const Duration(seconds:25));
      if(res.statusCode==404&&allowMissing)return null;
      if(res.statusCode==401||res.statusCode==403||res.statusCode==404)throw const UpdateFailure('Sem acesso ao repositório. Confira as permissões do token.');
      if(res.statusCode!=200)throw UpdateFailure('GitHub indisponível (HTTP ${res.statusCode}).');
      return jsonDecode(await utf8.decoder.bind(res).join().timeout(const Duration(seconds:25))) as Map<String,dynamic>;
    }finally{client.close(force:true);}
  }
  Future<void> connect(String value)async{
    final t=value.trim();
    if(t.isEmpty)throw const UpdateFailure('Informe o token de leitura.');
    await _json('/repos/$_repo',t);
    await _bridge.invokeMethod<void>('saveToken',t);
  }
  Future<AndroidRelease?> check()async {
    final t=await token();if(t==null||t.isEmpty)return null;
    final release=await _json('/repos/$_repo/releases/latest',t,allowMissing:true);
    if(release==null)return null;
    final match=RegExp(r'^android-(\d+)$').firstMatch('${release['tag_name']}');
    if(match==null)return null;
    final build=int.parse(match.group(1)!);
    if(build<=await installedBuild())return null;
    for(final asset in (release['assets'] as List? ?? const [])){
      if(asset is! Map||asset['name']!=_assetName)continue;
      final digest='${asset['digest']??''}';
      if(!RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(digest))throw const UpdateFailure('A versão não possui SHA-256 verificável.');
      final size=asset['size'],assetId=asset['id'];
      if(size is! int||size<=0||size>300*1024*1024||assetId is! int)throw const UpdateFailure('Arquivo de atualização inválido.');
      return AndroidRelease(build,assetId,size,digest.substring(7).toLowerCase(),'${release['name']??release['tag_name']}');
    }
    return null;
  }
  Future<bool> _valid(File file,AndroidRelease release)async{
    if(!await file.exists()||await file.length()!=release.size)return false;
    return (await sha256.bind(file.openRead()).first).toString()==release.digest;
  }
  Future<File> download(AndroidRelease release,ValueChanged<double> progress)async{
    final t=await token();if(t==null)throw const UpdateFailure('Conecte o GitHub primeiro.');
    final root=await getTemporaryDirectory();
    final dir=await Directory('${root.path}/updates').create(recursive:true);
    final file=File('${dir.path}/update-${release.build}.apk');
    if(await _valid(file,release)){progress(1);return file;}
    final partial=File('${file.path}.part');
    final client=HttpClient()..connectionTimeout=const Duration(seconds:20);
    IOSink? sink;
    try{
      var uri=Uri.https('api.github.com','/repos/$_repo/releases/assets/${release.assetId}');
      HttpClientResponse? res;
      for(var i=0;i<6;i++){
        final req=await _request(client,uri,t,'application/octet-stream');
        final response=await req.close().timeout(const Duration(seconds:40));
        if([301,302,303,307,308].contains(response.statusCode)){
          final location=response.headers.value('location');
          await response.drain<void>().timeout(const Duration(seconds:15));
          if(location==null)throw const UpdateFailure('Redirecionamento inválido.');
          uri=uri.resolve(location);
          if(uri.scheme!='https'||!(uri.host=='api.github.com'||uri.host=='github.com'||uri.host.endsWith('.githubusercontent.com')))throw const UpdateFailure('Servidor de download não autorizado.');
          continue;
        }
        res=response;break;
      }
      if(res==null||res.statusCode!=200)throw const UpdateFailure('Não foi possível baixar o APK.');
      sink=partial.openWrite();var received=0;
      await for(final chunk in res.timeout(const Duration(seconds:60))){
        received+=chunk.length;
        if(received>release.size)throw const UpdateFailure('Tamanho do APK incorreto.');
        sink.add(chunk);progress(received/release.size);
      }
      await sink.close();sink=null;
      if(!await _valid(partial,release))throw const UpdateFailure('O APK não passou na verificação SHA-256.');
      if(await file.exists())await file.delete();
      await partial.rename(file.path);return file;
    }finally{
      client.close(force:true);
      if(sink!=null)await sink.close();
      if(await partial.exists())await partial.delete();
    }
  }
  Future<String> install(File apk)=>_bridge.invokeMethod<String>('installApk',apk.path).then((v)=>v??'error');
}

class UpdateButton extends StatefulWidget {
  const UpdateButton({super.key});
  @override State<UpdateButton> createState()=>_UpdateButtonState();
}
class _UpdateButtonState extends State<UpdateButton> with WidgetsBindingObserver {
  final updater=AndroidUpdater();
  AndroidRelease? available;
  bool checking=false, panelOpen=false;
  int? notified;
  Timer? timer;
  @override void initState(){
    super.initState();WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_)=>refresh());
    timer=Timer.periodic(const Duration(minutes:30),(_){if(WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed)refresh();});
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state){if(state==AppLifecycleState.resumed&&!panelOpen)refresh();}
  @override void dispose(){timer?.cancel();WidgetsBinding.instance.removeObserver(this);super.dispose();}
  Future<void> refresh()async{
    if(!mounted||checking||panelOpen)return;checking=true;
    try{
      final release=await updater.check();
      if(!mounted)return;
      setState(()=>available=release);
      if(release!=null&&notified!=release.build&&ModalRoute.of(context)?.isCurrent==true){
        notified=release.build;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Nova versão: ${release.name}'),action:SnackBarAction(label:'Atualizar',onPressed:open)));
      }
    }catch(_){/* A falha de rede não interrompe a edição. */}
    finally{checking=false;}
  }
  Future<void> open()async{
    if(panelOpen)return;panelOpen=true;
    try{await showDialog<void>(context:context,barrierDismissible:false,builder:(_)=>_UpdatePanel(updater:updater,initial:available));}
    finally{panelOpen=false;if(mounted)refresh();}
  }
  @override Widget build(BuildContext context)=>IconButton(
    tooltip:available==null?'Atualizações':'Nova versão disponível',
    onPressed:open,
    icon:Badge(isLabelVisible:available!=null,child:const Icon(Icons.system_update_alt)),
  );
}
class _UpdatePanel extends StatefulWidget{
  final AndroidUpdater updater;final AndroidRelease? initial;
  const _UpdatePanel({required this.updater,required this.initial});
  @override State<_UpdatePanel> createState()=>_UpdatePanelState();
}
class _UpdatePanelState extends State<_UpdatePanel>{
  AndroidUpdater get u=>widget.updater;
  final input=TextEditingController();
  AndroidRelease? release;
  bool busy=true,connected=false;double? progress;String info='';
  @override void initState(){super.initState();release=widget.initial;initialize();}
  @override void dispose(){input.dispose();super.dispose();}
  Future<void> initialize()async{
    try{connected=(await u.token())?.isNotEmpty==true;if(connected)release=await u.check();}
    catch(e){info=e is UpdateFailure?e.message:'Não foi possível consultar o GitHub.';}
    if(mounted)setState(()=>busy=false);
  }
  Future<void> task(Future<void> Function() fn)async{
    if(busy)return;setState((){busy=true;info='';progress=null;});
    try{await fn();}catch(e){if(mounted)setState(()=>info=e is UpdateFailure?e.message:e is PlatformException?(e.message??'Erro do Android.'):'Falha de rede ou instalação. Tente novamente.');}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> check()async{release=await u.check();if(mounted)setState(()=>info=release==null?'Nenhuma atualização Android disponível.':'');}
  @override Widget build(BuildContext context)=>PopScope(canPop:!busy,child:AlertDialog(
    title:const Text('Atualizações'),
    content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(!connected)...[
        const Text('Conecte uma vez o GitHub com um token fine-grained, somente deste repositório, permissão Contents: Read-only. O token fica protegido no Android, não no APK.'),
        const SizedBox(height:12),
        TextField(controller:input,obscureText:true,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Token de leitura')),
        const SizedBox(height:8),
        FilledButton(onPressed:busy?null:()=>task(()async{await u.connect(input.text);input.clear();connected=true;await check();}),child:const Text('Conectar')),
      ]else...[
        const Text('Consulta automática ao abrir e enquanto o app estiver em uso.'),
        const SizedBox(height:8),
        if(release!=null)...[
          Text(release!.name,style:Theme.of(context).textTheme.titleMedium),
          Text('Build ${release!.build} · ${(release!.size/1048576).toStringAsFixed(1)} MB'),
          FilledButton.icon(onPressed:busy?null:()=>task(()async{
            final apk=await u.download(release!, (v){if(mounted)setState(()=>progress=v);});
            final result=await u.install(apk);
            if(mounted)setState(()=>info=result=='permission'?'Permita instalar apps desta fonte nas configurações e toque novamente em Baixar e instalar.':'Confirme a instalação na tela do Android.');
          }),icon:const Icon(Icons.download),label:const Text('Baixar e instalar')),
        ],
        OutlinedButton(onPressed:busy?null:()=>task(check),child:const Text('Verificar agora')),
        TextButton(onPressed:busy?null:()=>task(()async{await u.disconnect();connected=false;release=null;input.clear();}),child:const Text('Desconectar GitHub')),
      ],
      if(busy)LinearProgressIndicator(value:progress),
      if(progress!=null)Text('${(progress!*100).round()}%'),
      if(info.isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(info)),
    ])),
    actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(context),child:const Text('Fechar'))],
  ));
}
