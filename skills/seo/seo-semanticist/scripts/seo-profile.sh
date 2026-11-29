#!/usr/bin/env bash
# Отдельный Chromium-профиль SEO-отдела: видимое окно, свои логины, свой BLADE_HOME.
#
#   ./seo-profile.sh login            открыть mutagen, wordstat и semrush для входа
#   ./seo-profile.sh open <url>...    открыть URL в SEO-профиле
#   ./seo-profile.sh status           показать путь профиля и состояние lane
#   ./seo-profile.sh stop             остановить SEO-браузер
#
# Логины хранятся в профиле и в BLADE_HOME, не в репозитории. Пароли вводит человек.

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

case ${1:-login} in
  login)
    bb nav https://mutagen.ru/ >/dev/null
    bb state open-tab https://wordstat.yandex.ru/ >/dev/null
    bb state open-tab https://www.semrush.com/ >/dev/null
    printf 'Открыт отдельный SEO-профиль: %s\n' "$PROFILE"
    printf 'Войди в аккаунты вручную, затем выполни: %s stop\n' "$0"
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
    bb rb status || true
    ;;
  stop)
    bb stop
    ;;
  *)
    printf 'usage: %s [login|open <url>...|status|stop]\n' "$0" >&2
    exit 2
    ;;
esac
