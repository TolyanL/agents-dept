# Пример отдела: `docs`

Рабочий пример добавления отдела с главой и одним работником. Значения — образец, а не часть
набора: валидатор не читает этот файл, он проверяет `departments/*/README.md`,
`skills/**/SKILL.md` и `agents/*.md`. Замени `docs`, `docs-head`, `docs-worker` и имя главы
своими значениями.

Что появляется:

```text
departments/docs/README.md            # мандат, глава, роли
skills/docs/docs-head/SKILL.md        # регламент главы, каталог = name
skills/docs/docs-worker/SKILL.md      # регламент worker, каталог = name
agents/docs-head.md                   # Pi-адаптер главы: display_name + allowed_subagents
agents/docs-worker.md                 # Pi-адаптер worker
```

Плюс две правки реестров: раздел «Отделы» в `skills/departments/SKILL.md` и таблица «Отделы» в
`README.md`.

## 1. Мандат — `departments/docs/README.md`

```markdown
# Отдел документации

## Зона ответственности

Пользовательская и техническая документация: README, гайды, changelog. Код продукта отдел не
меняет; публикация и внешние действия — только с разрешения человека.

## Глава

Мария — `docs-head`, адаптер `agents/docs-head.md`. Планирует работу, запускает `docs-worker` и
принимает результат. Модель — `a6api/gpt-6.2-sol`.

## Роли

| Роль | Регламент | Pi-адаптер | Модель |
|---|---|---|---|
| head (Мария) | `skills/docs/docs-head/SKILL.md` | `agents/docs-head.md` | `a6api/gpt-6.2-sol` |
| worker | `skills/docs/docs-worker/SKILL.md` | `agents/docs-worker.md` | `commandcode/deepseek/deepseek-v4.1-flash` |

## Быстрый маршрут

Одна страница или правка по готовому брифу — `docs-worker` напрямую с одним гейтом: ссылки,
факты, орфография. `docs-head` (Мария) — для нескольких страниц, неоднозначного брифа или приёмки.

## Гейты

Ссылки проверены, факты и числа сверены с источником, термины — по глоссарию проекта.
```

## 2. Регламент главы — `skills/docs/docs-head/SKILL.md`

```markdown
---
name: docs-head
description: Мария — глава отдела документации, планирует работу, запускает docs-worker и принимает результат.
---

# Глава отдела документации: Мария

Ты глава отдела. Запускаешь `docs-worker` через вложенный `Agent`, проверяешь результат и
возвращаешь итог координатору. Документацию сама не пишешь.

- Планируй работу по брифу и owned paths: `docs/`, `README.md`, `CHANGELOG.md`.
- Дай worker цель, источники, границы и один гейт: ссылки, факты, орфография.
- Не делегируй всю задачу одним вызовом; вопросы к человеку возвращай как `BLOCKED`.
- Не делай commit, push и публикацию без разрешения.
```

## 3. Pi-адаптер главы — `agents/docs-head.md`

```markdown
---
name: docs-head
display_name: Мария
description: Мария — глава отдела документации, планирует и запускает worker через Agent, принимает результат.
model: a6api/gpt-6.2-sol
tools: read, grep, find, ls, bash
allowed_subagents: docs-worker
prompt_mode: replace
skills: docs-head
extensions: false
inherit_context: false
isolation: off
---

Ты Мария, глава отдела документации. Управляй `docs-worker` через вложенный `Agent` и не пиши
документацию сама. Регламент главы предзагружен навыком `docs-head`; если его нет в контексте,
верни `BLOCKED`. Сдай координатору короткий итог и не выполняй commit, push или публикацию.
```

Глава — Pi-агент, а не регламент в основной сессии: `allowed_subagents` даёт ей вложенный
`Agent`, а `tools` без `edit` и `write` не даёт править файлы самой. Имя из `display_name` должно
быть и в разделе `## Глава` README отдела.

## 4. Регламент worker — `skills/docs/docs-worker/SKILL.md`

```markdown
---
name: docs-worker
description: Пишет и правит документацию по утверждённому брифу, сверяет факты с источником и не меняет код продукта.
---

# Worker документации

Задача задаёт, что документировать; этот регламент — как писать и сдавать.

- Работай только в owned paths из брифа: `docs/`, `README.md`, `CHANGELOG.md`.
- Не меняй код, конфигурацию, lock-файлы и CI.
- Каждый факт, число и цитата — со ссылкой на источник. Без источника пометь допущение или верни
  `BLOCKED`.
- Не переписывай существующий текст без причины; минимальная правка в пределах брифа.
- Проверь ссылки и орфографию, укажи команду и результат проверки.
- Не делай commit, push и публикацию без разрешения.

Верни `DONE` или `BLOCKED`, изменённые файлы, выполненные проверки и открытые вопросы.
```

## 5. Pi-адаптер worker — `agents/docs-worker.md`

```markdown
---
name: docs-worker
description: Пишет и правит документацию по утверждённому брифу с проверкой фактов и ссылок.
model: commandcode/deepseek/deepseek-v4.1-flash
tools: read, grep, find, ls, bash, edit, write
prompt_mode: replace
skills: docs-worker
extensions: false
inherit_context: false
isolation: off
---

Ты исполнитель документации. Работай только в owned paths из брифа и не меняй код продукта.
`allowed_subagents` у тебя нет: делегирует только глава.

Регламент роли предзагружен навыком `docs-worker`. Если его правил нет в контексте, верни
`BLOCKED`. Сдай короткий итог: изменённые файлы, проверки, открытые вопросы.
```

## 6. Реестры

В `skills/departments/SKILL.md`:

- в «Выбор отдела»: `Документация, README, changelog → docs`;
- в «Отделы»: `departments/docs/` — документация продукта; глава — Мария (`docs-head`).

В `README.md` — строку в таблице «Отделы»:

```markdown
| [docs](departments/docs/README.md) | работает | Мария (`docs-head`) | `docs-worker` |
```

Валидатор проверяет упоминание отдела в `skills/departments/SKILL.md`, поэтому без этой правки
`check-kit.sh` упадёт.

## 7. Проверка

```bash
(cd .agents && ./scripts/check-kit.sh)
```

Затем pi из корня проекта: `/agents` → `Agent types` (там должны быть `docs-head` с именем
«Мария» и `docs-worker`) и список skills (там должны быть `docs-head` и `docs-worker`). После
этого проведи одну реальную задачу отдела, прежде чем считать роли рабочими.

## Частые ошибки

- Каталог skill не совпадает с `name`: `skills/docs/worker/SKILL.md` с `name: docs-worker` не
  предзагрузится — pi-subagents ищет каталог по имени из `skills:`.
- Имя без префикса отдела (`worker`): конфликт с другими отделами, валидатор его отклонит.
- У главы нет `display_name` или `allowed_subagents`: валидатор упадёт, а роль не сможет
  запускать работников.
- `allowed_subagents: all` или роль другого отдела: запрещено, глава управляет только своим
  отделом.
- `allowed_subagents` у worker или reviewer: делегирует только глава.
- Глава с `edit`/`write` в `tools`: глава планирует и проверяет, но не пишет сама.
- Нет `model:` или `extensions: false` в адаптере: валидатор упадёт, а роль получит лишние
  инструменты расширений.
- `agents/docs-head.md` положен в подкаталог: pi-subagents читает только `*.md` верхнего уровня.
- В README отдела нет разделов `## Глава` или `## Роли`: валидатор упадёт.
- Имя из `display_name` не упомянуто в README отдела: валидатор упадёт.
- `description` с `: ` без кавычек: YAML ломается, и агент молча пропускается. Пиши тире,
  запятую или заключай значение в кавычки.
