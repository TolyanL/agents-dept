# Гейты отдела дизайна

Один источник критериев для `design-ui`, `design-brand` и главы. Процесс — в регламенте роли;
здесь — что считается сданной работой и какими командами это проверяется. Недоступная проверка
фиксируется в `manifest.md` как пробел, а не как успех.

## Сдача

В owned path лежат артефакты, `manifest.md` и `evidence/`. `manifest.md` содержит:

- что сделано, для какой аудитории и какого действия;
- список файлов и что в каждом;
- команды гейтов, фактический вывод или путь к логу в `evidence/`;
- пары контраста и коэффициенты;
- допущения: заглушки, изображения, шрифты, лицензии;
- открытые вопросы и что осталось непроверенным.

## Страницы и экраны

1. **Токены.** Цвета, шрифты, шкала, spacing и радиусы объявлены в `:root` или `tokens.css`. Вне
   токенов нет литералов `#hex`, `rgb()`, `hsl()` и `font-family`. Проверка:
   `grep -nE '#[0-9a-fA-F]{3,8}|rgba?\(|hsla?\(' styles.css tokens.css index.html` — все попадания
   внутри токен-блока.
2. **Hallmark и Impeccable.** Критерии Floor, Reflex и Finish — по
   `../design-hallmark/references/gates.md`; в копии отдела нет `sloplint`, поэтому M-гейты
   проверяются вручную по CSS и скриншотам. Для критики существующего экрана —
   `../design-impeccable/reference/critique.md`. Если у проекта есть свой линтер, запусти и его.
3. **Скриншоты.** `$DESIGN/references/shots.sh <index.html> <evidence/>` даёт 375, 768, 1280
   (800 по высоте) и 1440. Финальный набор — все четыре ширины; в итерациях достаточно 375 и 1280,
   чтобы не перечитывать изображения на каждом шаге. Команды снимай одним `bash`. Не читай
   full-page 1440×3200 и десятки кропов: сетку проверяй по DOM/CSS, а изображения — выборочно.
   На 1280 заголовок, одна строка и основное действие видны без прокрутки. На 375 и 768 ничего не
   обрезано по ширине, текст не наезжает друг на друга.
4. **Контраст.** Пары текст/фон лежат в `evidence/contrast.json`, проверка:
   `python3 $DESIGN/references/contrast.py evidence/contrast.json`. Порог: 4.5:1 для
   обычного текста, 3:1 для крупного (≥ 24 px или ≥ 18.66 px bold).
5. **Доступность.** У каждой интерактивной цели есть `:focus-visible`; анимации отключаются при
   `prefers-reduced-motion: reduce`; контент виден без JS; alt и подписи осмысленные.
6. **Правдивость.** Нет выдуманных метрик, цитат, отзывов и логотипов клиентов. Заглушки помечены
   в `manifest.md` и не выглядят как реальные данные.

Пример `contrast.json`:

```json
[
  {"label": "body", "fg": "#1f2328", "bg": "#ffffff", "size": "body"},
  {"label": "hero heading", "fg": "#111111", "bg": "#f7f5f0", "size": "large"},
  {"label": "button", "fg": "#ffffff", "bg": "#0b5fff", "size": "body"}
]
```

## Знак и айдентика

1. **Аудит.** `python3 ~/.agents/skills/logo-design/scripts/svg_audit.py <mark>.svg` — нет растра,
   фильтров, живого текста, случайных градиентов и лишних узлов; предупреждения исправлены или
   обоснованы в `manifest.md`.
2. **Размер.** `python3 ~/.agents/skills/logo-design/scripts/render_png.py <mark>.svg --out-dir
   evidence/render --size 512`; отдельно 16 и 32 px. На 16 px знак остаётся узнаваемым, детали не
   сливаются.
3. **Варианты.** `python3 ~/.agents/skills/logo-design/scripts/export_variants.py <mark>.svg
   --out-dir variants --png 32 512 1024`; для иконок — `--web-icons`. Один цвет и инверсия
   проверены по рендерам.
4. **Чекпойнт.** Сначала три концепта (`concept_sheet.py`), одно предложение на каждый и
   рекомендация; кит и варианты — только после выбора направления человеком.
5. **Брендбук.** `brand.md`: палитра с токенами, типографика, охранное поле, минимальный размер,
   запреты, примеры на светлом и тёмном фоне.

## Маркетинговая графика и слайды

Форматы, безопасные поля и композиция — `../references/marketing.md`. Проверки:

1. Размеры и безопасные поля соответствуют каналу из брифа (например, 1080×1080, 1200×628,
   1920×1080). Экспорт через HTML или SVG и chromium; текст и знак не обрезаны.
2. Текст остаётся текстом в исходнике; растр — только финальный экспорт.
3. Каждый материал использует токены и знак бренда; самодельные варианты знака запрещены.
4. `presentation_board.py` из `logo-design` допустим для презентации концептов; итоговый слайд
   отдаётся PNG.

## Команды

`DESIGN` — каталог отдела: `.agents/skills/design` в клоне проекта, `~/.agents/skills/design`
при глобальном клоне или `~/.agents/skills/agents-dept/design` после `install.sh`.
`design/acme` — пример slug, замени его на имя задачи.

```bash
RUN=design/acme
DESIGN=.agents/skills/design
[ -d "$DESIGN" ] || DESIGN=~/.agents/skills/design
[ -d "$DESIGN" ] || DESIGN=~/.agents/skills/agents-dept/design

grep -nE '#[0-9a-fA-F]{3,8}|rgba?\(|hsla?\(' "$RUN"/styles.css "$RUN"/tokens.css "$RUN"/index.html
"$DESIGN/references/shots.sh" "$RUN/index.html" "$RUN/evidence"
python3 "$DESIGN/references/contrast.py" "$RUN/evidence/contrast.json"

python3 ~/.agents/skills/logo-design/scripts/svg_audit.py "$RUN/mark.svg"
python3 ~/.agents/skills/logo-design/scripts/render_png.py "$RUN/mark.svg" --out-dir "$RUN/evidence/render" --size 512
python3 ~/.agents/skills/logo-design/scripts/export_variants.py "$RUN/mark.svg" --out-dir "$RUN/variants" --png 32 512 1024
```

Из регламента роли те же файлы доступны как `../references/shots.sh` и
`../references/contrast.py`.
