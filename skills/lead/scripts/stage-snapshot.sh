#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf '%s\n' \
    'Usage:' \
    '  stage-snapshot.sh begin <stage> --run <absolute-run-dir>' \
    '  stage-snapshot.sh finish|refresh <stage> --run <absolute-run-dir> [--evidence <name>=<file>]...'
}

fail() {
  printf 'stage-snapshot: %s\n' "$1" >&2
  exit 1
}

[[ $# -ge 1 ]] || { usage >&2; exit 2; }
action=$1
shift
[[ "$action" == begin || "$action" == finish || "$action" == refresh ]] || { usage >&2; exit 2; }
[[ $# -ge 3 ]] || { usage >&2; exit 2; }
stage=$1
shift
[[ "$stage" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail 'stage name must use letters, digits, dot, underscore or hyphen'
[[ "$stage" != . && "$stage" != .. ]] || fail 'stage name cannot be a dot path'

run_dir=
evidence=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --run)
      [[ $# -ge 2 && -z "$run_dir" ]] || { usage >&2; exit 2; }
      run_dir=$2
      shift 2
      ;;
    --evidence)
      [[ "$action" != begin && $# -ge 2 ]] || { usage >&2; exit 2; }
      evidence+=("$2")
      shift 2
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
done
[[ -n "$run_dir" && "$run_dir" == /* ]] || fail '--run must be an absolute path'

repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || fail 'run from inside a Git worktree'
repo_root=$(cd "$repo_root" && pwd -P)
case "$run_dir/" in
  "$repo_root/"*)
    git -C "$repo_root" check-ignore -q --no-index -- "$run_dir" \
      || fail 'run directory inside repository must be Git-ignored'
    git -C "$repo_root" check-ignore -q --no-index -- "$run_dir/logs" \
      || fail 'run logs inside repository must be Git-ignored'
    git -C "$repo_root" check-ignore -q --no-index -- "$run_dir/stages" \
      || fail 'stage artifacts inside repository must be Git-ignored'
    ;;
esac
[[ -d "$run_dir" ]] || fail '--run must be an existing directory'
run_dir=$(cd "$run_dir" && pwd -P)
case "$run_dir/" in
  "$repo_root/"*)
    git -C "$repo_root" check-ignore -q --no-index -- "$run_dir" \
      || fail 'resolved run directory inside repository must be Git-ignored'
    git -C "$repo_root" check-ignore -q --no-index -- "$run_dir/logs" \
      || fail 'resolved run logs inside repository must be Git-ignored'
    git -C "$repo_root" check-ignore -q --no-index -- "$run_dir/stages" \
      || fail 'resolved stage artifacts inside repository must be Git-ignored'
    ;;
esac

stage_dir=$run_dir/stages/$stage
state=$stage_dir/state.env
summary=$stage_dir/summary.md
patch=$stage_dir/diff.patch

build_tree() {
  local index_file=$1
  rm -f -- "$index_file"
  GIT_INDEX_FILE=$index_file git -C "$repo_root" read-tree HEAD
  GIT_INDEX_FILE=$index_file git -C "$repo_root" add -A -- .
  GIT_INDEX_FILE=$index_file git -C "$repo_root" write-tree
}

if [[ "$action" == begin ]]; then
  [[ ! -e "$stage_dir" ]] || fail "stage already exists: $stage_dir"
  temp_dir=$(mktemp -d "${TMPDIR:-/tmp}/stage-snapshot.XXXXXX")
  trap 'rm -rf -- "$temp_dir"' EXIT
  if head=$(git -C "$repo_root" rev-parse HEAD); then
    :
  else
    fail 'a commit-backed HEAD is required to capture a stage baseline'
  fi
  tree=$(build_tree "$temp_dir/index")
  [[ $(git -C "$repo_root" rev-parse HEAD) == "$head" ]] || fail 'HEAD changed while capturing stage baseline'
  rm -rf -- "$temp_dir"
  trap - EXIT
  mkdir -p -- "$run_dir/stages"
  mkdir -- "$stage_dir" || fail "could not create stage directory: $stage_dir"
  {
    printf 'base_head=%s\n' "$head"
    printf 'base_tree=%s\n' "$tree"
    printf 'started_at=%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  } > "$state"
  printf 'SNAPSHOT STARTED\nstage: %s\nbase_head: %s\nbase_tree: %s\nartifacts: %s\n' \
    "$stage" "$head" "$tree" "$stage_dir"
  exit 0
fi

[[ -f "$state" ]] || fail "missing begin snapshot: $stage_dir"
base_head=
base_tree=
started_at=
while IFS='=' read -r key value; do
  case "$key" in
    base_head) base_head=$value ;;
    base_tree) base_tree=$value ;;
    started_at) started_at=$value ;;
    *) fail "invalid state key: $key" ;;
  esac
done < "$state"
[[ "$base_head" =~ ^[0-9a-f]{40,64}$ ]] || fail 'invalid base_head in state'
[[ "$base_tree" =~ ^[0-9a-f]{40,64}$ ]] || fail 'invalid base_tree in state'
[[ -n "$started_at" ]] || fail 'missing started_at in state'
head=$(git -C "$repo_root" rev-parse HEAD)
[[ "$head" == "$base_head" ]] || fail "HEAD changed during stage: expected $base_head, found $head"
mkdir "$stage_dir/.snapshot.lock" || fail "snapshot operation already in progress: $stage_dir"
temp_dir=
output_dir=
cleanup() {
  [[ -z "$temp_dir" ]] || rm -rf -- "$temp_dir"
  [[ -z "$output_dir" ]] || rm -rf -- "$output_dir"
  rm -rf -- "$stage_dir/.snapshot.lock"
}
trap cleanup EXIT

case "$run_dir/" in
  "$repo_root/"*)
    git -C "$repo_root" check-ignore -q --no-index -- "$stage_dir" \
      || fail "stage artifacts must be Git-ignored: $stage_dir"
    ;;
esac

snapshot_version=1
if [[ "$action" == finish ]]; then
  [[ ! -e "$summary" ]] || fail "stage already finished; use refresh: $stage_dir"
else
  [[ -f "$summary" ]] || fail "stage has no finished snapshot to refresh: $stage_dir"
  previous_version=$(sed -n 's/^- snapshot_version: //p' "$summary")
  [[ "$previous_version" =~ ^[0-9]+$ ]] || fail 'invalid snapshot_version in summary'
  snapshot_version=$((previous_version + 1))
fi

evidence_names=()
evidence_paths=()
for item in "${evidence[@]}"; do
  [[ "$item" == *=* ]] || fail "evidence must be name=path: $item"
  name=${item%%=*}
  path=${item#*=}
  [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail "invalid evidence name: $name"
  [[ "$path" == /* && -f "$path" ]] || fail "evidence path must be an absolute file path: $path"
  source_dir=$(cd "$(dirname "$path")" && pwd -P)
  source_path=$source_dir/${path##*/}
  case "$source_path" in
    "$repo_root/"*)
      git -C "$repo_root" check-ignore -q --no-index -- "$source_path" \
        || fail "evidence inside the repository must be Git-ignored: $path"
      ;;
  esac
  for existing in "${evidence_names[@]}"; do
    [[ "$existing" != "$name" ]] || fail "duplicate evidence name: $name"
  done
  evidence_names+=("$name")
  evidence_paths+=("$path")
done

temp_dir=$(mktemp -d "${TMPDIR:-/tmp}/stage-snapshot.XXXXXX")
output_dir=$(mktemp -d "$stage_dir/.snapshot.XXXXXX")
end_tree=$(build_tree "$temp_dir/index")
[[ $(git -C "$repo_root" rev-parse HEAD) == "$head" ]] || fail 'HEAD changed while capturing stage result'
git -C "$repo_root" diff --binary --full-index --no-ext-diff --no-renames \
  "$base_tree" "$end_tree" > "$output_dir/diff.patch"

added=0
changed=0
deleted=0
files=()
while IFS= read -r -d '' status && IFS= read -r -d '' path; do
  case "$status" in
    A) added=$((added + 1)); kind=added ;;
    D) deleted=$((deleted + 1)); kind=deleted ;;
    *) changed=$((changed + 1)); kind=changed ;;
  esac
  printf -v quoted '%q' "$path"
  files+=("- $kind: $quoted")
done < <(git -C "$repo_root" diff --name-status -z --no-renames "$base_tree" "$end_tree")

if [[ ${#evidence[@]} -gt 0 ]]; then
  mkdir -p -- "$output_dir/evidence"
fi
evidence_list=()
for index in "${!evidence_names[@]}"; do
  name=${evidence_names[$index]}
  source_path=${evidence_paths[$index]}
  basename=${source_path##*/}
  if [[ "$basename" == *.* ]]; then
    extension=.${basename##*.}
  else
    extension=
  fi
  destination=$output_dir/evidence/$name$extension
  [[ ! -e "$destination" ]] || fail "evidence names collide at: $destination"
  cp -- "$source_path" "$destination"
  printf -v quoted '%q' "$stage_dir/evidence/$name$extension"
  evidence_list+=("- $name: $quoted")
done

patch_bytes=$(wc -c < "$output_dir/diff.patch" | tr -d '[:space:]')
{
  printf '# Stage snapshot: %s\n\n' "$stage"
  printf '%s\n' "- snapshot_version: $snapshot_version" \
    "- base_head: $base_head" "- end_head: $head" \
    "- base_tree: $base_tree" "- end_tree: $end_tree" \
    "- started_at: $started_at" \
    "- finished_at: $(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "- files: $((added + changed + deleted)) (added $added, changed $changed, deleted $deleted)" \
    "- patch_bytes: $patch_bytes" \
    "- patch: $patch"
  printf '\n## Changed paths\n\n'
  if [[ ${#files[@]} -eq 0 ]]; then
    printf '%s\n' 'No file changes.'
  else
    printf '%s\n' "${files[@]}"
  fi
  printf '\n## Evidence\n\n'
  if [[ ${#evidence_list[@]} -eq 0 ]]; then
    printf '%s\n' 'No evidence files attached.'
  else
    printf '%s\n' "${evidence_list[@]}"
  fi
} > "$output_dir/summary.md"

trap 'rm -rf -- "$temp_dir" "$output_dir" "$stage_dir/.snapshot.lock"' EXIT
if [[ -e "$stage_dir/evidence" ]]; then
  rm -rf -- "$stage_dir/evidence"
fi
if [[ -d "$output_dir/evidence" ]]; then
  mv -- "$output_dir/evidence" "$stage_dir/evidence"
fi
mv -- "$output_dir/diff.patch" "$patch"
mv -- "$output_dir/summary.md" "$summary"
rmdir -- "$stage_dir/.snapshot.lock"
printf 'SNAPSHOT %s\nstage: %s\nversion: %s\nfiles: %s (added %s, changed %s, deleted %s)\npatch_bytes: %s\nsummary: %s\npatch: %s\n' \
  "$action" "$stage" "$snapshot_version" "$((added + changed + deleted))" \
  "$added" "$changed" "$deleted" "$patch_bytes" "$summary" "$patch"
if [[ ${#evidence_list[@]} -gt 0 ]]; then
  printf 'evidence: %s\n' "$stage_dir/evidence"
fi
