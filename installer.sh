#!/bin/sh
# Construit l'app Ducky RGB et l'installe dans ~/Applications. Ne flashe pas le clavier.
# Usage : ./installer.sh [dossier de travail]
set -eu
BASE=8097dfb62f8986ee740a071a6ea162c55fad49c9
ICI="$(cd "$(dirname "$0")" && pwd)"
DOSSIER="${1:-$HOME/duckyxmode-build}"

if [ -e "$DOSSIER" ]; then
    echo "Le dossier $DOSSIER existe déjà : choisis-en un autre." >&2
    exit 1
fi
git clone https://github.com/Akkamir/ducky-rgb "$DOSSIER"
cd "$DOSSIER"
git checkout -q "$BASE"
git apply --whitespace=nowarn "$ICI/app/patches/app.patch"
cp -R "$ICI/app/nouveau/." .
[ "${SANS_BUILD:-}" = 1 ] && exit 0

app/scripts/bundle.sh
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Ducky RGB.app"
ditto "app/build/Ducky RGB.app" "$HOME/Applications/Ducky RGB.app"
python3 -m venv .venv
.venv/bin/pip install -q hidapi
echo "Installé : ~/Applications/Ducky RGB.app"
