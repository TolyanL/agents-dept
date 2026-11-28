# Отдел разработки и интеграции

## Зона ответственности

Реализация, исправление дефектов и интеграция изменений в кодовых проектах. Отдел владеет
инженерной работой и её локальными гейтами; решения о продуктовых контрактах остаются за
пользователем.

## Глава

Дядя Боб — `integration-head`, адаптер `agents/integration-head.md`. Планирует работу отдела,
запускает `integration-worker` и `integration-reviewer` через вложенный `Agent` и принимает
результат. Модель — `a6api/gpt-6.2-sol`.

## Роли

| Роль | Регламент | Pi-адаптер | Модель |
|---|---|---|---|
| head (Дядя Боб) | `skills/integration/integration-head/SKILL.md` | `agents/integration-head.md` | `a6api/gpt-6.2-sol` |
| worker | `skills/integration/integration-worker/SKILL.md` | `agents/integration-worker.md` | `commandcode/deepseek/deepseek-v4.1-flash` |
| reviewer | `skills/integration/integration-reviewer/SKILL.md` | `agents/integration-reviewer.md` | `a6api/gpt-6.2-sol` |

## Быстрый маршрут

Для одной небольшой задачи глава отдела не нужен: координатор напрямую запускает
`integration-worker` с целью, owned paths и одним focused gate. `integration-head` (Дядя Боб)
подключается для нескольких швов, неоднозначного решения или независимой приёмки: глава
планирует, запускает worker/reviewer и возвращает итог. `integration-reviewer` запускается по
запросу или при повышенном риске: публичный контракт, security, миграции, широкая интеграция.

## Гейты

Используй фактические команды проекта. Для малой задачи достаточно одного focused gate: тест,
линтер или typecheck по изменённому слою. Полный suite — после интеграции нескольких швов или
когда его требует риск/CI. Snapshot-скрипты из `skills/integration/integration-head/scripts/`
применяются только для многоэтапной работы или когда reviewer нужен точный полный diff с evidence.

## Ограничения

- Один writer на рабочую копию; параллельные writers — только в отдельных worktree и с разными
  owned paths.
- Глава не пишет код и не редактирует файлы: только планирует, запускает работников и проверяет
  результат.
- Не подменяй модель роли и не запускай роль, которой нет в таблице выше.
- Commit, push, PR и публикация — только по явному разрешению пользователя.
