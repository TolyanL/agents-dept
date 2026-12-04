# Заимствованные скиллы отдела

Три дизайнерских скилла лежат в наборе копиями, потому что для отдела они урезаны. Имена с
префиксом `design-`, чтобы не конфликтовать с глобальными скиллами. Лицензия лежит рядом с каждым
`SKILL.md`; обновление — вручную по коммиту ниже.

| Скилл | Апстрим | Коммит | Лицензия | Оставлено | Удалено |
|---|---|---|---|---|---|
| `skills/design/design-frontend-design/SKILL.md` | `anthropics/skills`, `skills/frontend-design` | `6e83444ffacecd38b93d1be8381967de84a427f6` | Apache 2.0 | SKILL.md без изменений, кроме `name` | — |
| `skills/design/design-hallmark/SKILL.md` | `nutlope/hallmark`, `skills/hallmark` | `04977e15f3dfd6ee4b74c887dac3eb52665d6c92` | MIT | SKILL.md, `references/` | `scripts/`, `agents/` |
| `skills/design/design-impeccable/SKILL.md` | `pbakaus/impeccable`, `.agents/skills/impeccable` | `63469aab280ac4e0829ef97f85f7a224c85569ca` | Apache 2.0 | SKILL.md, дизайнерские `reference/` | `scripts/`, `agents/`, хуки, live, телеметрия, `degraded/` |

## Что изменено

- `design-hallmark`: шаги `theme.mjs`, `sloplint.mjs`, `capture.mjs` и `photos` заменены ручным
  выбором и отдельскими гейтами; критерии `references/gates.md` сохранены.
- `design-impeccable`: нет CLI `impeccable`, `context`, `shot`, `detect`, хуков и live-режима.
  Оставлены принципы, режимы, команды дизайна и playbooks; проверки — отдельские.
- `design-frontend-design`: изменён только `name` во frontmatter.
- Во всех трёх удалён автоматический апдейт: набор фиксирует версию коммитом.

## Обновление

1. Сравни апстрим с текущим коммитом и прочитай diff по `SKILL.md` и `reference/`.
2. Перенеси изменения, сохранив префикс `design-` и список удалённого.
3. Обнови коммит и таблицу выше, затем `./scripts/check-kit.sh`.
