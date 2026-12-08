# Отдел разработки и интеграции

## Зона ответственности

Реализация, исправление дефектов и интеграция изменений в кодовых проектах. Отдел владеет
инженерной работой и её локальными гейтами; решения о продуктовых контрактах остаются за
пользователем.

## Глава

Дядя Боб (Роберт Мартин) — `uncle-bob`, адаптер `agents/uncle-bob.md`; регламент
`skills/integration/integration-head/SKILL.md`. Известен работами по чистой архитектуре и практике
разработки. Нативно запускается через `@uncle-bob`. Планирует работу отдела, запускает
`integration-worker` и `integration-reviewer` через вложенный `Agent` и принимает результат.
Модель — `a6api/gpt-6.1-sol`.

## Роли

| Роль | Регламент | Pi-адаптер | Модель |
|---|---|---|---|
| head (Дядя Боб) | `skills/integration/integration-head/SKILL.md` | `agents/uncle-bob.md` | `a6api/gpt-6.1-sol` |
| worker | `skills/integration/integration-worker/SKILL.md` | `agents/integration-worker.md` | `commandcode/deepseek/deepseek-v4.1-flash` |
| reviewer | `skills/integration/integration-reviewer/SKILL.md` | `agents/integration-reviewer.md` | `a6api/gpt-6.1-sol` |

Гейт отдела: `skills/integration/references/gate.sh`, тест —
`skills/integration/references/test-gate.sh`.

## Быстрый маршрут

Для одной небольшой задачи глава отдела не нужен: координатор напрямую запускает
`integration-worker` с целью, owned paths и одним focused gate. Одну задачу не дробят на лейны
ради процесса. `uncle-bob` (Дядя Боб) подключается для нескольких швов, неоднозначного решения
или независимой приёмки: глава планирует, запускает worker/reviewer и возвращает итог.
`integration-reviewer` запускается по запросу или при повышенном риске: публичный контракт,
security, миграции, широкая интеграция. Он проверяет переданный diff и критерии, а не весь
репозиторий.

## Гейты

Гейт правки — один вызов вместо серии команд: `skills/integration/references/gate.sh`. Он сам
сверяет `git diff --check`, owned и protected paths, лимит 300 строк, TODO/FIXME, отладочный
вывод, подавления проверок и запускает focused-команду проекта через `--check`. Печатает
`PASS`/`FAIL` по проверкам, падает с кодом 1 при провале, есть `--json`.

```bash
KIT=.agents; [ -d "$KIT/skills/integration" ] || KIT=~/.agents
"$KIT/skills/integration/references/gate.sh" --owned src --protected Cargo.lock \
  --ignore docs/чужой-отчёт.md \
  --check 'cargo test --lib' --check 'cargo fmt --check' \
  --log-dir /tmp/gate
```

В `--check` идут все команды приёмки, включая форматирование: зелёный тест не отменяет красный
`format:check`. `--ignore` называют чужие неотслеживаемые файлы, чтобы гейт не считал их своей
правкой; `.git/info/exclude` и удаление чужих файлов для этого не годятся.

Фактические команды проекта задаёт задача: `--check` получает тест, линтер или typecheck по
изменённому слою. Для малой задачи достаточно одного `--check`. Полный suite — после интеграции
нескольких швов или когда его требует риск/CI. Гейт на пустом diff считается провалом: он не
подтверждает ничего.

Reviewer проверяет только diff и acceptance, локальное исправление — один targeted проход, не
полный review заново. Snapshot-скрипты из `skills/integration/integration-head/scripts/`
применяются только для многоэтапной работы или когда reviewer нужен точный полный diff с
evidence. Сам гейт проверяется `skills/integration/references/test-gate.sh`.

## Ограничения

- Один writer на рабочую копию; параллельные writers — только в отдельных worktree и с разными
  owned paths.
- Глава не пишет код и не редактирует файлы: только планирует, запускает работников и проверяет
  результат. Полный suite и скриншоты за worker'а он не выполняет; focused gate приёмки — можно.
- Не подменяй модель роли и не запускай роль, которой нет в таблице выше.
- Commit, push, PR и публикация — только по явному разрешению пользователя.
