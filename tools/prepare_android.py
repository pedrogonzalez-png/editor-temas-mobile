#!/usr/bin/env python3
from pathlib import Path
import re
import shutil
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parent.parent
app = root / 'android/app'
manifest = app / 'src/main/AndroidManifest.xml'
gradle = app / 'build.gradle.kts'
activity = app / 'src/main/kotlin/com/end4local/editor_temas_mobile/MainActivity.kt'
if not all(x.is_file() for x in [manifest, gradle, activity]):
    raise SystemExit('Runner Android ausente ou com outro applicationId. Use preparar.sh.')
g = gradle.read_text()
if not re.search(r'applicationId\s*=\s*"com\.end4local\.editor_temas_mobile"', g):
    raise SystemExit('applicationId diferente; não alterar a identidade do app.')
old = activity.read_text()
new = (root / 'tools/android/MainActivity.kt').read_text()
if old != new and not re.fullmatch(r'\s*package\s+com\.end4local\.editor_temas_mobile\s+import\s+io\.flutter\.embedding\.android\.FlutterActivity\s+class\s+MainActivity\s*:\s*FlutterActivity\(\)\s*', old):
    raise SystemExit('MainActivity personalizada; revisão manual necessária.')
ET.register_namespace('android','http://schemas.android.com/apk/res/android')
a = '{http://schemas.android.com/apk/res/android}'
tree = ET.parse(manifest)
m = tree.getroot()
for permission in ['android.permission.INTERNET','android.permission.REQUEST_INSTALL_PACKAGES']:
    if not any(x.get(a+'name') == permission for x in m.findall('uses-permission')):
        m.insert(0,ET.Element('uses-permission',{a+'name':permission}))
application = m.find('application')
if application is None:
    raise SystemExit('Manifest sem application.')
authority = '${applicationId}.updates'
if not any(x.get(a+'authorities') == authority for x in application.findall('provider')):
    p = ET.SubElement(application,'provider',{a+'name':'com.end4local.editor_temas_mobile.UpdateFileProvider',a+'authorities':authority,a+'exported':'false',a+'grantUriPermissions':'true'})
    ET.SubElement(p,'meta-data',{a+'name':'android.support.FILE_PROVIDER_PATHS',a+'resource':'@xml/update_paths'})
paths = app / 'src/main/res/xml/update_paths.xml'
paths.parent.mkdir(parents=True,exist_ok=True)
paths.write_text('<paths xmlns:android="http://schemas.android.com/apk/res/android"><cache-path name="updates" path="updates/" /></paths>\n')
tree.write(manifest,encoding='utf-8',xml_declaration=True)
if 'androidx.core:core:' not in g:
    gradle.write_text(g+'\n dependencies { implementation("androidx.core:core:1.15.0") }\n')
shutil.copyfile(root / 'tools/android/MainActivity.kt', activity)
print('Runner Android preparado para atualizações.')
