#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"
for cmd in git gh flutter python3; do
  command -v "$cmd" >/dev/null || { echo "Falta instalar: $cmd" >&2; exit 1; }
done
if ! gh auth status -h github.com >/dev/null 2>&1; then
  gh auth login --hostname github.com --git-protocol https --web --scopes workflow
fi
owner=$(gh api user --jq .login)
repo="$owner/editor-temas-mobile"
# Usa a mesma versao do Flutter que ja funciona no PC, evitando atualizacoes involuntarias.
flutter --version --machine | python3 -c 'import json,re,sys; d=json.load(sys.stdin); v=d["frameworkVersion"]; assert re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+",v) and d["channel"]=="stable", "Use Flutter stable de release"; print(v)' > .flutter-version.tmp
mv .flutter-version.tmp .flutter-version
# Se o projeto testado estiver disponivel e usar o mesmo pubspec, preserva a resolucao de dependencias.
original="$HOME/Downloads/EditorTemasMobile"
if [[ -f "$original/pubspec.lock" ]] && cmp -s "$original/pubspec.yaml" pubspec.yaml; then
  cp "$original/pubspec.lock" .
fi
flutter pub get
if [[ ! -d .git ]]; then
  if gh repo view "$repo" >/dev/null 2>&1; then
    echo "O repositorio $repo ja existe. Nao vou sobrescrever um repositorio existente." >&2
    exit 1
  fi
  git init -b main
fi
if ! git config user.name >/dev/null; then git config user.name "$owner"; fi
if ! git config user.email >/dev/null; then
  id=$(gh api user --jq .id)
  git config user.email "$id+$owner@users.noreply.github.com"
fi
git add -- .github .gitignore .flutter-version assets lib test pubspec.yaml pubspec.lock preparar.sh publicar.sh importar_no_arch.py
if ! git diff --cached --quiet; then git commit -m 'Editor de temas v0.5: build Windows x64'; fi
gh auth setup-git --hostname github.com
if ! git remote get-url origin >/dev/null 2>&1; then
  if gh repo view "$repo" >/dev/null 2>&1; then
    echo "Repositorio existente; nao vou associar automaticamente." >&2; exit 1
  fi
  gh repo create "$repo" --private --source=. --remote=origin --push
else
  url=$(git remote get-url origin)
  case "$url" in "https://github.com/$repo"|"https://github.com/$repo.git"|"git@github.com:$repo.git") ;; *) echo 'Remote inesperado; abortando.' >&2; exit 1;; esac
  [[ $(gh repo view "$repo" --json visibility --jq .visibility) == PRIVATE ]] || { echo 'Repositorio nao privado; abortando.' >&2; exit 1; }
  git push -u origin main
fi
printf '\nCompilacoes: https://github.com/%s/actions\n' "$repo"
printf 'Baixe o artifact Windows x64 na aba Actions apos a compilacao.\n'
