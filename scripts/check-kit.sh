#!/usr/bin/env bash
set -euo pipefail

kit=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
failures=0

fail() {
  printf 'FAIL %s\n' "$*" >&2
  failures=$((failures + 1))
}

frontmatter() {
  awk -v key="$1" '
    NR == 1 && $0 != "---" { exit }
    NR > 1 && $0 == "---" { exit }
    NR > 1 && index($0, key ":") == 1 {
      sub("^" key ":[ \t]*", "")
      sub("\r$", "")
      print
      exit
    }
  ' "$2"
}

declare -A skill_of=()
skills=0
while IFS= read -r -d '' file; do
  rel=${file#"$kit"/}
  name=$(frontmatter name "$file")
  description=$(frontmatter description "$file")
  if [[ -z $name ]]; then
    fail "$rel: нет name во frontmatter"
    continue
  fi
  [[ -n $description ]] || fail "$rel: нет description во frontmatter"
  case $description in
    \"*|\'*) ;;
    *": "*) fail "$rel: description содержит ': ' без кавычек — YAML сломается" ;;
  esac
  [[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] || fail "$rel: name '$name' содержит недопустимые символы"
  if [[ -n ${skill_of[$name]:-} ]]; then
    fail "skill '$name' объявлен дважды: ${skill_of[$name]}, $rel"
  else
    skill_of[$name]=$rel
  fi
  skills=$((skills + 1))
  case $rel in
    skills/departments/SKILL.md)
      [[ $name == departments ]] || fail "$rel: name должен быть departments"
      ;;
    skills/*/*/SKILL.md)
      dept=${rel#skills/}
      dept=${dept%%/*}
      dir_name=${rel#skills/"$dept"/}
      dir_name=${dir_name%%/*}
      [[ $name == "$dir_name" ]] || fail "$rel: name '$name' должен совпадать с именем каталога '$dir_name'"
      [[ $name == "$dept"-* ]] || fail "$rel: name '$name' должен начинаться с '$dept-'"
      ;;
    *)
      fail "$rel: skill должен лежать в skills/departments/ или skills/<dept>/<name>/"
      ;;
  esac
done < <(find "$kit/skills" -name SKILL.md -print0 | sort -z)

departments=0
for dir in "$kit"/departments/*/; do
  [[ -d $dir ]] || continue
  dept=$(basename "$dir")
  rel=departments/$dept/README.md
  departments=$((departments + 1))
  if [[ ! -f $kit/$rel ]]; then
    fail "$rel: отсутствует"
    continue
  fi
  grep -q '^## Зона ответственности' "$kit/$rel" || fail "$rel: нет раздела 'Зона ответственности'"
  grep -q '^## Роли' "$kit/$rel" || fail "$rel: нет раздела 'Роли'"
  grep -q "departments/$dept/" "$kit/skills/departments/SKILL.md" \
    || fail "departments/$dept не упомянут в skills/departments/SKILL.md"
  if [[ -d $kit/skills/$dept ]]; then
    grep -q '^## Глава' "$kit/$rel" || fail "$rel: нет раздела 'Глава'"
    [[ -f $kit/skills/$dept/$dept-head/SKILL.md ]] \
      || fail "$dept: нет регламента главы skills/$dept/$dept-head/SKILL.md"
  fi
done

for dir in "$kit"/skills/*/; do
  [[ -d $dir ]] || continue
  dept=$(basename "$dir")
  [[ $dept == departments ]] && continue
  readme=departments/$dept/README.md
  if [[ ! -f $kit/$readme ]]; then
    fail "skills/$dept: нет $readme"
    continue
  fi
  for role_dir in "$dir"*/; do
    [[ -f $role_dir/SKILL.md ]] || continue
    role=$(basename "$role_dir")
    grep -q "skills/$dept/$role/" "$kit/$readme" \
      || fail "$readme не ссылается на skills/$dept/$role/"
  done
done

agents=0
heads=0
declare -A head_for=()
declare -A agent_of=()
for file in "$kit"/agents/*.md; do
  [[ -f $file ]] || continue
  rel=${file#"$kit"/}
  base=$(basename "$file" .md)
  name=$(frontmatter name "$file")
  description=$(frontmatter description "$file")
  skills_field=$(frontmatter skills "$file")
  model=$(frontmatter model "$file")
  extensions=$(frontmatter extensions "$file")
  tools_field=$(frontmatter tools "$file")
  display_name=$(frontmatter display_name "$file")
  allowed=$(frontmatter allowed_subagents "$file")
  thinking=$(frontmatter thinking "$file")
  disallowed=$(frontmatter disallowed_tools "$file")
  disallowed_norm=${disallowed// /}
  agents=$((agents + 1))

  is_head=0
  dept=
  if [[ $skills_field == *-head ]]; then
    head_dept=${skills_field%-head}
    if [[ -f $kit/departments/$head_dept/README.md ]]; then
      is_head=1
      dept=$head_dept
    fi
  fi
  [[ -n $dept ]] || dept=${name%%-*}

  [[ $name != main ]] || fail "$rel: name 'main' зарезервирован для основного чата"
  [[ $name == "$base" ]] || fail "$rel: name '$name' не совпадает с именем файла"
  [[ $name =~ ^[a-z0-9][a-z0-9-]*$ ]] || fail "$rel: name '$name' содержит недопустимые символы"
  [[ -n $description ]] || fail "$rel: нет description"
  case $description in
    \"*|\'*) ;;
    *": "*) fail "$rel: description содержит ': ' без кавычек — YAML сломается" ;;
  esac
  [[ -n $model ]] || fail "$rel: нет model"
  if [[ $extensions == false ]]; then
    :
  elif [[ $extensions == "[builtin:mcp, builtin:codemode]" &&
          $tools_field == *codemode* &&
          $tools_field == *mcp__bladebro* ]]; then
    :
  else
    fail "$rel: extensions должен быть false; браузерной роли нужен [builtin:mcp, builtin:codemode] и codemode + mcp__bladebro* в tools"
  fi
  if [[ -n ${agent_of[$name]:-} ]]; then
    fail "$rel: name '$name' уже объявлен в ${agent_of[$name]}"
  else
    agent_of[$name]=$rel
  fi

  if ((is_head)); then
    [[ -n ${skill_of[$skills_field]:-} ]] || fail "$rel: нет skill с name '$skills_field'"
    [[ -n $display_name ]] || fail "$rel: у главы нет display_name"
    [[ -n $allowed ]] || fail "$rel: у главы нет allowed_subagents"
    case $allowed in
      all|'*'|true) fail "$rel: allowed_subagents не может быть '$allowed'" ;;
    esac
    if [[ -n ${head_for[$dept]:-} ]]; then
      fail "$rel: у отдела '$dept' уже есть глава ${head_for[$dept]}"
    else
      head_for[$dept]=$name
    fi
    heads=$((heads + 1))
    # Опрос ребёнка — главный источник лишних часов: инструмент запрещён регламентом,
    # поэтому он закрывается здесь, а не уговором в тексте.
    for blocked in get_subagent_result steer_subagent; do
      case ",$disallowed_norm," in
        *",$blocked,"*) ;;
        *) fail "$rel: главе нужен '$blocked' в disallowed_tools — иначе она опрашивает роли" ;;
      esac
    done
    IFS=',' read -ra children <<< "$allowed"
    for child in "${children[@]}"; do
      child=${child#"${child%%[![:space:]]*}"}
      child=${child%"${child##*[![:space:]]}"}
      [[ -n $child ]] || continue
      if [[ $child != "$dept"-* ]]; then
        fail "$rel: allowed_subagents '$child' не из отдела '$dept'"
      fi
      if [[ $child == "$name" ]]; then
        fail "$rel: глава не может делегировать себе"
      fi
      [[ -f $kit/agents/$child.md ]] || fail "$rel: allowed_subagents '$child': нет agents/$child.md"
    done
    if [[ -n $display_name ]]; then
      head_section=$(awk '/^## Глава/{on=1; next} /^## /{on=0} on' \
        "$kit/departments/$dept/README.md")
      printf '%s\n' "$head_section" | grep -qF "$display_name" \
        || fail "$rel: имя '$display_name' не упомянуто в разделе 'Глава' departments/$dept/README.md"
    fi
  else
    [[ -n ${skill_of[$name]:-} ]] || fail "$rel: нет skill с name '$name'"
    [[ $skills_field == "$name" ]] || fail "$rel: skills '$skills_field' должен совпадать с name"
    [[ -f $kit/departments/$dept/README.md ]] || fail "$rel: отдел '$dept' не найден в departments/"
    [[ -z $allowed ]] || fail "$rel: allowed_subagents разрешён только главе"
  fi

  # Пустое thinking у роли означает наследование уровня от текущей сессии: та же роль
  # работает то на max, то на high, и бюджет времени ничего не значит. Уровень закрепляется.
  [[ -n $thinking ]] || fail "$rel: нет thinking — без него роль наследует уровень сессии"
  case $thinking in
    max)
      case $name in
        design-ui|design-brand) ;;
        *) fail "$rel: thinking 'max' только для design-ui и design-brand, остальным high" ;;
      esac
      ;;
  esac
done

for dir in "$kit"/departments/*/; do
  [[ -d $dir ]] || continue
  dept=$(basename "$dir")
  [[ -d $kit/skills/$dept ]] || continue
  [[ -n ${head_for[$dept]:-} ]] \
    || fail "$dept: нет адаптера главы с skills: '$dept-head'"
done

# Гейт — рабочий инструмент, а не абзац в регламенте: без скрипта и его теста сдача неполная.
if [[ -f $kit/skills/integration/references/gate.sh ]]; then
  [[ -x $kit/skills/integration/references/gate.sh ]] \
    || fail "skills/integration/references/gate.sh: нет бита исполнения"
  [[ -f $kit/skills/integration/references/test-gate.sh ]] \
    || fail "skills/integration/references/test-gate.sh: нет теста гейта"
  [[ -x $kit/skills/integration/references/test-gate.sh ]] \
    || fail "skills/integration/references/test-gate.sh: нет бита исполнения"
  grep -q 'references/gate.sh' "$kit/departments/integration/README.md" \
    || fail "departments/integration/README.md: гейт не упомянут в контракте отдела"
  grep -q 'references/gate.sh' "$kit/skills/integration/integration-worker/SKILL.md" \
    || fail "skills/integration/integration-worker/SKILL.md: worker не обязан запускать гейт"
fi

for file in "$kit"/departments/*/README.md; do
  [[ -f $file ]] || continue
  rel=${file#"$kit"/}
  while IFS= read -r path; do
    [[ $path == *'<'* || $path == *'>'* || $path == *'*'* || $path == *'$'* ]] && continue
    [[ $path == skills/* || $path == agents/* || $path == departments/* || $path == scripts/* ]] || continue
    [[ -e $kit/$path ]] || fail "$rel: ссылка на отсутствующий путь '$path'"
  done < <(grep -o '`[^`]*`' "$file" | tr -d '`')
done

if ((failures > 0)); then
  printf 'FAILED: %d\n' "$failures" >&2
  exit 1
fi
printf 'OK: %d skills, %d отделов, %d агентов, глав: %d\n' "$skills" "$departments" "$agents" "$heads"
