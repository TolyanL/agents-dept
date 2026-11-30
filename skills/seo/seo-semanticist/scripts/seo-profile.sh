#!/usr/bin/env bash
# Отдельный Chromium-профиль SEO-отдела: видимое окно, свои логины, свой BLADE_HOME.
#
#   ./seo-profile.sh login            открыть исходный профиль для входа (режим profile)
#   ./seo-profile.sh clone            перевести полосу в clone, чтобы агенты запускали браузер сами
#   ./seo-profile.sh mode profile|clone  переключить режим вручную
#   ./seo-profile.sh open <url>...    открыть URL в SEO-профиле
#   ./seo-profile.sh status           показать путь профиля и состояние lane
#   ./seo-profile.sh stop             остановить SEO-браузер (мягко, с записью cookie)
#   ./seo-profile.sh backup           снять слепок cookie профиля
#   ./seo-profile.sh restore [dir]    вернуть последний слепок; Chrome должен быть остановлен
#
# Логины хранятся в профиле и в BLADE_HOME, не в репозитории. Пароли вводит человек.
# Останавливай только через stop: мягкий выход сбрасывает cookie на диск. Убитый процесс
# оставляет exit_type=Crashed, и свежий вход может не дойти до файла cookie.

set -euo pipefail

SEO_HOME=${BLADE_SEO_HOME:-$HOME/.local/state/blade-seo}
PROFILE=$SEO_HOME/chromium
mkdir -p "$SEO_HOME" "$PROFILE"
chmod 700 "$SEO_HOME" "$PROFILE" 2>/dev/null || true

if [[ ! -f $SEO_HOME/realbrowser.json ]]; then
  cat >"$SEO_HOME/realbrowser.json" <<EOF
{"enabled":true,"mode":"profile","browser":null,"profile":"$PROFILE","binary":null,"visible":true,"idle_shutdown":false,"idle_hum":true}
EOF
fi

if [[ -n ${BLADEBRO_BIN:-} ]]; then
  BB=("$BLADEBRO_BIN")
elif command -v bladebro >/dev/null 2>&1; then
  BB=(bladebro)
elif [[ -f $HOME/.pi/agent/npm/node_modules/bladebro/bin.js ]]; then
  BB=(node "$HOME/.pi/agent/npm/node_modules/bladebro/bin.js")
else
  printf 'bladebro не найден: задай BLADEBRO_BIN\n' >&2
  exit 1
fi

bb() {
  BLADE_HOME="$SEO_HOME" BLADE_LANE=real "${BB[@]}" "$@"
}

cookie_db=$PROFILE/Default/Cookies
local_state=$PROFILE/'Local State'
backup_root=$SEO_HOME/backup

lane_active() {
  bb rb status 2>/dev/null | grep -q 'Lane: ACTIVE'
}

latest_backup() {
  [[ -d $backup_root ]] || return 1
  find "$backup_root" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | tail -1
}

save_profile() {
  local dir keep
  dir=$backup_root/$(date +%Y%m%d-%H%M%S)
  mkdir -p "$dir"
  chmod 700 "$dir"
  python3 - "$cookie_db" "$dir" "$local_state" <<'PY'
import os, shutil, sqlite3, sys

src, dest, local_state = sys.argv[1], sys.argv[2], sys.argv[3]
if os.path.exists(src):
    con = sqlite3.connect(f"file:{src}?mode=ro", uri=True)
    out = sqlite3.connect(os.path.join(dest, "Cookies"))
    with out:
        con.backup(out)
    out.close()
    con.close()
    os.chmod(os.path.join(dest, "Cookies"), 0o600)
if os.path.exists(local_state):
    target = os.path.join(dest, "Local State")
    shutil.copy2(local_state, target)
    os.chmod(target, 0o600)
PY
  keep=$(find "$backup_root" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | head -n -5)
  if [[ -n $keep ]]; then
    while IFS= read -r old; do rm -rf -- "$backup_root/$old"; done <<<"$keep"
  fi
  printf 'Слепок профиля: %s\n' "$dir"
  printf 'Восстановление: %s restore\n' "$0"
}

restore_profile() {
  local dir=${1:-}
  if [[ -z $dir ]]; then
    dir=$(latest_backup) || { printf 'Слепков нет: сначала %s backup\n' "$0" >&2; exit 1; }
    dir=$backup_root/$dir
  fi
  [[ -d $dir ]] || { printf 'Нет каталога слепка: %s\n' "$dir" >&2; exit 2; }
  [[ -f $dir/Cookies ]] || { printf 'В слепке нет Cookies: %s\n' "$dir" >&2; exit 2; }
  if lane_active; then
    printf 'Chrome ещё жив. Закрой окно SEO-браузера или останови pi; если lane поднят из CLI — %s stop.\n' "$0" >&2
    exit 1
  fi
  rm -f -- "$cookie_db-wal" "$cookie_db-shm" "$cookie_db-journal"
  cp -f -- "$dir/Cookies" "$cookie_db"
  chmod 600 "$cookie_db"
  if [[ -f $dir/'Local State' ]]; then
    cp -f -- "$dir/Local State" "$local_state"
    chmod 600 "$local_state"
  fi
  printf 'Профиль восстановлен из %s\n' "$dir"
  printf 'Проверь вход: %s open https://mutagen.ru/\n' "$0"
}

case ${1:-login} in
  login)
    bb rb mode profile >/dev/null 2>&1 || true
    bb nav https://mutagen.ru/ >/dev/null
    bb state open-tab https://wordstat.yandex.ru/ >/dev/null
    bb state open-tab https://www.semrush.com/ >/dev/null
    printf 'Открыт исходный SEO-профиль (режим profile): %s\n' "$PROFILE"
    printf 'Вход сохраняется только в этом режиме, копия клона его не вернёт.\n'
    printf 'После входа: %s backup && %s clone\n' "$0" "$0"
    ;;
  clone)
    bb rb mode clone >/dev/null 2>&1 || true
    printf 'Полоса в режиме clone: каждый процесс поднимает свою копию профиля.\n'
    ;;
  mode)
    bb rb mode "${2:-}"
    ;;
  backup)
    save_profile
    printf 'Для работы агентов: %s clone\n' "$0"
    ;;
  restore)
    shift
    restore_profile "${1:-}"
    ;;
  open)
    shift
    if (($# == 0)); then
      printf 'usage: %s open <url>...\n' "$0" >&2
      exit 2
    fi
    first=1
    for url in "$@"; do
      if ((first)); then
        bb nav "$url" >/dev/null
        first=0
      else
        bb state open-tab "$url" >/dev/null
      fi
    done
    printf 'Открыто в SEO-профиле: %s\n' "$*"
    ;;
  status)
    printf 'BLADE_HOME=%s\n' "$SEO_HOME"
    printf 'profile=%s\n' "$PROFILE"
    if [[ -d $PROFILE/Default ]]; then
      printf 'profile: создан\n'
    else
      printf 'profile: ещё не создан, запусти login\n'
    fi
    if latest=$(latest_backup); then printf 'backup: %s\n' "$backup_root/$latest"; else printf 'backup: нет\n'; fi
    bb rb status || true
    ;;
  stop)
    bb stop
    if lane_active; then
      printf 'Chrome запущен MCP-сервером: закрой окно SEO-браузера или останови pi — мягкий выход сбросит cookie.\n'
    fi
    ;;
  *)
    printf 'usage: %s [login|clone|mode <profile|clone>|open <url>...|status|stop|backup|restore [dir]]\n' "$0" >&2
    exit 2
    ;;
esac
