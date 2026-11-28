#!/usr/bin/env bash
set -euo pipefail
repo=pedrogonzalez-png/editor-temas-mobile
key="$HOME/.android/debug.keystore"
apk="${1:-$HOME/Downloads/EditorTemasMobile-v0.5.apk}"
sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}}"
[[ -f "$key" ]] || { echo "Chave original não encontrada: $key"; exit 1; }
[[ -f "$apk" ]] || { echo "Informe o caminho de um APK original que você já instalou: bash tools/configurar-assinatura.sh /caminho/app.apk"; exit 1; }
signer=$(find "$sdk/build-tools" -type f -name apksigner | sort -V | tail -n1)
[[ -n "$signer" ]] || { echo "apksigner ausente no SDK."; exit 1; }
expected=$(keytool -exportcert -keystore "$key" -alias androiddebugkey -storepass android | sha256sum | cut -d' ' -f1)
actual=$("$signer" verify --print-certs "$apk" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')
[[ -n "$actual" && "$actual" == "$expected" ]] || { echo "Assinatura diferente. Não desinstale o aplicativo; a chave atual não permite atualizar o APK informado."; exit 1; }
gh auth status >/dev/null
echo "O APK informado corresponde à chave local."
echo "A chave será armazenada como secret no repositório privado $repo."
echo "Se esta chave debug assina outros apps, eles compartilham esta identidade. Use apenas se aceitar esse risco."
read -r -p "Digite SIM para autorizar o envio da chave ao GitHub Actions: " answer
[[ "$answer" == SIM ]] || { echo "Operação cancelada."; exit 1; }
base64 -w0 "$key" | gh secret set ANDROID_UPDATE_KEYSTORE_B64 --repo "$repo"
echo "Secret configurado. A próxima execução Android da main poderá publicar o APK assinado."
