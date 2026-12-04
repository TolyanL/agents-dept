#!/usr/bin/env python3
"""Проверка контраста по WCAG 2.1 для списка пар из JSON.

Запуск: python3 contrast.py evidence/contrast.json
Формат пары: {"label": "body", "fg": "#1f2328", "bg": "#ffffff", "size": "body|large"}
Код возврата: 0 — все пары проходят, 1 — есть провал, 2 — ошибка входа.
"""

import json
import sys


def parse_hex(value):
    v = value.strip().lstrip("#")
    if len(v) == 3:
        v = "".join(c * 2 for c in v)
    if len(v) != 6:
        raise ValueError(f"нужен цвет #rgb или #rrggbb: {value!r}")
    return tuple(int(v[i:i + 2], 16) / 255 for i in (0, 2, 4))


def luminance(rgb):
    def channel(c):
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

    r, g, b = (channel(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(fg, bg):
    first = luminance(parse_hex(fg))
    second = luminance(parse_hex(bg))
    high, low = max(first, second), min(first, second)
    return (high + 0.05) / (low + 0.05)


def main(argv):
    if len(argv) != 2:
        print("usage: contrast.py <pairs.json>", file=sys.stderr)
        return 2
    try:
        with open(argv[1], encoding="utf-8") as handle:
            pairs = json.load(handle)
    except (OSError, json.JSONDecodeError) as error:
        print(f"не читаю {argv[1]}: {error}", file=sys.stderr)
        return 2
    if not isinstance(pairs, list) or not pairs:
        print("нужен непустой JSON-массив пар", file=sys.stderr)
        return 2

    failures = 0
    print(f'{"label":<20} {"fg":<9} {"bg":<9} {"size":<6} {"ratio":>6} {"min":>5}  verdict')
    for pair in pairs:
        try:
            fg, bg = pair["fg"], pair["bg"]
            size = pair.get("size", "body")
            if size not in ("body", "large"):
                raise ValueError(f"size должен быть body или large: {size!r}")
            minimum = 4.5 if size == "body" else 3.0
            value = contrast(fg, bg)
        except (KeyError, TypeError, ValueError) as error:
            print(f"плохая пара {pair!r}: {error}", file=sys.stderr)
            return 2
        passed = value >= minimum
        failures += 0 if passed else 1
        label = str(pair.get("label", "-"))
        verdict = "PASS" if passed else "FAIL"
        print(f"{label:<20} {fg:<9} {bg:<9} {size:<6} {value:>6.2f} {minimum:>5.1f}  {verdict}")

    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
