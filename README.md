# Система отделов агентов

Комплект для pi: главный координатор [`departments`](skills/departments/SKILL.md) выбирает отдел,
запускает его главу или роль и отдаёт пользователю один результат. Отдел — это мандат
(`departments/<name>/README.md`, контракт — [`departments/README.md`](departments/README.md)) плюс
глава, регламенты ролей в `skills/<name>/` и Pi-адаптеры в `agents/`.

В наборе четыре отдела: [разработки и интеграции](departments/integration/README.md), глава —
Дядя Боб (Роберт Мартин) в роли `uncle-bob`; [SEO](departments/seo/README.md), глава — Mr. T в
роли `mrt` с ролями researcher, worker и auditor; [дизайна](departments/design/README.md), глава —
Дэн Мамфорд в роли `dan-mumford` с ролями ui и brand; [исследований](departments/research/README.md),
глава — Шерлок Холмс в роли `sherlock` с ролями scout и analyst.

## Установка

Репозиторий и есть каталог `.agents` проекта. Из корня проекта:

```bash
git clone git@github.com:TolyanL/agents-dept.git .agents
```

Pi обнаруживает содержимое автоматически:

| Каталог | Кто читает | Область |
|---|---|---|
| `.agents/skills/**/SKILL.md` | pi (Agent Skills), включая родительские каталоги | проект |
| `.agents/agents/*.md` | pi-subagents | только текущий каталог |

Открой pi в корне проекта и подтверди доверие проекту: без него Pi не читает `.agents/skills`.
Затем `/reload` или новая сессия. Проверь:

- `/skill:departments` доступен;
- `/agents` → `Agent types`: `uncle-bob` (Дядя Боб), `integration-worker`,
  `integration-reviewer`, `mrt` (Mr. T), `seo-semanticist`, `seo-researcher`, `seo-worker`,
  `seo-auditor`, `dan-mumford` (Дэн Мамфорд), `design-ui` и `design-brand`, `sherlock`
  (Шерлок Холмс), `research-scout` и `research-analyst` с закреплёнными моделями
  (`a6api/gpt-6.1-sol`, `commandcode/deepseek/deepseek-v4.1-flash`).

Запускай pi из корня проекта: из подкаталога skills найдутся, а роли — нет. Если роль или модель
недоступна, не подменяй её молча.

Требования: pi, `@tintinweb/pi-subagents` для инструмента `Agent` (если его нет:
`pi install npm:@tintinweb/pi-subagents`), `maxSubagentDepth` ≥ 2 (по умолчанию 2) для вложенного
`Agent` у главы, `bash` и `git` для snapshot-скриптов.

Обновление — `git -C .agents pull`.

### Глобально, для всех проектов

```bash
git clone git@github.com:TolyanL/agents-dept.git ~/agents-dept
~/agents-dept/scripts/install.sh      # после каждого git pull — снова
```

Скрипт раскладывает набор в пользовательскую область pi: регламенты копией в
`~/.agents/skills/agents-dept`, каталог `~/.pi/agent/agents` линком на `agents/` набора. Копия, а
не симлинк, потому что pi-subagents отвергает симлинки при предзагрузке `skills:` — роль без
регламента вернёт `BLOCKED`. `--check` показывает расхождение с набором (exit 1), `--dry-run` —
план без изменений. Каталог `agents-dept` не задевает другие skills в `~/.agents/skills`, а
главный координатор находит корень набора как `.agents`, иначе `~/.agents`.

Клонировать набор прямо в `~/.agents` тоже можно: регламенты тогда уже лежат на месте, и скрипт
только линкует роли.

### В командном репозитории

```bash
git submodule add git@github.com:TolyanL/agents-dept.git .agents
```

Иначе добавь `.agents/` в `.gitignore`. Набор ожидает, что `.agents` — его корень: если у проекта
уже есть собственный `.agents/skills`, перенеси эти навыки в `.pi/skills` (стандартный проектный
каталог pi).

## Структура

```text
.agents/
├── AGENTS.md                             # правила сопровождения набора
├── skills/
│   ├── departments/SKILL.md              # главный координатор, name: departments
│   ├── integration/                      # отдел
│   │   ├── integration-head/SKILL.md     # регламент главы, name: integration-head + scripts/
│   │   ├── integration-worker/SKILL.md   # name: integration-worker
│   │   └── integration-reviewer/SKILL.md # name: integration-reviewer
│   ├── seo/                              # отдел
│   │   ├── seo-head/SKILL.md             # регламент главы, name: seo-head
│   │   ├── seo-semanticist/SKILL.md       # name: seo-semanticist + references/
│   │   ├── seo-researcher/SKILL.md       # name: seo-researcher + references/
│   │   ├── seo-worker/SKILL.md           # name: seo-worker
│   │   └── seo-auditor/SKILL.md          # name: seo-auditor
│   ├── research/                         # отдел
│   │   ├── research-head/SKILL.md        # регламент главы, name: research-head
│   │   ├── research-scout/SKILL.md       # name: research-scout + scripts/
│   │   ├── research-analyst/SKILL.md     # name: research-analyst
│   │   └── references/evidence.md        # формат источников, цитат и вердиктов
│   └── design/                           # отдел
│       ├── design-head/SKILL.md          # регламент главы, name: design-head
│       ├── design-ui/SKILL.md            # name: design-ui
│       ├── design-brand/SKILL.md         # name: design-brand
│       ├── design-frontend-design/       # Anthropic frontend-design, копия
│       ├── design-hallmark/              # nutlope/hallmark без scripts/ и agents/
│       ├── design-impeccable/            # pbakaus/impeccable без скриптов и хуков
│       └── references/                   # гейты, скриншоты, контраст, vendor.md
├── agents/                               # Pi-адаптеры, плоский каталог
│   ├── uncle-bob.md                      # name: uncle-bob, display_name: Дядя Боб
│   ├── integration-worker.md
│   ├── integration-reviewer.md
│   ├── mrt.md                            # name: mrt, display_name: Mr. T
│   ├── seo-semanticist.md
│   ├── seo-researcher.md
│   ├── seo-worker.md
│   ├── seo-auditor.md
│   ├── sherlock.md                      # name: sherlock, display_name: Шерлок Холмс
│   ├── research-scout.md
│   ├── research-analyst.md
│   ├── dan-mumford.md                    # name: dan-mumford, display_name: Дэн Мамфорд
│   ├── design-ui.md
│   └── design-brand.md
├── departments/
│   ├── README.md                         # контракт отдела и чеклист
│   ├── EXAMPLE.md                        # пример отдела со всеми файлами
│   ├── integration/README.md
│   ├── seo/README.md
│   ├── research/README.md
│   └── design/README.md
├── scripts/check-kit.sh
├── scripts/install.sh                    # установка в пользовательскую область pi
└── README.md
```

Соглашения: каталог skill — его полное имя (`integration-worker`), `name` — `<dept>-<role>`,
Pi-адаптер — `agents/<dept>-<role>.md` с `skills: <dept>-<role>`. Имена глобальны, поэтому префикс
отдела обязателен. `agents/` плоский: pi-subagents читает только `*.md` верхнего уровня.

Глава отдела — роль `head`: регламент `skills/<dept>/<dept>-head/SKILL.md` и адаптер
`agents/<handle>.md`. В адаптере `name` — уникальный ASCII @-хэндл (`uncle-bob`), `skills:`
указывает на `<dept>-head`, `display_name` — человеческое имя. `@uncle-bob` запускает главу.
Это исключение из правила «адаптер = skill»: у остальных ролей `name` = `skills:`.

Каталог skill обязан совпадать с его `name`: pi-subagents предзагружает регламент роли по
`skills:` и ищет каталог с таким именем, а не по frontmatter. Поэтому роль без префикса отдела
(`worker`) одновременно нарушила бы уникальность имён и предзагрузку.

Pi-адаптер — единственное место, где закреплена модель и ограничены инструменты: `tools:` задаёт
allowlist, `extensions: false` отключает расширения и `skills: <name>` предзагружает регламент
роли в system prompt. Исключение — браузерная роль `seo-semanticist`:
`extensions: [builtin:mcp, builtin:codemode]` и `codemode` + `mcp__bladebro*` в `tools`;
браузер там только для чтения. `allowed_subagents` даёт главе только вложенный `Agent` и только для
ролей её отдела; главному координатору не нужно знать пути к `SKILL.md`.

## Использование

```text
/skill:departments Добавь проверку пустого ввода. Сначала предложи план и дождись моего утверждения.
```

Главный координатор начинает с самой дешёвой достаточной роли: понятную небольшую инженерную
задачу выполняет `integration-worker` напрямую с одним focused gate. `uncle-bob` (Дядя Боб)
подключается для нескольких швов, неоднозначного решения или независимой приёмки: глава планирует
и запускает `integration-worker`/`integration-reviewer`, затем возвращает итог.
`integration-reviewer` — по запросу или при риске. Для SEO семантика — `seo-semanticist`,
конкуренты, тема и бриф — `seo-researcher`, одна страница по готовому брифу — `seo-worker`,
технический аудит — `seo-auditor`; `mrt` (Mr. T) подключается для полного цикла, нескольких
страниц или приёмки. Для ресёрча короткий ответ — `research-scout`, отчёт и фактчекинг —
`research-analyst`; `sherlock` (Шерлок Холмс) — для нескольких вопросов и приёмки. Для дизайна
страница или экран — `design-ui`, знак и айдентика — `design-brand`; `dan-mumford` (Дэн Мамфорд)
подключается для нескольких материалов, общего стиля или приёмки. Семантика идёт через отдельный
профиль `bladebro-seo`, вход в сервисы —
`skills/seo/seo-semanticist/scripts/seo-profile.sh login`; research-поиск идёт через отдельный
профиль `bladebro-research`, вход в Reddit —
`skills/research/research-scout/scripts/research-profile.sh login`. Отделы и их роли описаны в
`departments/<name>/README.md`; роли, которых там нет, не запускаются.

Глава доступна напрямую: `@uncle-bob ...` — нативный mention. Кириллица и пробелы в `@` не
поддерживаются, поэтому имя для `@` — ASCII-хэндл, а `display_name` остаётся «Дядя Боб».

Commit, push, PR, публикация и внешние действия не выполняются без отдельного разрешения.

## Отделы

| Отдел | Статус | Глава | Роли |
|---|---|---|---|
| [integration](departments/integration/README.md) | работает | Дядя Боб (`uncle-bob`) | `integration-worker`, `integration-reviewer` |
| [seo](departments/seo/README.md) | работает | Mr. T (`mrt`) | `seo-semanticist`, `seo-researcher`, `seo-worker`, `seo-auditor` |
| [design](departments/design/README.md) | собран, ждёт задачи | Дэн Мамфорд (`dan-mumford`) | `design-ui`, `design-brand` |
| [research](departments/research/README.md) | собран, ждёт задачи | Шерлок Холмс (`sherlock`) | `research-scout`, `research-analyst` |

## Новый отдел

Готовый пример со всеми файлами — [`departments/EXAMPLE.md`](departments/EXAMPLE.md). Контракт и
правила имён — [`departments/README.md`](departments/README.md).

1. Согласуй мандат, роли, имя главы и ожидаемые результаты. Имя отдела — короткое латиницей:
   `docs`. Глава получает имя реального человека, связанного с деятельностью отдела; псевдоним
   допустим, если он узнаваем. Имя утверждает пользователь.
2. `departments/<name>/README.md`: разделы `Зона ответственности`, `Глава`, `Роли`,
   `Быстрый маршрут`, `Гейты`.
3. `skills/<name>/<name>-head/SKILL.md` для главы и `skills/<name>/<name>-<role>/SKILL.md` на
   каждую роль: `name` совпадает с каталогом, рабочий `description`.
4. `agents/<handle>.md` — обязательно для отдела с ролями: `name: <handle>`,
   `skills: <name>-head`, `display_name`, `allowed_subagents` только своего отдела. Затем
   `agents/<name>-<role>.md` для ролей, которые запускает `Agent`: `name` = имя файла,
   `skills: <name>-<role>`, `model:`, `extensions: false`, `tools:` с нужным allowlist.
5. Отдел в «Выбор отдела» и «Отделы» в `skills/departments/SKILL.md`, строка в таблице выше.
6. `(cd .agents && ./scripts/check-kit.sh)`, затем pi из корня проекта: `/agents` и skills.
7. Одна реальная задача отдела — до объявления ролей рабочими.

## Проверка

Из корня проекта (набор в `.agents`; при глобальной установке — `~/.agents`):

```bash
(cd .agents && ./scripts/check-kit.sh)
.agents/skills/integration/integration-head/scripts/test-stage-snapshot.sh
```

`check-kit.sh` проверяет имена и расположение skills, соответствие `agents/*.md` своим skills,
обязательные поля адаптеров, главу и её `allowed_subagents`, связь отделов с `skills/` и ссылки
в README отделов.
