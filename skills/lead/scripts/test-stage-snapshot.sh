#!/usr/bin/env bash
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
snapshot=$script_dir/stage-snapshot.sh
test_root=$(mktemp -d "${TMPDIR:-/tmp}/stage-snapshot-test.XXXXXX")
trap 'rm -rf -- "$test_root"' EXIT
repo=$test_root/repo
run=$test_root/run
outside=$test_root/evidence.log
mkdir -p "$repo/.muse" "$repo/dir" "$run" "$run/logs"
git -C "$repo" init -q
git -C "$repo" config user.email test@example.invalid
git -C "$repo" config user.name test
printf 'base shared\n' > "$repo/shared.txt"
printf 'remove me\n' > "$repo/removed.txt"
printf 'ignored\n' > "$repo/.muse/ignored.txt"
git -C "$repo" add -f .muse/ignored.txt
printf '.muse/\n%s\n' "${run#"$repo"/}" > "$repo/.gitignore"
git -C "$repo" add .gitignore shared.txt removed.txt
git -C "$repo" commit -qm base
index_before=$(git -C "$repo" rev-parse :shared.txt)
printf 'gate exit 0\n' > "$outside"
if (cd "$repo" && "$snapshot" begin missing --run "$test_root/missing" >/dev/null 2>&1); then
  exit 1
fi
mkdir -p "$repo/visible-run"
mkdir -p "$repo/visible-run"
if (cd "$repo" && "$snapshot" begin visible --run "$repo/visible-run" >/dev/null 2>&1); then
  exit 1
fi

(
  cd "$repo"
  "$snapshot" begin D --run "$run" >/dev/null
  printf 'stage D\n' > shared.txt
  printf 'new D\n' > d-added.txt
  "$snapshot" finish D --run "$run" --evidence fmt="$outside" > "$test_root/finish-D.out"
  "$snapshot" begin A --run "$run" >/dev/null
  if "$snapshot" finish A --run "$run" --evidence gate=relative.log >/dev/null 2>&1; then
    exit 1
  fi
  printf 'stage A\n' > shared.txt
  rm removed.txt
  printf 'new A\n' > 'dir/new file.txt'
  "$snapshot" finish A --run "$run" > "$test_root/finish-A.out"
  if "$snapshot" begin A --run "$run" >/dev/null 2>&1; then
    exit 1
  fi
  "$snapshot" refresh A --run "$run" --evidence fmt="$outside" > "$test_root/refresh-A.out"
  if "$snapshot" refresh D --run "$run" --evidence duplicate="$outside" --evidence duplicate="$outside" >/dev/null 2>&1; then
    exit 1
  fi
  printf 'unignored evidence\n' > "$repo/unignored.log"
  if "$snapshot" refresh D --run "$run" --evidence unsafe="$repo/unignored.log" >/dev/null 2>&1; then
    exit 1
  fi
)

[[ $(git -C "$repo" rev-parse :shared.txt) == "$index_before" ]]
grep -q '^files: 2 (added 1, changed 1, deleted 0)$' "$test_root/finish-D.out"
grep -q '^files: 3 (added 1, changed 1, deleted 1)$' "$test_root/finish-A.out"
grep -q '^version: 2$' "$test_root/refresh-A.out"
grep -q 'stage D' "$run/stages/D/diff.patch"
grep -q 'new D' "$run/stages/D/diff.patch"
! grep -q 'stage A' "$run/stages/D/diff.patch"
grep -q -- '-stage D' "$run/stages/A/diff.patch"
grep -q -- '+stage A' "$run/stages/A/diff.patch"
! grep -q 'base shared' "$run/stages/A/diff.patch"
grep -q 'new A' "$run/stages/A/diff.patch"
grep -q 'removed.txt' "$run/stages/A/diff.patch"
! grep -q 'd-added.txt' "$run/stages/A/diff.patch"
! grep -q 'ignored' "$run/stages/A/diff.patch"
test -f "$run/stages/D/evidence/fmt.log"
test -f "$run/stages/A/evidence/fmt.log"

(
  cd "$repo"
  "$snapshot" begin X --run "$run" >/dev/null
  git -c user.name=test -c user.email=test@example.invalid commit --allow-empty -qm unrelated
  if "$snapshot" finish X --run "$run" >/dev/null 2>&1; then
    exit 1
  fi
)

printf '%s\n' 'PASS: stage-isolated patches include new and deleted files, exclude earlier and ignored changes, copy evidence, preserve the real index, allow explicit refresh, and reject unsafe run paths, duplicate names and starts, relative evidence, and a changed HEAD.'
