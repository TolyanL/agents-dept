#!/usr/bin/env bash
# Один программный гейт правки: гигиена diff, owned paths, лимит размера, маркеры, focused-проверка.
#
#   gate.sh [--repo DIR] [--owned PATH]... [--protected PATH]... [--ignore PATH]...
#           [--check 'cmd']... [--json]
#
# Печатает по строке PASS/FAIL на проверку с причиной и находками, падает с кодом 1 при FAIL.
# Пустой diff — тоже FAIL: гейт не должен быть зелёным на отсутствии работы.

set -uo pipefail

usage() {
  cat <<'USAGE'
integration-gate: гигиена правки и focused-проверка одним вызовом.

  gate.sh [--repo DIR] [--base REF] [--owned PATH]... [--protected PATH]...
          [--check CMD]... [--max-lines N] [--only-ext rs,go] [--ext ts]...
          [--log-dir DIR] [--json]

  --repo DIR        репозиторий, по умолчанию текущий каталог
  --base REF        с чем сравнивать, по умолчанию HEAD
  --owned PATH      разрешённый путь, можно повторять; без него проверка пропускается
  --protected PATH  запрещённый путь, можно повторять
  --ignore PATH     чужой путь вне задачи: не считается изменением, можно повторять
  --check CMD       focused-проверка (тест, линтер), можно повторять; все должны пройти
  --max-lines N     лимит строк исходного файла, по умолчанию 300
  --only-ext LIST   проверять размер только у этих расширений
  --ext LIST        добавить расширения к списку по умолчанию
  --log-dir DIR     куда писать вывод --check, по умолчанию временный каталог
  --json            машинный вердикт

Проверки: changes owned protected whitespace size markers debug suppress gate
USAGE
}

die() {
  printf 'integration-gate: %s\n' "$1" >&2
  exit 2
}

repo=.
base=HEAD
max_lines=300
log_dir=
json=0
owned=()
protected=()
ignored=()
checks=()
exts=(rs go py ts tsx js jsx java kt cs mjs cjs)

while (($#)); do
  case $1 in
    --repo) repo=${2-}; shift 2 ;;
    --base) base=${2-}; shift 2 ;;
    --owned) owned+=("${2-}"); shift 2 ;;
    --protected) protected+=("${2-}"); shift 2 ;;
    --ignore) ignored+=("${2-}"); shift 2 ;;
    --check) checks+=("${2-}"); shift 2 ;;
    --max-lines) max_lines=${2-}; shift 2 ;;
    --only-ext) exts=(); IFS=, read -ra exts <<< "${2-}"; shift 2 ;;
    --ext) IFS=, read -ra extra <<< "${2-}"; exts+=("${extra[@]}"); shift 2 ;;
    --log-dir) log_dir=${2-}; shift 2 ;;
    --json) json=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "неизвестный аргумент: $1" ;;
  esac
done

[[ -d $repo ]] || die "нет каталога: $repo"
repo=$(cd "$repo" && pwd -P)
git -C "$repo" rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "не git-репозиторий: $repo"
git -C "$repo" rev-parse --verify --quiet "$base^{commit}" >/dev/null || die "не найден ref: $base"
[[ $max_lines =~ ^[0-9]+$ ]] || die "--max-lines требует число"

names=()
verdicts=()
bodies=()

# record <имя> <PASS|FAIL> <строка-заголовок> [строка находки]...
record() {
  local name=$1 verdict=$2 body=$3 item
  shift 3
  for item in "$@"; do
    body+=$'\n'"$item"
  done
  names+=("$name")
  verdicts+=("$verdict")
  bodies+=("$body")
}

matches() {
  local path=$1 pattern=${2#./}
  if [[ $pattern == *[*?[]* ]]; then
    [[ $path == $pattern ]]
  else
    [[ $path == "$pattern" || $path == "$pattern"/* ]]
  fi
}

in_list() {
  local want=$1 ext
  shift
  for ext in "$@"; do
    [[ $ext == "$want" ]] && return 0
  done
  return 1
}

joined() {
  local out= item
  for item in "$@"; do out+="${out:+, }$item"; done
  printf '%s' "$out"
}

work=$(mktemp -d "${TMPDIR:-/tmp}/integration-gate.XXXXXX") || die 'не создать временный каталог'
trap 'rm -rf -- "$work"' EXIT

changes=$work/changes
: > "$changes"
while IFS=$'\t' read -r status first second; do
  [[ -n ${status:-} ]] || continue
  printf '%s\t%s\n' "${status:0:1}" "${second:-$first}" >> "$changes"
done < <(git -C "$repo" diff --name-status --relative --no-ext-diff "$base" -- . 2>/dev/null)
while IFS= read -r path; do
  [[ -n $path ]] || continue
  printf 'A\t%s\n' "$path" >> "$changes"
done < <(git -C "$repo" ls-files --others --exclude-standard)

if ((${#ignored[@]})); then
  kept=$work/kept
  : > "$kept"
  while IFS=$'\t' read -r status path; do
    [[ -n ${path:-} ]] || continue
    skip=0
    for pattern in "${ignored[@]}"; do
      matches "$path" "$pattern" && { skip=1; break; }
    done
    ((skip)) || printf '%s\t%s\n' "$status" "$path" >> "$kept"
  done < "$changes"
  mv "$kept" "$changes"
fi

total=$(wc -l < "$changes" | tr -d ' ')

added=$work/added
: > "$added"
git -C "$repo" diff --unified=0 --no-color --no-ext-diff --relative "$base" -- . 2>/dev/null |
  awk '
    /^\+\+\+ / { path = $0; sub(/^\+\+\+ (b\/)?/, "", path); next }
    /^@@ / { match($0, /\+[0-9]+/); ln = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
    /^\+/ && path != "/dev/null" { printf "%s:%d:%s\n", path, ln, substr($0, 2); ln++; next }
  ' >> "$added"
while IFS=$'\t' read -r status path; do
  [[ $status == A && -f $repo/$path ]] || continue
  grep -nH -I -E '^' "$repo/$path" 2>/dev/null | sed "s|^$repo/||" >> "$added"
done < "$changes"

if ((total == 0)); then
  record changes FAIL "изменений относительно $base нет"
else
  record changes PASS "файлов изменено: $total"
fi

if ((${#owned[@]})); then
  outside=()
  while IFS=$'\t' read -r status path; do
    [[ -n ${path:-} ]] || continue
    hit=0
    for pattern in "${owned[@]}"; do
      matches "$path" "$pattern" && { hit=1; break; }
    done
    ((hit)) || outside+=("$path")
  done < "$changes"
  if ((${#outside[@]})); then
    record owned FAIL 'файлы вне owned paths:' "${outside[@]}"
  else
    record owned PASS "все файлы внутри: $(joined "${owned[@]}")"
  fi
else
  record owned PASS 'owned paths не заданы — проверка пропущена'
fi

if ((${#protected[@]})); then
  touched=()
  while IFS=$'\t' read -r status path; do
    [[ -n ${path:-} ]] || continue
    for pattern in "${protected[@]}"; do
      matches "$path" "$pattern" && { touched+=("$path"); break; }
    done
  done < "$changes"
  if ((${#touched[@]})); then
    record protected FAIL 'изменены защищённые пути:' "${touched[@]}"
  else
    record protected PASS 'защищённые пути не тронуты'
  fi
fi

whitespace=$(git -C "$repo" diff --check --no-ext-diff "$base" -- . 2>&1)
if [[ -n $whitespace ]]; then
  mapfile -t lines <<< "$whitespace"
  record whitespace FAIL 'пробелы или конфликтные маркеры:' "${lines[@]}"
else
  record whitespace PASS 'git diff --check чист'
fi

# Legacy-файл выше порога не переписывают ради лимита: провал даёт только превышение,
# которое создала эта правка — новый файл или файл, бывший в пределах лимита.
oversized=()
legacy=()
while IFS=$'\t' read -r status path; do
  [[ $status == D ]] && continue
  [[ -f $repo/$path ]] || continue
  name=${path##*/}
  [[ $name == *.* ]] || continue
  in_list "${name##*.}" "${exts[@]}" || continue
  lines=$(wc -l < "$repo/$path" | tr -d ' ')
  ((lines > max_lines)) || continue
  before=0
  if [[ $status != A ]]; then
    before=$(git -C "$repo" show "$base:$path" 2>/dev/null | wc -l | tr -d ' ')
  fi
  if ((before > max_lines)); then
    legacy+=("$path: было $before, стало $lines строк (legacy, вне лимита)")
  else
    oversized+=("$path: $lines строк при лимите $max_lines")
  fi
done < "$changes"
if ((${#oversized[@]})); then
  record size FAIL "файлы длиннее $max_lines строк:" "${oversized[@]}"
else
  record size PASS "исходные файлы в пределах $max_lines строк"
fi
if ((${#legacy[@]})); then
  record size-legacy PASS "legacy выше лимита, не растёт сверх своей базы:" "${legacy[@]}"
fi

scan() {
  grep -E "$1" "$added" 2>/dev/null || true
}

if [[ -s $added ]]; then
  for spec in \
    'markers|\b(TODO|FIXME|XXX|HACK)\b' \
    'debug|\bdbg!\(|(^|[^.[:alnum:]_])debugger[;)]|\bvar_dump\(|\bprint_r\(|\bconsole\.(log|debug)\(' \
    'suppress|#\[allow\(|#\[ignore\]|nolint|# ?type: ?ignore|# ?noqa|@ts-ignore|@ts-expect-error|@ts-nocheck|eslint-disable|(^|[^[:alnum:]_])t\.Skip\(|pytest\.mark\.skip|unittest\.skip|--no-verify|set \+e'
  do
    key=${spec%%|*}
    pattern=${spec#*|}
    found=$(scan "$pattern")
    if [[ -n $found ]]; then
      mapfile -t lines <<< "$found"
      case $key in
        markers) record markers FAIL 'TODO и FIXME в добавленных строках:' "${lines[@]}" ;;
        debug) record debug FAIL 'отладочный вывод:' "${lines[@]}" ;;
        suppress) record suppress FAIL 'подавление проверок:' "${lines[@]}" ;;
      esac
    else
      case $key in
        markers) record markers PASS 'TODO и FIXME не добавлены' ;;
        debug) record debug PASS 'отладочного вывода нет' ;;
        suppress) record suppress PASS 'проверки не подавлены' ;;
      esac
    fi
  done
else
  record markers FAIL 'добавленных строк нет — проверять нечего'
fi

if ((${#checks[@]})); then
  if [[ -z $log_dir ]]; then
    log_dir=$work/logs
  fi
  mkdir -p "$log_dir" || die "не создать каталог логов: $log_dir"
  log_dir=$(cd "$log_dir" && pwd -P)
  index=0
  for command in "${checks[@]}"; do
    index=$((index + 1))
    log=$log_dir/gate-$index.log
    (cd "$repo" && bash -o pipefail -c "$command") > "$log" 2>&1
    status=$?
    if ((status == 0)); then
      record "gate[$command]" PASS "код 0, лог $log"
    else
      mapfile -t lines < <(tail -n 15 "$log")
      record "gate[$command]" FAIL "код $status, лог $log" "${lines[@]}"
    fi
  done
else
  record gate PASS 'focused-проверки не заданы — добавь --check'
fi

failures=0
for verdict in "${verdicts[@]}"; do
  [[ $verdict == FAIL ]] && failures=$((failures + 1))
done
count=${#names[@]}

if ((json)); then
  printf '{\n  "repo": "%s",\n  "base": "%s",\n  "changed": %d,\n  "failures": %d,\n  "checks": [\n' \
    "$repo" "$base" "$total" "$failures"
  for ((i = 0; i < count; i++)); do
    detail=${bodies[$i]}
    detail=${detail//\\/\\\\}
    detail=${detail//\"/\\\"}
    detail=${detail//$'\t'/\\t}
    detail=${detail//$'\r'/\\r}
    detail=$(printf '%s' "$detail" | sed ':a;N;$!ba;s/\n/\\n/g')
    printf '    {"name": "%s", "verdict": "%s", "detail": "%s"}%s\n' \
      "${names[$i]}" "${verdicts[$i]}" "$detail" \
      "$([[ $((i + 1)) -lt $count ]] && printf ',')"
  done
  printf '  ]\n}\n'
else
  for ((i = 0; i < count; i++)); do
    body=${bodies[$i]}
    printf '%s %s: %s\n' "${verdicts[$i]}" "${names[$i]}" "${body%%$'\n'*}"
    if [[ $body == *$'\n'* ]]; then
      printf '%s\n' "${body#*$'\n'}" | sed 's/^/    /'
    fi
  done
  if ((failures == 0)); then
    printf '\nвердикт: PASS (%d проверок)\n' "$count"
  else
    printf '\nвердикт: FAIL (%d проверок, провалов %d)\n' "$count" "$failures"
  fi
fi

((failures == 0)) || exit 1
exit 0
