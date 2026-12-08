#!/usr/bin/env bash
# Тест гейта отдела на фикстурах: зелёный проход и каждый вид провала.
set -uo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
gate=$script_dir/gate.sh
[[ -x $gate ]] || { printf 'нет исполняемого %s\n' "$gate" >&2; exit 2; }

root=$(mktemp -d "${TMPDIR:-/tmp}/integration-gate-test.XXXXXX")
trap 'rm -rf -- "$root"' EXIT

failures=0
fail() {
  printf 'FAIL %s\n' "$*" >&2
  failures=$((failures + 1))
}

# repo <имя>: чистый репозиторий с одним коммитом
repo() {
  local dir=$root/$1
  mkdir -p "$dir/src"
  git -C "$dir" init -q
  git -C "$dir" config user.email test@example.invalid
  git -C "$dir" config user.name test
  printf 'fn base() {}\n' > "$dir/src/main.rs"
  printf 'lock\n' > "$dir/Cargo.lock"
  printf 'readme\n' > "$dir/README.md"
  git -C "$dir" add -A
  git -C "$dir" commit -qm base
  printf '%s' "$dir"
}

# expect_fail <код> <ожидаемая подстрока> <команда...>
expect_fail() {
  local want=$1 needle=$2
  shift 2
  local out status
  out=$("$@" 2>&1)
  status=$?
  if [[ $status -eq 0 ]]; then
    fail "ожидался провал: $needle | вывод: $(printf '%s' "$out" | head -3 | tr '\n' ' ')"
    return
  fi
  [[ $status -eq $want ]] || fail "код $status вместо $want: $needle"
  [[ $out == *"$needle"* ]] || fail "нет '$needle' в выводе: $(printf '%s' "$out" | head -5 | tr '\n' ' ')"
}

# expect_pass <команда...>
expect_pass() {
  local out status
  out=$("$@" 2>&1)
  status=$?
  if [[ $status -ne 0 ]]; then
    fail "ожидался зелёный: $(printf '%s' "$out" | head -6 | tr '\n' ' ')"
  fi
}

clean=$(repo clean)
printf 'fn added() {}\n' >> "$clean/src/main.rs"
expect_pass "$gate" --repo "$clean" --owned src --check 'true'

# Пустой diff — провал, а не зелёный.
empty=$(repo empty)
expect_fail 1 'изменений относительно HEAD нет' "$gate" --repo "$empty" --owned src

# Owned paths: файл вне разрешённого каталога.
owned=$(repo owned)
printf 'fn added() {}\n' >> "$owned/src/main.rs"
printf 'stray\n' > "$owned/stray.rs"
expect_fail 1 'stray.rs' "$gate" --repo "$owned" --owned src

# Защищённые пути.
protected=$(repo protected)
printf 'changed\n' >> "$protected/Cargo.lock"
printf 'fn added() {}\n' >> "$protected/src/main.rs"
expect_fail 1 'Cargo.lock' "$gate" --repo "$protected" --owned Cargo.lock --protected Cargo.lock

# Пробелы в конце строки.
spaces=$(repo spaces)
printf 'fn added() { }  \n' >> "$spaces/src/main.rs"
expect_fail 1 'whitespace' "$gate" --repo "$spaces" --owned src

# Лимит размера применяется только к изменённым файлам и только к исходникам.
long=$(repo long)
for i in $(seq 1 302); do printf 'fn f%s() {}\n' "$i" >> "$long/src/main.rs"; done
expect_fail 1 '303 строк' "$gate" --repo "$long" --owned src
big_lock=$(repo big_lock)
for i in $(seq 1 400); do printf 'line %s\n' "$i" >> "$big_lock/Cargo.lock"; done
expect_pass "$gate" --repo "$big_lock" --owned Cargo.lock
long_limit=$(repo long_limit)
for i in $(seq 1 40); do printf 'fn f%s() {}\n' "$i" >> "$long_limit/src/main.rs"; done
expect_fail 1 '41 строк' "$gate" --repo "$long_limit" --owned src --max-lines 30

# Legacy выше лимита не валит гейт и не требует переписывания: он даёт свою строку.
legacy_size=$(repo legacy_size)
for i in $(seq 1 60); do printf 'fn f%s() {}\n' "$i" >> "$legacy_size/src/main.rs"; done
git -C "$legacy_size" commit -qam big
printf 'fn added() {}\n' >> "$legacy_size/src/main.rs"
out=$("$gate" --repo "$legacy_size" --owned src --max-lines 30 2>&1)
status=$?
((status == 0)) || fail "legacy выше лимита не должен валить гейт: $out"
[[ $out == *'size-legacy'* ]] || fail 'legacy выше лимита не помечен отдельно'
[[ $out == *'было 61'* ]] || fail 'в строке size-legacy нет размера до правки'

# Новый файл сверх лимита — провал, даже если весь репозиторий legacy.
fresh_big=$(repo fresh_big)
for i in $(seq 1 40); do printf 'fn f%s() {}\n' "$i" >> "$fresh_big/src/fresh.rs"; done
expect_fail 1 '40 строк' "$gate" --repo "$fresh_big" --owned src --max-lines 30

# Маркеры, отладочный вывод, подавление проверок — каждый ловится отдельно.
markers=$(repo markers)
printf '// TODO: later\nfn added() {}\n' >> "$markers/src/main.rs"
expect_fail 1 'TODO' "$gate" --repo "$markers" --owned src

debug=$(repo debug)
printf 'fn added() { console.log(1); }\n' >> "$debug/src/main.rs"
expect_fail 1 'console.log' "$gate" --repo "$debug" --owned src

suppress=$(repo suppress)
printf '#[allow(dead_code)]\nfn added() {}\n' >> "$suppress/src/main.rs"
expect_fail 1 'allow' "$gate" --repo "$suppress" --owned src

# Уже существующий TODO в базе не должен считаться новой находкой.
legacy=$(repo legacy)
printf '// TODO: старый\nfn base() {}\n' > "$legacy/src/main.rs"
git -C "$legacy" commit -qam legacy
printf 'fn added() {}\n' >> "$legacy/src/main.rs"
expect_pass "$gate" --repo "$legacy" --owned src

# Новые неотслеживаемые файлы входят в проверку наравне с изменёнными.
untracked=$(repo untracked)
printf '// TODO: fresh\n' > "$untracked/src/new.rs"
expect_fail 1 'new.rs' "$gate" --repo "$untracked" --owned src

# focused-проверки: одна упавшая валит гейт, все зелёные — проходят.
gates=$(repo gates)
printf 'fn added() {}\n' >> "$gates/src/main.rs"
expect_fail 1 'gate[exit 7]' \
  "$gate" --repo "$gates" --owned src --check 'true' --check 'exit 7'
expect_pass "$gate" --repo "$gates" --owned src --check 'true' --check 'exit 0'
logs=$root/logs
mkdir -p "$logs"
"$gate" --repo "$gates" --owned src --check 'printf "boom\n"; exit 4' --log-dir "$logs" >/dev/null 2>&1
[[ -s $logs/gate-1.log ]] || fail 'лог упавшей проверки не сохранён'
grep -q boom "$logs/gate-1.log" || fail 'в логе нет вывода упавшей проверки'

# Удаление файла не должно требовать его существования для проверки размера.
removed=$(repo removed)
rm "$removed/src/main.rs"
printf 'fn added() {}\n' > "$removed/src/other.rs"
expect_pass "$gate" --repo "$removed" --owned src

# Чужой неотслеживаемый файл не считается изменением, если назван в --ignore.
foreign=$(repo foreign)
printf 'fn added() {}\n' >> "$foreign/src/main.rs"
printf 'чужой отчёт\n' > "$foreign/foreign-review.md"
expect_fail 1 'foreign-review.md' "$gate" --repo "$foreign" --owned src
expect_pass "$gate" --repo "$foreign" --owned src --ignore foreign-review.md
out=$("$gate" --repo "$foreign" --owned src --ignore foreign-review.md 2>&1)
[[ $out == *'файлов изменено: 1'* ]] || fail '--ignore не убрал путь из счётчика изменений'
[[ -f $foreign/foreign-review.md ]] || fail '--ignore не должен удалять чужой файл'
# Игнор не прячет настоящую правку вне owned paths.
printf 'stray\n' > "$foreign/stray.rs"
expect_fail 1 'stray.rs' "$gate" --repo "$foreign" --owned src --ignore foreign-review.md

# JSON-вердикт валиден и содержит все проверки.
json=$(repo json)
printf 'fn added() {}\n' >> "$json/src/main.rs"
out=$("$gate" --repo "$json" --owned src --json 2>&1)
status=$?
((status == 0)) || fail "json-режим на чистой правке упал: $out"
printf '%s' "$out" | python3 -c '
import json, sys
data = json.load(sys.stdin)
assert data["failures"] == 0, data
names = {c["name"] for c in data["checks"]}
for want in ("changes", "owned", "whitespace", "size", "markers", "gate"):
    assert want in names, (want, names)
' || fail 'JSON не разобрался или не хватает проверок'

# JSON остаётся валидным, когда находки содержат CR, табы и кавычки.
json_cr=$(repo json_cr)
printf 'в базе\r\n' >> "$json_cr/src/main.txt"
git -C "$json_cr" add -A && git -C "$json_cr" commit -qm crlf
printf 'line with cr\r\nquote \"x\" таб\t tail  \r\n' >> "$json_cr/src/main.txt"
out=$("$gate" --repo "$json_cr" --json 2>&1)
printf '%s' "$out" | python3 -c '
import json, sys
data = json.load(sys.stdin)
assert data["failures"] >= 1, data
whitespace = [c for c in data["checks"] if c["name"] == "whitespace"][0]
assert whitespace["verdict"] == "FAIL", whitespace
' || fail 'JSON сломался на управляющих символах в находках'

# Неизвестный аргумент и не-git каталог — код 2, а не провал гейта.
expect_fail 2 'неизвестный аргумент' "$gate" --repo "$json" --nope
mkdir -p "$root/plain"
expect_fail 2 'не git-репозиторий' "$gate" --repo "$root/plain"

if ((failures > 0)); then
  printf 'FAILED: %d\n' "$failures" >&2
  exit 1
fi
printf 'PASS: гейт ловит пустой diff, owned и protected paths, пробелы, размер, TODO, отладку, подавления, упавшие проверки и новые файлы; отделяет legacy выше лимита, чужой файл из --ignore; чистый проход, JSON и коды возврата верны.\n'
