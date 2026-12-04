#!/usr/bin/env bash
# Снимает прототип на контрольных ширинах. Запуск: shots.sh <index.html> <out-dir>
set -euo pipefail

html=${1:?usage: shots.sh <index.html> <out-dir>}
out=${2:?usage: shots.sh <index.html> <out-dir>}
bin=${CHROME:-chromium}

command -v "$bin" >/dev/null 2>&1 || { printf 'chromium не найден, задай CHROME\n' >&2; exit 2; }
file=$(cd "$(dirname "$html")" && pwd -P)/$(basename "$html")
mkdir -p "$out"

shot() {
  local width=$1 height=$2 name=$3
  "$bin" --headless --no-sandbox --disable-gpu --hide-scrollbars \
    --force-device-scale-factor=1 --window-size="$width,$height" \
    --screenshot="$out/$name.png" "file://$file" >/dev/null 2>&1
  [[ -s $out/$name.png ]] || { printf 'не удалось снять %s\n' "$name" >&2; exit 1; }
  printf '%s\n' "$out/$name.png"
}

shot 375 900 375x900
shot 768 900 768x900
shot 1280 800 1280x800
shot 1440 900 1440x900
shot 1440 3200 1440x3200
