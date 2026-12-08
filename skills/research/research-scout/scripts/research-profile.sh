#!/usr/bin/env bash
# Отдельный Chromium-профиль research-отдела: свой BLADE_HOME, свои логины, headless по умолчанию.
#
#   ./research-profile.sh login            открыть профиль для входа (режим profile, окно видно)
#   ./research-profile.sh clone            перевести полосу в clone, чтобы агенты запускали браузер сами
#   ./research-profile.sh mode profile|clone  переключить режим вручную
#   ./research-profile.sh visible [on|off] показать или задать видимость окна (по умолчанию off)
#   ./research-profile.sh open <url>...    открыть URL в research-профиле
#   ./research-profile.sh status           показать путь профиля и состояние lane
#   ./research-profile.sh stop             остановить research-браузер (мягко, с записью cookie)
#   ./research-profile.sh backup           снять слепок cookie профиля
#   ./research-profile.sh restore [dir]    вернуть последний слепок; Chrome должен быть остановлен
#
# Окно нужно только человеку: вход и разбор застрявшего шага. Агент читает страницы headless.
# `login` включает окно, `clone` возвращает headless, чтобы режим не остался включённым.
#
# Логины хранятся в профиле и в BLADE_HOME, не в репозитории. Пароли вводит человек.
# Останавливай только через stop: мягкий выход сбрасывает cookie на диск. Убитый процесс
# оставляет exit_type=Crashed, и свежий вход может не дойти до файла cookie.

set -euo pipefail

RESEARCH_HOME=${BLADE_RESEARCH_HOME:-$HOME/.local/state/blade-research}
PROFILE=$RESEARCH_HOME/chromium
mkdir -p "$RESEARCH_HOME" "$PROFILE"
chmod 700 "$RESEARCH_HOME" "$PROFILE" 2>/dev/null || true

if [[ ! -f $RESEARCH_HOME/realbrowser.json ]]; then
  cat >"$RESEARCH_HOME/realbrowser.json" <<EOF
{"enabled":true,"mode":"profile","browser":null,"profile":"$PROFILE","binary":null,"visible":false,"idle_shutdown":false,"idle_hum":true}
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
  BLADE_HOME="$RESEARCH_HOME" BLADE_LANE=real "${BB[@]}" "$@"
}

cookie_db=$PROFILE/Default/Cookies
local_state=$PROFILE/'Local State'
backup_root=$RESEARCH_HOME/backup

lane_active() {
  bb rb status 2>/dev/null | grep -q 'Lane: ACTIVE'
}

# true/false из realbrowser.json без jq: поле visible стоит последним из нужных
visible_now() {
  python3 - "$RESEARCH_HOME/realbrowser.json" <<'PY'
import json, sys

try:
    with open(sys.argv[1]) as f:
        print("on" if json.load(f).get("visible") else "off")
except (OSError, ValueError):
    print("on")
PY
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
    printf 'Chrome ещё жив. Закрой окно research-браузера или останови pi; если lane поднят из CLI — %s stop.\n' "$0" >&2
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
  printf 'Проверь вход: %s open https://www.reddit.com/\n' "$0"
}

case ${1:-login} in
  login)
    bb rb mode profile >/dev/null 2>&1 || true
    bb rb visible on >/dev/null 2>&1 || true
    bb nav https://www.reddit.com/ >/dev/null
    bb state open-tab https://www.google.com/ >/dev/null
    bb state open-tab https://duckduckgo.com/ >/dev/null
    bb state open-tab https://yandex.ru/ >/dev/null
    printf 'Открыт исходный research-профиль (режим profile, окно видно): %s\n' "$PROFILE"
    printf 'Вход сохраняется только в этом режиме, копия клона его не вернёт.\n'
    printf 'Закрепи нужные вкладки, войди в Reddit, затем: %s backup && %s clone\n' "$0" "$0"
    ;;
  clone)
    bb rb mode clone >/dev/null 2>&1 || true
    bb rb visible off >/dev/null 2>&1 || true
    printf 'Полоса в режиме clone, окно headless: каждый процесс поднимает свою копию профиля.\n'
    ;;
  mode)
    bb rb mode "${2:-}"
    ;;
  visible)
    case ${2:-} in
      '')
        printf 'visible: %s\n' "$(visible_now)"
        printf 'Включить окно: %s visible on; выключить: %s visible off\n' "$0" "$0"
        ;;
      on | off)
        bb rb visible "$2" >/dev/null
        printf 'visible: %s\n' "$2"
        ;;
      *)
        printf 'usage: %s visible [on|off]\n' "$0" >&2
        exit 2
        ;;
    esac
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
    printf 'Открыто в research-профиле: %s\n' "$*"
    ;;
  status)
    printf 'BLADE_HOME=%s\n' "$RESEARCH_HOME"
    printf 'profile=%s\n' "$PROFILE"
    if [[ -d $PROFILE/Default ]]; then
      printf 'profile: создан\n'
    else
      printf 'profile: ещё не создан, запусти login\n'
    fi
    if latest=$(latest_backup); then printf 'backup: %s\n' "$backup_root/$latest"; else printf 'backup: нет\n'; fi
    printf 'visible: %s\n' "$(visible_now)"
    bb rb status || true
    ;;
  stop)
    bb stop
    if lane_active; then
      printf 'Chrome запущен MCP-сервером: закрой окно research-браузера или останови pi — мягкий выход сбросит cookie.\n'
    fi
    ;;
  *)
    printf 'usage: %s [login|clone|mode <profile|clone>|visible [on|off]|open <url>...|status|stop|backup|restore [dir]]\n' "$0" >&2
    exit 2
    ;;
esac
