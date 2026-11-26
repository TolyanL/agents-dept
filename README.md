# Отдел агентов для pi

Переносимый комплект для Git-проекта. [lead](skills/lead/SKILL.md) координирует работу и
согласует план с человеком. [worker](agents/worker.md) исполняет утверждённый этап, а
[reviewer](agents/reviewer.md) независимо проверяет снимок, ничего не редактируя. Worker
закреплён за `commandcode/deepseek/deepseek-v4.1-flash`, reviewer — за `a6api/gpt-6.2-sol`.
Lead использует модель основной сессии pi. Сам комплект не является местом автоматического
обнаружения.

## Активация в проекте

1. Открой терминал в корне целевого Git-проекта. Нужны pi и `@tintinweb/pi-subagents` для
   инструмента `Agent`. Если расширения нет, установи его в проект:
   `pi install npm:@tintinweb/pi-subagents@0.26.3 -l`. Проверь проектные ресурсы перед
   предоставлением доверия.
2. Убедись, что имена `lead`, `worker` и `reviewer` не конфликтуют с подключёнными
   определениями. Задай `KIT` абсолютным путём к этому комплекту и выполни в Bash из корня
   проекта:

```bash
(
  set -eu
  KIT=/absolute/path/to/agents-dept
  for dst in .pi/skills/lead .pi/agents/worker.md .pi/agents/reviewer.md; do
    if [ -e "$dst" ] || [ -L "$dst" ]; then
      printf 'Путь уже занят: %s\n' "$dst" >&2
      exit 1
    fi
  done
  mkdir -p .pi/skills/lead .pi/agents
  cp -R "$KIT/skills/lead/." .pi/skills/lead/
  cp "$KIT/agents/worker.md" "$KIT/agents/reviewer.md" .pi/agents/
)
```

3. Открой новую сессию pi в проекте. В `/agents` → `Agent types` проверь точные имена,
   модели и инструменты обеих ролей. Если роль или модель отсутствует, показан fallback или
   есть конфликт, не запускай задачу. Для перечитывания ресурсов в активной сессии используй
   `/reload`.
4. Явно вызови скилл координатора в основной сессии, например:

```text
/skill:lead Добавь проверку пустого ввода. Сначала предложи план и дождись моего утверждения.
```

Lead сначала предлагает общий план, затем запускает роли и ведёт работу до приёмки. Он
сообщает краткий прогресс между этапами, не запрашивая повторного разрешения, если человек
не отметил эту точку как gate. Commit, push и PR не выполняются без отдельного разрешения.

## Снимки этапов

Скрипты находятся в `skills/lead/scripts/`. `stage-snapshot.sh` сохраняет изолированное
состояние этапа и не меняет Git index. Он учитывает новые, изменённые и удалённые файлы,
исключает ignored paths, создаёт короткое summary и полный patch, копирует логи/evidence.
Каждый этап имеет собственную начальную базу. После исправлений `refresh` создаёт новую
версию снимка; прежний review после этого недействителен.

Запускай из корня проекта с существующим Git-ignored run dir или путём вне репозитория:

```bash
RUN=/absolute/path/to/ignored/run-dir
mkdir -p "$RUN" "$RUN/logs"
/path/to/lead/scripts/stage-snapshot.sh begin D --run "$RUN"
# Выполни этап, сохрани логи команд в "$RUN/logs/".
/path/to/lead/scripts/stage-snapshot.sh finish D --run "$RUN" \
  --evidence rust-test="$RUN/logs/rust-test.log" \
  --evidence clippy="$RUN/logs/clippy.log"
```

Передай reviewer пути к `$RUN/stages/D/summary.md` и `$RUN/stages/D/diff.patch`, а также
нужным evidence. Не вставляй большие патчи и логи в контекст lead без необходимости. Для
повторного ревью используй `refresh`, актуальные логи и свежую сессию reviewer. Скриншоты UI
и другие ручные проверки передавай как `--evidence name=/absolute/path/to/file`; evidence в
проекте должен быть Git-ignored.

Требуются Bash и Git; дополнительных зависимостей нет. Проверка снимателя:

```bash
/path/to/lead/scripts/test-stage-snapshot.sh
```
