#!/usr/bin/env bash
# Устанавливает набор в пользовательскую область pi: регламенты — в ~/.agents/skills,
# Pi-адаптеры ролей — в каталог глобальных агентов pi-subagents.
#
#   ./scripts/install.sh            установить или обновить
#   ./scripts/install.sh --check    только проверить, нужна ли переустановка (exit 1)
#   ./scripts/install.sh --dry-run  показать действия без изменений
#
# Регламенты копируются, а не линкуются: pi-subagents отвергает симлинки при
# предзагрузке skills (lstat-семантика readdir и safeReadFile), поэтому
# слинкованный регламент субагент не видит и возвращает BLOCKED. Роли линкуются
# каталогом — readdir/readFileSync симлинк следуют, зато новые адаптеры видны сразу.

set -euo pipefail

KIT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
AGENTS_HOME=${AGENTS_HOME:-$HOME/.agents}
PI_AGENT_DIR=${PI_CODING_AGENT_DIR:-$HOME/.pi/agent}
SKILLS_DIR=$AGENTS_HOME/skills
SKILLS_TARGET=$SKILLS_DIR/agents-dept
AGENTS_TARGET=$PI_AGENT_DIR/agents
KIT_AGENTS=$(readlink -f -- "$KIT/agents")

mode=install
case ${1:-} in
  '') ;;
  --check) mode=check ;;
  --dry-run) mode=dry ;;
  *) printf 'usage: %s [--check|--dry-run]\n' "$0" >&2; exit 2 ;;
esac

say() { printf '%s\n' "$*"; }
report() { [[ $mode == dry ]] || say "$*"; }

run() {
  if [[ $mode == dry ]]; then
    say "  + $*"
    return 0
  fi
  "$@"
}

skills_live_in_kit=0
case $SKILLS_TARGET in "$KIT"/*) skills_live_in_kit=1 ;; esac

# Пути набора, слинкованные напрямую в ~/.agents/skills, дают дубли имён и предзагрузку не лечат.
drop_legacy_links() {
  local entry target
  [[ -d $SKILLS_DIR ]] || return 0
  for entry in "$SKILLS_DIR"/*; do
    [[ -L $entry ]] || continue
    target=$(readlink -f -- "$entry" || true)
    [[ $target == "$KIT"/skills/* ]] || continue
    run rm -f -- "$entry"
    say "удалён прежний линк $entry"
  done
}

install_skills() {
  if ((skills_live_in_kit)); then
    say "регламенты уже на месте: набор установлен как $AGENTS_HOME"
    return 0
  fi
  drop_legacy_links
  run rm -rf -- "$SKILLS_TARGET"
  run mkdir -p -- "$SKILLS_TARGET"
  run cp -a -- "$KIT/skills/." "$SKILLS_TARGET/"
  report "регламенты: $SKILLS_TARGET"
}

install_agents() {
  local current
  current=$(readlink -f -- "$AGENTS_TARGET" 2>/dev/null || true)
  if [[ $current == "$KIT_AGENTS" ]]; then
    say "адаптеры ролей уже слинкованы: $AGENTS_TARGET"
    return 0
  fi
  if [[ -e $AGENTS_TARGET && ! -L $AGENTS_TARGET ]]; then
    local backup=$AGENTS_HOME/backups/pi-agent-agents-$(date +%Y%m%d-%H%M%S)
    run mkdir -p -- "$(dirname -- "$backup")"
    run mv -- "$AGENTS_TARGET" "$backup"
    say "прежний каталог ролей сохранён: $backup"
  fi
  run mkdir -p -- "$PI_AGENT_DIR"
  run ln -sfn -- "$KIT/agents" "$AGENTS_TARGET"
  report "адаптеры ролей: $AGENTS_TARGET -> $KIT/agents"
}

exclude_generated_skills() {
  local exclude=$AGENTS_HOME/.git/info/exclude
  [[ -d $AGENTS_HOME/.git ]] || return 0
  grep -qxF 'skills/agents-dept' "$exclude" 2>/dev/null && return 0
  run printf 'skills/agents-dept\n' >>"$exclude"
}

check() {
  local failed=0 current
  if ((skills_live_in_kit)); then
    say "ok    регламенты: набор установлен как $AGENTS_HOME"
  elif [[ -d $SKILLS_TARGET ]] && diff -r --brief --exclude=.git "$KIT/skills" "$SKILLS_TARGET" >/dev/null; then
    say "ok    регламенты: $SKILLS_TARGET"
  else
    say "drift регламенты: $SKILLS_TARGET отсутствует или устарел"
    failed=1
  fi
  current=$(readlink -f -- "$AGENTS_TARGET" 2>/dev/null || true)
  if [[ $current == "$KIT_AGENTS" ]]; then
    say "ok    адаптеры ролей: $AGENTS_TARGET"
  else
    say "drift адаптеры ролей: $AGENTS_TARGET не указывает на $KIT/agents"
    failed=1
  fi
  return "$failed"
}

if [[ $mode == check ]]; then
  check
  exit $?
fi

[[ -d $KIT/skills ]] || { say "нет $KIT/skills — это не корень набора"; exit 1; }
[[ -d $KIT/agents ]] || { say "нет $KIT/agents — это не корень набора"; exit 1; }

install_skills
install_agents
exclude_generated_skills

if [[ $mode == dry ]]; then
  say "dry-run: ничего не изменено"
else
  say "готово. После git pull и правок в наборе запусти $0 снова."
  say "Обнови контекст pi: /reload или новая сессия."
fi
