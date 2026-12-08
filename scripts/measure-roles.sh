#!/usr/bin/env bash
# Замер ролей по логам сессий pi: время, ходы, инструменты, reasoning и кеш промпта.
#
#   ./scripts/measure-roles.sh                    все роли, последние 45 дней
#   ./scripts/measure-roles.sh --days 14          окно в днях
#   ./scripts/measure-roles.sh --role uncle-bob   одна или несколько ролей (можно через запятую)
#   ./scripts/measure-roles.sh --sessions DIR     другой каталог сессий
#   ./scripts/measure-roles.sh --json             машинный вывод
#
# Замер нужен, чтобы «стало быстрее» проверялось числами: колонка «бюджет» — порог (минуты /
# ходы) из самого скрипта, пометка «ПРЕВЫШЕН» — медиана выше. Сессии читаются только на чтение.
# Колонка «ожидание» отделяет `get_subagent_result` и `steer_subagent` от настоящей работы.

set -euo pipefail

days=45
role_filter=
sessions=${PI_SESSIONS_DIR:-$HOME/.pi/agent/sessions}
format=table

while (($#)); do
  case $1 in
    --days) days=${2:?--days требует число}; shift 2 ;;
    --days=*) days=${1#*=}; shift ;;
    --role) role_filter=${2:?--role требует имя}; shift 2 ;;
    --role=*) role_filter=${1#*=}; shift ;;
    --sessions) sessions=${2:?--sessions требует путь}; shift 2 ;;
    --sessions=*) sessions=${1#*=}; shift ;;
    --json) format=json; shift ;;
    -h|--help) sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'usage: %s [--days N] [--role R[,R]] [--sessions DIR] [--json]\n' "$0" >&2; exit 2 ;;
  esac
done

[[ -d $sessions ]] || { printf 'нет каталога сессий: %s\n' "$sessions" >&2; exit 2; }
command -v python3 >/dev/null 2>&1 || { printf 'нужен python3\n' >&2; exit 2; }

kit=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)
exec python3 - "$sessions" "$days" "$role_filter" "$format" "$kit" <<'PY'
import json
import glob
import os
import statistics as st
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta

sessions, days, role_filter, fmt = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4]
kit = sys.argv[5]


def kit_roles():
    """Роли набора = каталоги регламентов плюс имена адаптеров глав."""
    names = set()
    for path in glob.glob(os.path.join(kit, 'skills', '*', '*', 'SKILL.md')):
        names.add(os.path.basename(os.path.dirname(path)))
    for path in glob.glob(os.path.join(kit, 'agents', '*.md')):
        names.add(os.path.basename(path)[:-3])
    return names
wanted = {r.strip() for r in role_filter.split(',') if r.strip()}

# Инструменты опроса ребёнка из родителя: они измеряют ожидание, а не работу.
WAIT_TOOLS = {'get_subagent_result', 'steer_subagent'}

BUDGET = {
    'integration-worker': (15, 20),
    'integration-reviewer': (5, 10),
    'uncle-bob': (20, 15),
    'seo-semanticist': (15, 20),
    'seo-researcher': (15, 20),
    'seo-worker': (10, 12),
    'seo-auditor': (10, 15),
    'mrt': (20, 15),
    'design-ui': (25, 40),
    'design-brand': (25, 40),
    'dan-mumford': (20, 15),
    'research-scout': (10, 20),
    'research-analyst': (10, 20),
    'sherlock': (15, 15),
}


def iso(text):
    return datetime.fromisoformat(text.replace('Z', '+00:00'))


def collect():
    rows = []
    for path in glob.glob(os.path.join(sessions, '*', '*.jsonl')):
        name = None
        started = None
        last = None
        turns = 0
        tools = Counter()
        wait_ms = 0
        work_ms = 0
        reasoning = []
        cache_hits = 0
        prompts = []
        models = set()
        try:
            with open(path, encoding='utf-8', errors='replace') as handle:
                for line in handle:
                    try:
                        record = json.loads(line)
                    except ValueError:
                        continue
                    kind = record.get('type')
                    if kind == 'session_info' and name is None:
                        name = record.get('name')
                    stamp = record.get('timestamp')
                    when = iso(stamp) if stamp else None
                    if when and kind == 'session':
                        started = when
                    if kind != 'message':
                        continue
                    if when:
                        last = when
                    message = record.get('message') or {}
                    if message.get('role') == 'assistant':
                        turns += 1
                        usage = message.get('usage') or {}
                        reasoning.append(usage.get('reasoning', 0) or 0)
                        prompts.append((usage.get('input', 0) or 0) + (usage.get('cacheRead', 0) or 0)
                                       + (usage.get('cacheWrite', 0) or 0))
                        if usage.get('cacheRead'):
                            cache_hits += 1
                        if message.get('model'):
                            models.add(message['model'])
                    elif message.get('role') == 'toolResult':
                        tool = message.get('toolName') or '?'
                        tools[tool] += 1
                        ms = message.get('durationMs') or 0
                        if tool in WAIT_TOOLS:
                            wait_ms += ms
                        else:
                            work_ms += ms
        except OSError:
            continue
        if not started or not last:
            continue
        rows.append({
            'role': (name or 'main').split('#')[0],
            'wall_min': (last - started).total_seconds() / 60,
            'turns': turns,
            'tools': sum(tools.values()),
            'work_s': work_ms / 1000,
            'wait_s': wait_ms / 1000,
            'reasoning_med': st.median(reasoning) if reasoning else 0,
            'reasoning_p90': sorted(reasoning)[int(len(reasoning) * 0.9) - 1] if reasoning else 0,
            'cache_hit_pct': 100 * cache_hits / turns if turns else 0,
            'prompt_med': st.median(prompts) if prompts else 0,
            'model': sorted(models)[0] if models else '',
            'day': started.date().isoformat(),
            'mix': tools.most_common(5),
        })
    return rows


rows = collect()
if not rows:
    print('нет сессий в %s' % sessions, file=sys.stderr)
    sys.exit(1)

newest = max(datetime.fromisoformat(r['day']) for r in rows)
cutoff = (newest - timedelta(days=days)).date().isoformat()
official = kit_roles()
rows = [r for r in rows if r['day'] >= cutoff and r['role'] != 'main']
if wanted:
    rows = [r for r in rows if r['role'] in wanted]
elif fmt != 'json':
    rows = [r for r in rows if r['role'] in official]
if not rows:
    print('нет сессий под фильтр за %d дней' % days, file=sys.stderr)
    sys.exit(1)

grouped = defaultdict(list)
for row in rows:
    grouped[row['role']].append(row)

summary = []
for role, items in grouped.items():
    wall = sorted(r['wall_min'] for r in items)
    turns = sorted(r['turns'] for r in items)
    budget = BUDGET.get(role)
    summary.append({
        'role': role,
        'runs': len(items),
        'wall_med': round(st.median(wall), 1),
        'wall_p90': round(wall[int(len(wall) * 0.9) - 1], 1),
        'turns_med': int(st.median(turns)),
        'work_min': round(sum(r['work_s'] for r in items) / 60, 1),
        'wait_min': round(sum(r['wait_s'] for r in items) / 60, 1),
        'reasoning_p90': int(st.median([r['reasoning_p90'] for r in items])),
        'cache_hit_pct': round(st.mean([r['cache_hit_pct'] for r in items])),
        'prompt_med': int(st.median([r['prompt_med'] for r in items])),
        'model': items[0]['model'],
        'budget_min': budget[0] if budget else None,
        'budget_turns': budget[1] if budget else None,
        'over_budget': (budget is not None and st.median(wall) > budget[0]) or
                       (budget is not None and st.median(turns) > budget[1]),
    })

summary.sort(key=lambda s: -s['wall_med'])

if fmt == 'json':
    json.dump({'days': days, 'sessions': len(rows), 'roles': summary},
              sys.stdout, ensure_ascii=False, indent=2)
    sys.stdout.write('\n')
    sys.exit(0)

print('сессий: %d, окно: %d дней до %s' % (len(rows), days, newest.date()))
print()
head = f"{'роль':22s} {'прогонов':>8s} {'wall med':>9s} {'p90':>6s} {'ходов':>6s} " \
       f"{'работа':>7s} {'ожидание':>9s} {'reason p90':>11s} {'кеш':>5s} {'промпт':>7s}  бюджет"
print(head)
print('-' * len(head))
for s in summary:
    budget = ''
    if s['budget_min'] is not None:
        budget = f"{s['budget_min']} мин / {s['budget_turns']} ходов"
        budget += '  ПРЕВЫШЕН' if s['over_budget'] else ''
    print(f"{s['role']:22s} {s['runs']:8d} {s['wall_med']:9.1f} {s['wall_p90']:6.1f} {s['turns_med']:6d} "
          f"{s['work_min']:7.1f} {s['wait_min']:9.1f} {s['reasoning_p90']:11d} "
          f"{s['cache_hit_pct']:4d}% {s['prompt_med']:7,d}  {budget}")

total_wait = sum(s['wait_min'] for s in summary)
if total_wait >= 1:
    print()
    print(f'ожидание на опросе ролей: {total_wait:.0f} мин за окно — это время, которое не тратится на работу')
PY
