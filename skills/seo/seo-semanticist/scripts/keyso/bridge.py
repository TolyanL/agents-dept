"""Keys.so bridge: drives the co-op Cent build through CDP with account safety.

Runs inside the Win11 VM, serves HTTP on 127.0.0.1:8765.
All quota-consuming work goes through one worker thread with daily caps, rate limits,
browser/auth gates, block detection and a JSONL audit log.
"""
import base64
import datetime as dt
import json
import os
import re
import subprocess
import sys
import threading
import time
import traceback
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from websocket import create_connection

ROOT = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(ROOT, "state")
LOGS = os.path.join(ROOT, "log")
SHARED = "Z:\\"
DOWNLOADS = os.path.join(os.path.expanduser("~"), "Downloads")

os.makedirs(STATE, exist_ok=True)
os.makedirs(LOGS, exist_ok=True)

CONFIG = json.load(open(os.path.join(ROOT, "config.json"), encoding="utf-8"))
DEBUG = "http://127.0.0.1:9222"
SITE = "https://www.keys.so/ru"
REGIONS = {"MSK": "Москва", "RU": "Россия", "WORLD": "Весь мир"}
FREQ_LABELS = {
    "base": "Wordstat",
    "phrase": '"Wordstat"',
    "exact": "!Wordstat",
    "strict": "[!Wordstat]",
}
BLOCK_MARKERS = (
    "капча", "слишком много запросов", "превышен лимит", "превышены лимиты",
    "проверка не удалась", "сервис недоступен", "доступ ограничен",
)


def now():
    return dt.datetime.now()


def log(event, **fields):
    rec = {"ts": now().isoformat(timespec="seconds"), "event": event}
    rec.update(fields)
    with open(os.path.join(LOGS, now().strftime("%Y-%m-%d") + ".jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps(rec, ensure_ascii=False) + "\n")


class BridgeError(Exception):
    def __init__(self, code, message, **extra):
        super().__init__(message)
        self.code = code
        self.message = message
        self.extra = extra


def http_json(path, method="GET"):
    req = urllib.request.Request(DEBUG + path, method=method)
    with urllib.request.urlopen(req, timeout=15) as resp:
        return json.loads(resp.read().decode("utf-8", "replace"))


class CDP:
    def __init__(self, ws_url):
        self.ws = create_connection(ws_url, timeout=120)
        self.seq = 0

    def call(self, method, **params):
        self.seq += 1
        mid = self.seq
        self.ws.send(json.dumps({"id": mid, "method": method, "params": params}))
        deadline = time.time() + 120
        while time.time() < deadline:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == mid:
                if "error" in msg:
                    raise BridgeError("cdp", "%s: %s" % (method, msg["error"]))
                return msg.get("result", {})
        raise BridgeError("timeout", "CDP " + method)

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass


class Session:
    def __init__(self):
        self.cdp = None
        self.target_id = None

    def connect(self):
        try:
            targets = http_json("/json/list")
        except Exception as exc:  # noqa: BLE001
            raise BridgeError("browser_down", "CDP недоступен: %s" % exc)
        for t in targets:
            if t.get("type") == "page" and "keys.so" in (t.get("url") or ""):
                if self.cdp and self.target_id == t["id"]:
                    return self
                if self.cdp:
                    self.cdp.close()
                self.cdp = CDP(t["webSocketDebuggerUrl"])
                self.target_id = t["id"]
                return self
        if self.cdp and self.target_id:
            return self
        t = http_json("/json/new?" + urllib.parse.quote(SITE + "/", safe=":/?=&%#"), method="PUT")
        time.sleep(1.5)
        self.cdp = CDP(t["webSocketDebuggerUrl"])
        self.target_id = t["id"]
        return self

    def navigate(self, url, wait=40):
        self.connect()
        self.cdp.call("Page.enable")
        self.cdp.call("Page.navigate", url=url)
        deadline = time.time() + wait
        while time.time() < deadline:
            try:
                if self.js("document.readyState") == "complete":
                    time.sleep(1.0)
                    return self
            except BridgeError:
                pass
            time.sleep(0.5)
        raise BridgeError("timeout", "страница не загрузилась: " + url)

    def js(self, expr):
        res = self.cdp.call("Runtime.evaluate", expression=expr, returnByValue=True, awaitPromise=True)
        if res.get("exceptionDetails"):
            raise BridgeError("js", str(res["exceptionDetails"])[:300])
        return res.get("result", {}).get("value")

    def text(self):
        return self.js("document.body ? document.body.innerText : ''") or ""

    def rect(self, expr):
        return self.js("(() => { const e = %s; if (!e) return null;"
                       " const r = e.getBoundingClientRect();"
                       " return [Math.round(r.x + r.width / 2), Math.round(r.y + r.height / 2)]; })()" % expr)

    def click_at(self, xy):
        x, y = xy
        for kind in ("mouseMoved", "mousePressed", "mouseReleased"):
            self.cdp.call("Input.dispatchMouseEvent", type=kind, x=x, y=y, button="left", clickCount=1)
        time.sleep(CONFIG["action_pause"])

    def click_label(self, label, scope="document"):
        xy = self.rect("Array.from(%s.querySelectorAll('a,button,span,label')).find("
                       "e => (e.innerText || '').trim() === %s && e.offsetWidth > 0)" % (scope, json.dumps(label)))
        if not xy:
            raise BridgeError("selector", "не найден элемент: " + label)
        self.click_at(xy)

    def set_input(self, expr, value):
        """Set a React-controlled field and fire input/change."""
        self.js("(() => { const el = %s; if (!el) return 'no-el';"
                " const proto = el.tagName === 'TEXTAREA' ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;"
                " const set = Object.getOwnPropertyDescriptor(proto, 'value').set;"
                " set.call(el, %s);"
                " el.dispatchEvent(new Event('input', {bubbles: true}));"
                " el.dispatchEvent(new Event('change', {bubbles: true}));"
                " return String(el.value.length); })()" % (expr, json.dumps(value)))
        time.sleep(CONFIG["action_pause"])

    def _input_for(self, kind, label):
        needle = label.lower().replace("ё", "е")
        return ("Array.from(document.querySelectorAll('input[type=%s]')).find(i => {"
                " const box = (i.parentElement && i.parentElement.parentElement) || i.parentElement;"
                " const txt = ((box && box.innerText) || '').toLowerCase().replace(/ё/g, 'е');"
                " return txt.indexOf(%s) >= 0; })" % (kind, json.dumps(needle)))

    def type_into(self, expr, text):
        xy = self.rect(expr)
        if not xy:
            raise BridgeError("selector", "нет поля для ввода")
        self.click_at(xy)
        self.cdp.call("Input.dispatchKeyEvent", type="rawKeyDown", windowsVirtualKeyCode=65, key="a",
                      modifiers=2, code="KeyA")
        self.cdp.call("Input.dispatchKeyEvent", type="keyUp", windowsVirtualKeyCode=65, key="a",
                      modifiers=2, code="KeyA")
        self.cdp.call("Input.dispatchKeyEvent", type="rawKeyDown", windowsVirtualKeyCode=8, key="Backspace")
        self.cdp.call("Input.dispatchKeyEvent", type="keyUp", windowsVirtualKeyCode=8, key="Backspace")
        self.cdp.call("Input.insertText", text=text)
        time.sleep(CONFIG["action_pause"])

    def click_option(self, label):
        expr = ("Array.from(document.querySelectorAll('li,div,span')).find(e => {"
                " const t = (e.innerText || '').trim();"
                " return t === %s && e.children.length === 0 && e.offsetWidth > 0"
                " && !e.closest('table') && !e.closest('.p-dialog'); })" % json.dumps(label))
        xy = self.rect(expr)
        if not xy:
            raise BridgeError("selector", "нет варианта в списке: " + label)
        self.click_at(xy)

    def toggle(self, kind, label, want=True):
        """Set a checkbox/radio by label text and verify the resulting state."""
        expr = self._input_for(kind, label)
        state = self.js("(() => { const i = %s; return i ? i.checked : null; })()" % expr)
        if state is None:
            raise BridgeError("selector", "нет %s с подписью %s" % (kind, label))
        if state != want:
            xy = self.rect(expr)
            self.click_at(xy)
            state = self.js("(() => { const i = %s; return i ? i.checked : null; })()" % expr)
        if state != want:
            raise BridgeError("selector", "%s %s не переключился (state=%s)" % (kind, label, state))
        return state

    def wait_for(self, expr, timeout=15):
        deadline = time.time() + timeout
        while time.time() < deadline:
            try:
                if self.js("Boolean(%s)" % expr):
                    return True
            except BridgeError:
                pass
            time.sleep(0.7)
        return False

    def shot(self, name):
        data = self.cdp.call("Page.captureScreenshot", format="png")["data"]
        path = os.path.join(SHARED, name)
        with open(path, "wb") as f:
            f.write(base64.b64decode(data))
        return path


class Guard:
    def __init__(self):
        self.lock = threading.Lock()
        self.path = os.path.join(STATE, "ledger.json")
        self.last_action = 0.0
        self.last_job = 0.0

    def _load(self):
        if not os.path.exists(self.path):
            return {}
        with open(self.path, encoding="utf-8") as f:
            return json.load(f)

    def _save(self, data):
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=1)
        os.replace(tmp, self.path)

    def today(self):
        return self._load().setdefault(now().strftime("%Y-%m-%d"), {})

    def check(self, kind, amount):
        with self.lock:
            used = self.today().get(kind, 0)
            cap = CONFIG["caps"][kind]
            if used + amount > cap:
                raise BridgeError("quota_exceeded", "%s: %s+%s > кап %s" % (kind, used, amount, cap),
                                  quota={"kind": kind, "used": used, "cap": cap})

    def spend(self, kind, amount):
        with self.lock:
            data = self._load()
            day = data.setdefault(now().strftime("%Y-%m-%d"), {})
            day[kind] = day.get(kind, 0) + amount
            self._save(data)

    def pace(self):
        with self.lock:
            wait = self.last_action + CONFIG["action_pause"] - time.time()
            if wait > 0:
                time.sleep(wait)
            self.last_action = time.time()

    def job_gap(self):
        with self.lock:
            wait = self.last_job + CONFIG["job_pause"] - time.time()
            if wait > 0:
                time.sleep(wait)
            self.last_job = time.time()


S = Session()
G = Guard()


def browser_path():
    try:
        out = subprocess.run(
            ["powershell", "-NoProfile", "-Command",
             "(Get-Process chrome -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty Path)"],
            capture_output=True, text=True, timeout=20)
        return (out.stdout or "").strip()
    except Exception:  # noqa: BLE001
        return ""


def assert_browser():
    ver = http_json("/json/version").get("Browser", "")
    if not ver.startswith("Chrome/"):
        raise BridgeError("wrong_browser", "неизвестный браузер: " + ver)
    path = browser_path().lower()
    want = CONFIG["browser_path"].lower()
    if path and want not in path:
        raise BridgeError("wrong_browser", "запущен не тот браузер: " + path)
    return ver


def assert_auth(sess):
    body = sess.text()
    if "Вход / Регистрация" in body or "Войти" in body:
        raise BridgeError("auth_lost", "сессия keys.so разлогинена")


def ui_day_used(sess):
    """Shared daily counter of the Base report (the same number other co-op users see)."""
    xy = sess.rect("Array.from(document.querySelectorAll('span,a,button')).find("
                   "e => (e.innerText || '').trim() === 'Лимиты' && e.offsetWidth > 0)")
    if not xy:
        return None
    sess.click_at(xy)
    time.sleep(1.5)
    value = sess.js("(() => { const t = document.body.innerText;"
                    " const m = t.match(/Лимит запросов в сутки\\s*(\\d+)\\s*\\//);"
                    " return m ? Number(m[1]) : null; })()")
    sess.cdp.call("Input.dispatchKeyEvent", type="rawKeyDown", windowsVirtualKeyCode=27, key="Escape")
    time.sleep(0.5)
    return value


def assert_clear(sess):
    body = sess.text().lower()
    for marker in BLOCK_MARKERS:
        if marker in body:
            raise BridgeError("blocked", "сервис сообщает: " + marker)


def rows(sess, limit=300):
    raw = sess.js("JSON.stringify(Array.from(document.querySelectorAll('table tbody tr')).slice(0,%d)"
                  ".map(tr => Array.from(tr.querySelectorAll('td')).map(td => (td.innerText || '').trim())))" % limit)
    return json.loads(raw or "[]")


def pages(sess, limit_pages=12):
    """Collect table rows across paginated pages."""
    collected = []
    seen = set()
    for _ in range(limit_pages):
        for row in rows(sess):
            if not any(row):
                continue
            key = row[0]
            if key in seen:
                continue
            seen.add(key)
            collected.append(row)
        nxt = sess.rect("document.querySelector('.p-paginator-next:not(.p-disabled)')")
        if not nxt:
            break
        sess.click_at(nxt)
        time.sleep(1.5)
    return collected


def parse_wordstat_csv(path):
    import csv as _csv
    import io as _io
    with open(path, encoding="utf-8-sig") as fh:
        rows = list(_csv.DictReader(_io.StringIO(fh.read()), delimiter=";"))
    if not rows:
        return []
    months = [c for c in rows[0] if re.match(r"^\d{2}\.\d{2}\.\d{4}$", c)]

    def n(value):
        value = (value or "").replace("\u2009", "").replace(" ", "").replace(",", ".")
        try:
            return int(float(value))
        except ValueError:
            return 0

    out = []
    for r in rows:
        out.append({
            "query": r.get("Запрос", ""),
            "base": n(r.get("Wordstat")),
            "phrase": n(r.get('″Wordstat″')),
            "exact": n(r.get('″!Wordstat″')),
            "strict": n(r.get('″[!Wordstat]″')),
            "budget_100": n(r.get("Бюджет в контексте (100)")),
            "updated": r.get("Дата обновления", ""),
            "seasonality": {m: n(r.get(m)) for m in months},
        })
    return out


def num(value):
    digits = re.sub(r"[^\d]", "", str(value or ""))
    return int(digits) if digits else 0


# ------------------------------------------------------------------ searchkeys

def expand_field(sess):
    """The query form has two states: single-line input and multi-line textarea."""
    if sess.js("Boolean(document.querySelector('textarea'))"):
        return True
    xy = sess.rect("Array.from(document.querySelectorAll('input')).find("
                   "i => /текст запроса|адрес сайта/i.test(i.placeholder || '') && i.offsetWidth > 0)")
    if xy:
        sess.click_at(xy)
    return sess.wait_for("document.querySelector('textarea')", 12)


def filled_lines(sess):
    return sess.js("(() => { const m = document.body.innerText.match(/(\\d+)\\s*\\/\\s*300/);"
                   " return m ? Number(m[1]) : -1; })()")


def word_list(value):
    return [w.strip(".,;:!?()\"«»").lower() for w in (value or "").split() if len(w) > 2]


def same_word(a, b):
    short, long_ = (a, b) if len(a) <= len(b) else (b, a)
    return len(short) >= 4 and long_.startswith(short)


def exact_match(query, phrases):
    q = word_list(query)
    for phrase in phrases:
        p = word_list(phrase)
        if len(p) != len(q):
            continue
        if all(any(same_word(w, x) for x in q) for w in p):
            return True
    return False


def wait_table_change(sess, before, timeout=45):
    deadline = time.time() + timeout
    while time.time() < deadline:
        current = rows(sess)
        if current and current != before:
            return current
        time.sleep(1.5)
    raise BridgeError("timeout", "таблица не обновилась после запроса")


def run_searchkeys(args):
    phrases = [p.strip() for p in args["phrases"] if p.strip()]
    if not phrases:
        raise BridgeError("bad_args", "пустой список фраз")
    limit = CONFIG["limits"]["searchkeys_rows"]
    if len(phrases) > limit:
        raise BridgeError("bad_args", "не больше %s фраз за раз" % limit)

    sess = S.navigate(SITE + "/searchkeys")
    assert_auth(sess)
    time.sleep(CONFIG["action_pause"])

    if not expand_field(sess):
        raise BridgeError("bad_state", "поле ввода не раскрылось, прогон отменён")

    used = ui_day_used(sess)
    ceiling = CONFIG["limits"]["ui_day_ceiling"]
    if used is not None and used + 1 > ceiling:
        raise BridgeError("quota_exceeded", "общий счётчик дня %s, потолок отдела %s" % (used, ceiling),
                          quota={"ui_day": used, "ceiling": ceiling})

    before_hash = sess.js("location.hash") or ""

    text = "\n".join(phrases + ["-" + w.lstrip("-") for w in args.get("minus_words") or []])
    sess.set_input("document.querySelector('textarea')", text)
    if filled_lines(sess) != len(phrases):
        raise BridgeError("bad_state", "в поле не %s строк, прогон отменён" % len(phrases))

    want_adult = bool(args.get("adult"))
    state = sess.js("(() => { const c = Array.from(document.querySelectorAll('input[type=checkbox]'))[1];"
                    " return c ? c.checked : null; })()")
    if state is None:
        raise BridgeError("selector", "нет галочки 18+")
    if state == want_adult:
        xy = sess.rect("Array.from(document.querySelectorAll('input[type=checkbox]'))[1]")
        sess.click_at(xy)
        state = sess.js("(() => { const c = Array.from(document.querySelectorAll('input[type=checkbox]'))[1];"
                        " return c ? c.checked : null; })()")
    if state == want_adult:
        raise BridgeError("bad_state", "галочка 18+ не переключилась")
    if not sess.js("Boolean(document.querySelector('textarea'))") and not expand_field(sess):
        raise BridgeError("bad_state", "поле свернулось, прогон отменён")

    sess.click_label("Применить")

    deadline = time.time() + 60
    new_hash = before_hash
    while time.time() < deadline:
        new_hash = sess.js("location.hash") or ""
        if new_hash and new_hash != before_hash:
            break
        time.sleep(1.5)
    if new_hash == before_hash:
        raise BridgeError("stale_results", "курсор отчёта не сменился")

    deadline = time.time() + 45
    got = []
    while time.time() < deadline:
        time.sleep(2)
        got = [r for r in rows(sess) if len(r) >= 6]
        if got and any(exact_match(r[0], phrases) for r in got):
            break
    assert_clear(sess)
    if not got or not any(exact_match(r[0], phrases) for r in got):
        raise BridgeError("stale_results", "в таблице нет запрошенных фраз")

    parsed = []
    for r in got:
        item = {"query": r[0], "wordstat": num(r[1]), "phrase": num(r[2]), "exact": num(r[3]),
                "words": num(r[4]), "updated": r[5]}
        item["exact_match"] = exact_match(item["query"], phrases)
        parsed.append(item)

    selected = [r for r in parsed if r["exact_match"]] if args.get("exact_only", True) else parsed
    G.spend("searchkeys_requests", 1)
    log("searchkeys", phrases=len(phrases), rows=len(parsed), matched=len(selected))
    return {"rows": selected, "noise": len(parsed) - len(selected),
            "requested": len(phrases), "fuzzy": True, "adult": want_adult,
            "cost": {"searchkeys_requests": 1}}


# -------------------------------------------------------------------- wordstat

def open_modal(sess):
    sess.click_label("Создать")
    time.sleep(2)


def modal_input(index):
    return ("Array.from((document.querySelector('.p-dialog') || document.body).querySelectorAll('input'))"
            ".filter(i => (i.getAttribute('type') || 'text') === 'text' && i.offsetWidth > 0)[%d]" % index)


def create_wordstat_job(sess, args, name):
    modal = "(document.querySelector('.p-dialog') || document.body)"
    open_modal(sess)
    sess.type_into(modal_input(0), name)
    sess.toggle("radio", "Сбор частотности")

    region = REGIONS[args.get("region", "RU")]
    sess.type_into(modal_input(1), region)
    time.sleep(2)
    sess.click_option(region)
    time.sleep(1.5)
    if not sess.js("Boolean(document.querySelector('.p-dialog'))"):
        raise BridgeError("bad_state", "окно создания закрылось при выборе региона")
    sess.toggle("radio", "Wordstat")
    time.sleep(1)

    for kind in args.get("types") or ["base", "phrase", "exact", "strict"]:
        sess.toggle("checkbox", FREQ_LABELS[kind])
        time.sleep(0.5)

    body = "\n".join(p.strip() for p in args["phrases"] if p.strip())
    sess.set_input("(document.querySelector('.p-dialog') || document.body).querySelector('textarea')", body)
    cost = sess.js("(() => { const m = document.body.innerText.match(/Будет списано:\\s*([\\d\\s]+)/);"
                   " return m ? m[1].replace(/\\s/g, '') : null; })()")
    sess.click_label("Обработать", scope=modal)
    time.sleep(2)
    assert_clear(sess)
    return num(cost)


def job_row(sess, name):
    raw = sess.js("JSON.stringify(Array.from(document.querySelectorAll('table tbody tr'))"
                  ".filter(tr => { const c = tr.querySelector('td');"
                  " return c && c.innerText.trim() === %s; })"
                  ".map(tr => Array.from(tr.querySelectorAll('td')).map(td => td.innerText.trim())))" % json.dumps(name))
    found = json.loads(raw or "[]")
    return found[0] if found else None


def wait_job(sess, name, timeout):
    deadline = time.time() + timeout
    while time.time() < deadline:
        sess.navigate(SITE + "/wordstat-list", wait=30)
        row = job_row(sess, name)
        if row and len(row) > 2:
            status = (row[2] or "").lower()
            if status.startswith("готов"):
                return row
            if "ошиб" in status or "отмен" in status:
                raise BridgeError("failed", "задание %s: %s" % (name, row[2]))
        time.sleep(10)
    raise BridgeError("timeout", "задание %s не завершилось за %s c" % (name, timeout))


def read_job_rows(sess, name):
    sess.navigate(SITE + "/wordstat-list", wait=30)
    xy = sess.rect("Array.from(document.querySelectorAll('a')).find(a => a.innerText.trim() === %s)"
                   % json.dumps(name))
    if not xy:
        raise BridgeError("selector", "нет ссылки задания " + name)
    sess.click_at(xy)
    time.sleep(3)
    out = []
    for row in pages(sess, limit_pages=4):
        if len(row) < 7:
            continue
        out.append({"query": row[0], "words": num(row[1]), "source": row[2], "origin": row[3],
                    "wordstat": num(row[4]), "phrase": num(row[5]), "exact": num(row[6]),
                    "strict": num(row[7]) if len(row) > 7 else 0})
    return out


def export_current(sess, expected_prefix):
    before = set(os.listdir(DOWNLOADS))
    xy = sess.rect("document.querySelector('i.fa-download')")
    if not xy:
        raise BridgeError("selector", "нет кнопки выгрузки")
    sess.click_at(xy)
    deadline = time.time() + 90
    while time.time() < deadline:
        time.sleep(2)
        fresh = [n for n in set(os.listdir(DOWNLOADS)) - before if n.lower().endswith(".csv")]
        if fresh and expected_prefix in fresh[0]:
            src = os.path.join(DOWNLOADS, fresh[0])
            dst = os.path.join(SHARED, fresh[0])
            with open(src, "rb") as fsrc, open(dst, "wb") as fdst:
                fdst.write(fsrc.read())
            return {"file": fresh[0], "host_path": dst, "bytes": os.path.getsize(dst)}
    return None


def run_wordstat(args, job_id, name):
    phrases = [p.strip() for p in args["phrases"] if p.strip()]
    types = args.get("types") or ["base", "phrase", "exact", "strict"]
    if not phrases:
        raise BridgeError("bad_args", "пустой список фраз")
    cost = len(phrases) * len(types)
    if cost > CONFIG["limits"]["wordstat_per_call"]:
        raise BridgeError("bad_args", "слишком дорого за раз: %d проверок" % cost)
    G.check("wordstat_checks", cost)

    sess = S.navigate(SITE + "/wordstat-list")
    assert_auth(sess)
    G.pace()
    create_wordstat_job(sess, args, name)
    G.spend("wordstat_checks", cost)
    log("wordstat_submit", job=job_id, phrases=len(phrases), types=types)

    wait_job(sess, name, CONFIG["limits"]["wordstat_timeout"])
    files = export_current(sess, name)
    if files:
        parsed = parse_wordstat_csv(files["host_path"])
        source = "csv"
    else:
        parsed = read_job_rows(sess, name)
        source = "dom"
    return {"name": name, "rows": parsed, "source": source, "file": files,
            "cost": {"wordstat_checks": cost}}


def run_wordstat_report(args):
    name = (args.get("name") or "").strip()
    if not name:
        raise BridgeError("bad_args", "нужно точное имя задания")
    sess = S.navigate(SITE + "/wordstat-list")
    assert_auth(sess)
    xy = sess.rect("Array.from(document.querySelectorAll('a')).find(a => a.innerText.trim() === %s)"
                   % json.dumps(name))
    if not xy:
        raise BridgeError("not_found", "нет задания с именем " + name)
    sess.click_at(xy)
    time.sleep(3)
    files = export_current(sess, name)
    if files:
        return {"name": name, "rows": parse_wordstat_csv(files["host_path"]),
                "source": "csv", "file": files, "cost": {}}
    return {"name": name, "rows": read_job_rows(sess, name), "source": "dom",
            "file": None, "cost": {}}


# ---------------------------------------------------------------------- quota

def quota_snapshot():
    snap = {}
    try:
        sess = S.connect()
        for page in ("/searchkeys", "/wordstat-list", "/rsya"):
            sess.navigate(SITE + page, wait=30)
            xy = sess.rect("Array.from(document.querySelectorAll('span,a,button')).find("
                           "e => (e.innerText || '').trim() === 'Лимиты' && e.offsetWidth > 0)")
            if not xy:
                continue
            sess.click_at(xy)
            time.sleep(1.5)
            body = sess.text()
            pairs = re.findall(r"(Лимит[^\n]{0,60})\n([\d\s]+/\s*[\d\s]+)", body)
            snap[page] = pairs or None
            sess.cdp.call("Input.dispatchKeyEvent", type="rawKeyDown", windowsVirtualKeyCode=27, key="Escape")
            time.sleep(0.5)
    except Exception as exc:  # noqa: BLE001
        snap["error"] = str(exc)[:200]
    return snap


# ----------------------------------------------------------------------- jobs

JOBS = {}
PENDING = []
LOCK = threading.Lock()
WAKE = threading.Event()


def slug(value):
    return re.sub(r"[^a-z0-9]+", "-", value.lower()).strip("-")[:28] or "job"


def new_job(kind, args):
    default_slug = "keys" if kind == "searchkeys" else "ws"
    base = "%s%s-%s" % (CONFIG["job_prefix"], slug(args.get("name") or default_slug), now().strftime("%Y-%m-%d"))
    with LOCK:
        job_id, n = base, 2
        while job_id in JOBS:
            job_id = "%s-%d" % (base, n)
            n += 1
        JOBS[job_id] = {"id": job_id, "kind": kind, "status": "queued",
                        "created": now().isoformat(timespec="seconds"),
                        "phrases": len(args["phrases"]),
                        "args": {k: v for k, v in args.items() if k != "phrases"}}
        PENDING.append((kind, args, job_id))
    WAKE.set()
    return job_id


def worker():
    while True:
        WAKE.wait()
        with LOCK:
            if not PENDING:
                WAKE.clear()
                continue
            kind, args, job_id = PENDING.pop(0)
            JOBS[job_id]["status"] = "running"
            JOBS[job_id]["started"] = now().isoformat(timespec="seconds")
        try:
            G.job_gap()
            assert_browser()
            if kind == "searchkeys":
                result = run_searchkeys(args)
            elif kind == "wordstat_report":
                result = run_wordstat_report(args)
            else:
                result = run_wordstat(args, job_id, job_id)
            with LOCK:
                JOBS[job_id].update(status="done", result=result, finished=now().isoformat(timespec="seconds"))
            log("job_done", job=job_id, kind=kind)
        except BridgeError as exc:
            with LOCK:
                JOBS[job_id].update(status="failed", error={"code": exc.code, "message": exc.message},
                                    finished=now().isoformat(timespec="seconds"))
            log("job_failed", job=job_id, code=exc.code, message=exc.message)
        except Exception as exc:  # noqa: BLE001
            with LOCK:
                JOBS[job_id].update(status="failed", error={"code": "internal", "message": str(exc)[:300]},
                                    finished=now().isoformat(timespec="seconds"))
            log("job_crash", job=job_id, trace=traceback.format_exc()[-1200:])


# --------------------------------------------------------------------- server

class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def send(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def body(self):
        size = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(size).decode("utf-8")) if size else {}

    def do_GET(self):
        path = urllib.parse.urlparse(self.path).path
        try:
            if path == "/health":
                ver = http_json("/json/version").get("Browser", "")
                with LOCK:
                    active = [j["id"] for j in JOBS.values() if j["status"] in ("queued", "running")]
                return self.send(200, {"ok": True, "browser": ver, "browser_path": browser_path(),
                                       "browser_ok": CONFIG["browser_path"].lower() in browser_path().lower(),
                                       "queue": active, "ledger": G.today(), "caps": CONFIG["caps"]})
            if path == "/quota":
                return self.send(200, {"ok": True, "ledger": G.today(), "caps": CONFIG["caps"],
                                       "ui": quota_snapshot()})
            if path == "/jobs":
                with LOCK:
                    jobs = [{"id": j["id"], "kind": j["kind"], "status": j["status"], "created": j["created"]}
                            for j in JOBS.values()]
                return self.send(200, {"ok": True, "jobs": jobs[-40:]})
            if path.startswith("/jobs/"):
                job_id = urllib.parse.unquote(path[len("/jobs/"):])
                with LOCK:
                    job = JOBS.get(job_id)
                if not job:
                    return self.send(404, {"ok": False, "code": "not_found", "message": job_id})
                return self.send(200, {"ok": True, "job": job})
            return self.send(404, {"ok": False, "code": "not_found", "message": path})
        except BridgeError as exc:
            return self.send(409, {"ok": False, "code": exc.code, "message": exc.message, **exc.extra})
        except Exception as exc:  # noqa: BLE001
            return self.send(500, {"ok": False, "code": "internal", "message": str(exc)[:300]})

    def do_POST(self):
        path = urllib.parse.urlparse(self.path).path
        try:
            payload = self.body()
            if path == "/stop":
                with LOCK:
                    for job in JOBS.values():
                        if job["status"] in ("queued", "running"):
                            job["status"] = "stopped"
                    PENDING.clear()
                log("stop")
                return self.send(200, {"ok": True})
            if path not in ("/searchkeys", "/wordstat", "/wordstat_report"):
                return self.send(404, {"ok": False, "code": "not_found", "message": path})
            if path == "/wordstat_report":
                if not payload.get("name"):
                    raise BridgeError("bad_args", "name обязателен")
                return self.send(202, {"ok": True, "job_id": new_job("wordstat_report", {"name": payload["name"], "phrases": []})} )
            if not payload.get("phrases"):
                raise BridgeError("bad_args", "phrases обязателен")
            assert_browser()
            job_id = new_job(path.lstrip("/"), payload)
            return self.send(202, {"ok": True, "job_id": job_id, "status": "queued"})
        except BridgeError as exc:
            return self.send(409, {"ok": False, "code": exc.code, "message": exc.message, **exc.extra})
        except Exception as exc:  # noqa: BLE001
            return self.send(500, {"ok": False, "code": "internal", "message": str(exc)[:300]})


def main():
    threading.Thread(target=worker, daemon=True).start()
    port = CONFIG["port"]
    log("bridge_start", port=port, pid=os.getpid())
    sys.stdout.write("keyso bridge on 127.0.0.1:%d\n" % port)
    sys.stdout.flush()
    ThreadingHTTPServer(("127.0.0.1", port), Handler).serve_forever()


if __name__ == "__main__":
    main()
