#!/usr/bin/env python3
"""Import a mobile theme into end4-pC; dry run unless --apply."""
import argparse, base64, copy, datetime, io, json, os, re, shutil, tempfile
from pathlib import Path

HEX=re.compile(r'^#[0-9a-fA-F]{6}$')
ID=re.compile(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,80}$')
MEDIA=re.compile(r'^@mobile/([A-Za-z0-9_.-]+\.(?:png|jpg|jpeg|webp|mp4|webm|mkv|mov))$',re.I)
WIDGETS='clock weather calendar worldClock media visualizer resources userCard todo notes timers images customImage imageCard imageCard2 imageCard3 imageCard4 imageCard5 imageCard6 sticker customText'.split()
LAYOUT='enable placementStrategy x y z sizeMode size cardWidth cardHeight height width shape rotation vertical ringSize'.split()
LOCAL=LAYOUT+['path','fontSize','clockCount','content']
SURFACE='surface_dim surface surface_bright surface_container_lowest surface_container_low surface_container surface_container_high surface_container_highest on_surface on_surface_variant outline outline_variant error on_accent'.split()
TERMINAL=['background','foreground','cursor','selection_background','selection_foreground']+[f'color{i}' for i in range(16)]

def obj(x):
    if not isinstance(x,dict):raise ValueError('Esperado objeto JSON.')
    return x
def validate_scheme(s):
    obj(s)
    if not isinstance(s.get('name'),str) or not s['name'].strip():raise ValueError('Nome inválido.')
    for mode in ['dark','light']:
        b=obj(s[mode]); a=obj(b['accents'])
        for k in SURFACE:
            if not isinstance(b.get(k),str) or not HEX.fullmatch(b[k]):raise ValueError(f'{mode}.{k} inválido.')
        if not all(isinstance(v,str) and HEX.fullmatch(v) for v in a.values()):raise ValueError('Acentos inválidos.')
        if any(s['defaults'].get(slot) not in a for slot in ['primary','secondary','tertiary']):raise ValueError('Defaults inválidos.')
        t=b['term']
        if not isinstance(t,list) or len(t)!=16 or not all(isinstance(v,str) and HEX.fullmatch(v) for v in t):raise ValueError('ANSI inválido.')
def read(path,default=None):
    if path.exists():return obj(json.loads(path.read_text()))
    return copy.deepcopy(default if default is not None else {})
def merge_known(target,patch):
    for k,v in patch.items():
        if k not in target:continue
        old=target[k]
        if isinstance(old,dict) and isinstance(v,dict):merge_known(old,v)
        elif type(old)==type(v) or (type(old) in (float,int) and type(v) in (float,int)):target[k]=v
def atomic(path,data):
    path.parent.mkdir(parents=True,exist_ok=True)
    fd,tmp=tempfile.mkstemp(prefix='.mobile-',dir=path.parent)
    try:
        with os.fdopen(fd,'wb') as f:f.write(data);f.flush();os.fsync(f.fileno())
        os.replace(tmp,path)
    finally:
        if os.path.exists(tmp):os.unlink(tmp)
def jb(data):return (json.dumps(data,ensure_ascii=False,indent=2,allow_nan=False)+'\n').encode()
def run(args):
    source=Path(args.file).expanduser()
    if source.stat().st_size>120*1024*1024:raise ValueError('Pacote maior que 120 MiB.')
    b=obj(json.loads(source.read_text()))
    if b.get('format')!='end4-mobile-theme' or b.get('version')!=1:raise ValueError('Formato não suportado.')
    key=b['id']
    if not isinstance(key,str) or not ID.fullmatch(key):raise ValueError('ID inválido.')
    if key in {'catppuccin','dracula','everforest','gruvbox','nord','onedark','rosepine','tokyonight'}:raise ValueError('ID de tema interno.')
    validate_scheme(b['scheme'])
    home=Path.home()
    cfg=Path(os.environ.get('XDG_CONFIG_HOME',home/'.config'))/'illogical-impulse'
    if not (cfg/'config.json').is_file():raise ValueError('Configuração do end4-pC não encontrada.')
    assetroot=home/'.local/share/end4-mobile/themes'/key
    writes={}
    replacements={};size=0
    for ref,encoded in obj(b.get('media',{})).items():
        match=MEDIA.fullmatch(ref)
        if not match or not isinstance(encoded,str):raise ValueError('Referência de mídia inválida.')
        payload=base64.b64decode(encoded,validate=True);size+=len(payload)
        if size>80*1024*1024:raise ValueError('Limite de mídia excedido.')
        dest=assetroot/match.group(1)
        replacements[ref]=str(dest);writes[dest]=payload
    def translate(value):
        if isinstance(value,str):
            if value.startswith('@mobile/'):
                if value not in replacements:raise ValueError('Mídia faltando: '+value)
                return replacements[value]
            if value.startswith('{'):
                try:decoded=json.loads(value)
                except json.JSONDecodeError:return value
                if isinstance(decoded,dict):return json.dumps(translate(decoded),ensure_ascii=False,separators=(',',':'))
            return value
        if isinstance(value,dict):return {translate(k):translate(v) for k,v in value.items()}
        if isinstance(value,list):return [translate(v) for v in value]
        return value
    b=translate(b);b.pop('media',None)
    config=read(cfg/'config.json')
    schemefile=cfg/'schemes'/f'{key}.json'
    writes[schemefile]=jb(b['scheme'])
    links=read(cfg/'wallpaper-scheme-links.json',{'version':1,'wallpapers':{}})
    wall=obj(b.get('wallpapers',{}))
    for path,value in wall.items():
        if value!=key or not Path(path).is_absolute():raise ValueError('Vínculo de wallpaper inválido.')
        if path.startswith('/dev/') or path.startswith('/proc/') or path.startswith('/sys/'):raise ValueError('Caminho de wallpaper inválido.')
    links.setdefault('wallpapers',{}).update(wall)
    writes[cfg/'wallpaper-scheme-links.json']=jb(links)
    layouts=read(cfg/'wallpaper_widget_layouts.json',{'version':1,'profiles':{}})
    def filtered_layout(entry,fields):
        return {w:{k:v for k,v in obj(e).items() if k in fields and type(v) in (str,bool,int,float)} for w,e in obj(entry).items() if w in WIDGETS}
    for path,entry in obj(b.get('layouts',{})).items():
        if path not in wall:raise ValueError('Layout sem vínculo.')
        target=layouts.setdefault('profiles',{}).setdefault(path,{})
        for w,e in filtered_layout(entry,LAYOUT+['path']).items():target.setdefault(w,{}).update(e)
    for path,monitors in obj(b.get('monitorProfiles',{})).items():
        if path not in wall:raise ValueError('Layout independente sem vínculo.')
        for monitor,entry in obj(monitors).items():
            if not ID.fullmatch(monitor) or monitor=='DP-2':raise ValueError('Monitor inválido.')
            target=layouts.setdefault('monitorProfiles',{}).setdefault(path,{}).setdefault(monitor,{})
            for w,e in filtered_layout(entry,LOCAL).items():target.setdefault(w,{}).update(e)
    writes[cfg/'wallpaper_widget_layouts.json']=jb(layouts)
    t=obj(b.get('terminal',{}))
    if t:
        colors=obj(t['colors'])
        if any(not isinstance(colors.get(k),str) or not HEX.fullmatch(colors[k]) for k in TERMINAL):raise ValueError('Perfil Kitty inválido.')
        if not isinstance(t.get('name'),str) or not isinstance(t.get('cover',''),str):raise ValueError('Perfil Kitty inválido.')
        term=read(cfg/'terminal-theme-profiles.json',{'version':1,'active':'','profiles':{},'desktopMode':False})
        term.setdefault('profiles',{})[key]=t
        if args.activate:
            term['active']=key
            if isinstance(b.get('desktopMode'),bool):term['desktopMode']=b['desktopMode']
        writes[cfg/'terminal-theme-profiles.json']=jb(term)
    contrast=obj(b.get('contrast',{}))
    if contrast:
        ct=read(cfg/'theme-contrast.json',{'version':1,'schemes':{}})
        ct.setdefault('schemes',{})[key]={k:v for k,v in contrast.items() if k in ['automatic','opacity','text','preset']}
        writes[cfg/'theme-contrast.json']=jb(ct)
    bg=config.setdefault('background',{})
    c=obj(b.get('collage',{}))
    if c:
        ids=set()
        def check_tree(n,depth=0):
            if depth>6:raise ValueError('Árvore muito profunda.')
            n=obj(n)
            if n.get('t')=='leaf':
                i=n.get('id')
                if type(i)!=int or i<1 or i in ids:raise ValueError('ID de peça inválido.')
                ids.add(i)
            elif n.get('t')=='split' and n.get('d') in ['v','h'] and type(n.get('r')) in (int,float) and .15<=n['r']<=.85:
                check_tree(n['a'],depth+1);check_tree(n['b'],depth+1)
            else:raise ValueError('Árvore de mosaico inválida.')
        check_tree(json.loads(c['tree']))
        if len(ids)>6 or c.get('primaryId') not in ids:raise ValueError('Mosaico inválido.')
        if type(c.get('nextId'))!=int or c['nextId']<=max(ids):raise ValueError('nextId inválido.')
        active=bg.setdefault('collage',{})
        profiles=json.loads(active.get('themeProfiles','{}'))
        profiles[key]={k:v for k,v in c.items() if k in ['enable','gap','margin','radius','primaryId','nextId','tree']}
        active['themeProfiles']=json.dumps(profiles,ensure_ascii=False,separators=(',',':'))
        if args.activate:active.update(profiles[key])
    if args.activate:
        # These are global properties in the original system; apply only on request.
        appearance=config.setdefault('appearance',{})
        merge_known(appearance,{k:v for k,v in obj(b.get('appearance',{})).items() if k in ['transparency','uiBackground','extraBackgroundTint']})
        merge_known(bg,{k:v for k,v in obj(b.get('background',{})).items() if k in ['blurRadius','showBlur','showGrid','showSnapLines','widgetsLocked']})
        palette=appearance.setdefault('palette',{})
        palette['namedScheme']=key
        palette['namedSchemePrimary']=''
        palette['namedSchemeSecondary']=''
        selected=b.get('selectedWallpaper','')
        if selected in wall:
            bg['wallpaperPath']=selected
            w=bg.setdefault('widgets',{})
            for name,fields in obj(b.get('layouts',{})).get(selected,{}).items():
                if name in WIDGETS and name in w:merge_known(w[name],obj(fields))
        for name,fields in obj(b.get('widgetExtras',{})).items():
            if name in WIDGETS and name in bg.get('widgets',{}):merge_known(bg['widgets'][name],obj(fields))
        if isinstance(b.get('menuHidden'),list):bg.setdefault('widgets',{})['menuHidden']=[v for v in b['menuHidden'] if v in WIDGETS]
    writes[cfg/'config.json']=jb(config)
    # Sidebar assets: encode real source images as WebP, never copy arbitrary content into .webp.
    images=obj(b.get('themeImages',{}))
    for kind in ['icon','card']:
        path=images.get(kind)
        if not path:continue
        src=Path(path)
        if src in writes:raw=writes[src]
        elif src.is_file():raw=src.read_bytes()
        else:raise ValueError('Imagem da sidebar não encontrada: '+str(src))
        try:
            from PIL import Image
        except ImportError:raise ValueError('Instale python-pillow para importar imagens da sidebar.')
        im=Image.open(io.BytesIO(raw));im.thumbnail((2048,2048));buf=io.BytesIO();im.save(buf,'WEBP',quality=92)
        writes[home/'Pictures/SidebarThemes'/f'{key}{"-card" if kind=="card" else ""}.webp']=buf.getvalue()
    if images.get('fastfetch'):
        print('Fastfetch: imagem no pacote; vínculo manual necessário:',images['fastfetch'])
    missing=[path for path in wall if Path(path) not in writes and not Path(path).is_file()]
    print(f'Tema: {key}; {len(writes)} arquivos planejados; ativar: {args.activate}')
    for path in writes:print(('ALTERAR' if path.exists() else 'CRIAR'),path)
    if missing:print('Wallpapers do PC ausentes:',*missing,sep='\n  ')
    if not args.apply:
        print('Simulação: nenhum arquivo foi alterado. Use --apply para gravar.')
        return
    if missing:raise ValueError('Resolva os wallpapers ausentes antes de aplicar.')
    backup=cfg/'mobile-import-backups'/datetime.datetime.now().strftime('%Y%m%d-%H%M%S-%f')
    backup.mkdir(parents=True)
    manifest=[]
    for i,path in enumerate(writes):
        if path.exists():
            dest=backup/f'{i}.bak';shutil.copy2(path,dest)
            manifest.append({'path':str(path),'backup':dest.name})
        else:manifest.append({'path':str(path),'backup':None})
    atomic(backup/'manifest.json',jb(manifest))
    completed=[]
    try:
        for path,payload in writes.items():atomic(path,payload);completed.append(path)
    except Exception:
        for item in manifest:
            path=Path(item['path'])
            if path not in completed:continue
            if item['backup']:atomic(path,(backup/item['backup']).read_bytes())
            else:path.unlink(missing_ok=True)
        raise
    print('Importado. Backup:',backup)
    print('Recarregue o Quickshell e selecione o tema; a aplicação do Kitty/wallpaper pode exigir os helpers originais.')

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('file')
    parser.add_argument('--apply',action='store_true',help='Gravar após simular; feche o Quickshell antes.')
    parser.add_argument('--activate',action='store_true',help='Além de importar, atualizar a seleção e as opções globais.')
    try:run(parser.parse_args())
    except (OSError,ValueError,KeyError,TypeError) as e:raise SystemExit('Erro: '+str(e))
