"""MCP server (stdio) for Keys.so.

Thin client: keeps the SSH tunnel to the VM bridge, exposes four tools.
All safety rules (caps, single job, browser gate) live in the bridge, not here.
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import time
import urllib.error
import urllib.request

VM_HOST = os.environ.get("KEYSO_VM_HOST", "keyso-vm")
PORT = int(os.environ.get("KEYSO_BRIDGE_PORT", "8765"))
BASE = "http://127.0.0.1:%d" % PORT
SSH = shutil.which("ssh") or "ssh"

TUNNEL = None


def port_open(host="127.0.0.1", port=PORT, timeout=1.0):
    with socket.socket() as s:
        s.settimeout(timeout)
        return s.connect_ex((host, port)) == 0


def ensure_tunnel():
    global TUNNEL
    if port_open():
        return True
    if TUNNEL and TUNNEL.poll() is None:
        for _ in range(20):
            if port_open():
                return True
            time.sleep(0.3)
        return False
    TUNNEL = subprocess.Popen(
        [SSH, "-N", "-o", "ExitOnForwardFailure=yes", "-o", "BatchMode=yes",
         "-L", "%d:127.0.0.1:%d" % (PORT, PORT), VM_HOST],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    for _ in range(30):
        if port_open():
            return True
        time.sleep(0.3)
    return False


def call(method, path, payload=None, timeout=180):
    if not ensure_tunnel():
        return {"ok": False, "code": "tunnel_down",
                "message": "SSH-туннель до %s не поднялся" % VM_HOST}
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(BASE + path, data=data, method=method,
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            return json.loads(resp.read().decode("utf-8", "replace"))
    except urllib.error.HTTPError as exc:
        body = exc.read().decode("utf-8", "replace")
        try:
            return json.loads(body)
        except Exception:  # noqa: BLE001
            return {"ok": False, "code": "http_%s" % exc.code, "message": body[:300]}
    except Exception as exc:  # noqa: BLE001
        return {"ok": False, "code": "bridge_unreachable", "message": str(exc)[:300]}


def wait_job(job_id, wait_s):
    deadline = time.time() + max(0, min(wait_s, 180))
    while True:
        res = call("GET", "/jobs/" + job_id)
        job = res.get("job") or {}
        if job.get("status") in ("done", "failed", "stopped") or time.time() >= deadline:
            return res
        time.sleep(3)


TOOLS = [
    {
        "name": "keyso_health",
        "description": "Проверить мост, браузер и очередь Keys.so. Квоту не тратит.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "keyso_quota",
        "description": "Остатки лимитов Keys.so: наши суточные капы, расход за день и счётчики в интерфейсе.",
        "inputSchema": {"type": "object", "properties": {}},
    },
    {
        "name": "keyso_searchkeys",
        "description": ("База запросов Keys.so: частотность Wordstat по списку фраз (Все регионы). "
                        "Стоит 1 запрос из 100 в сутки независимо от числа фраз."),
        "inputSchema": {
            "type": "object",
            "properties": {
                "phrases": {"type": "array", "items": {"type": "string"}, "maxItems": 300},
                "exact_only": {"type": "boolean", "default": True},
                "minus_words": {"type": "array", "items": {"type": "string"}},
                "adult": {"type": "boolean", "default": False,
                          "description": "показать запросы тематики 18+ (снять галочку «Скрыть запросы тематики 18+»)"},
                "wait_s": {"type": "integer", "default": 90},
            },
            "required": ["phrases"],
        },
    },
    {
        "name": "keyso_wordstat",
        "description": ("Парсер Вордстат: региональная частотность и сезонность. Стоит фраза×тип из 100000 в месяц. "
                        "Возвращает job_id для keyso_job."),
        "inputSchema": {
            "type": "object",
            "properties": {
                "phrases": {"type": "array", "items": {"type": "string"}, "maxItems": 200},
                "region": {"type": "string", "enum": ["RU", "MSK", "WORLD"], "default": "RU"},
                "types": {"type": "array", "items": {"type": "string", "enum": ["base", "phrase", "exact", "strict"]}},
                "name": {"type": "string", "description": "латинский slug; к нему добавится дата"},
                "wait_s": {"type": "integer", "default": 0},
            },
            "required": ["phrases"],
        },
    },
    {
        "name": "keyso_wordstat_report",
        "description": ("Открыть уже существующее задание Вордстата по точному имени и выгрузить результат. "
                        "Квоту не тратит: это чтение готового отчёта."),
        "inputSchema": {
            "type": "object",
            "properties": {
                "name": {"type": "string", "description": "точное имя задания в списке Вордстата"},
                "wait_s": {"type": "integer", "default": 120},
            },
            "required": ["name"],
        },
    },
    {
        "name": "keyso_job",
        "description": "Статус и результат задания по job_id. Квоту не тратит.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "job_id": {"type": "string"},
                "wait_s": {"type": "integer", "default": 0, "description": "ждать завершения до N секунд (макс 180)"},
            },
            "required": ["job_id"],
        },
    },
    {
        "name": "keyso_stop",
        "description": "Остановить очередь и текущее задание.",
        "inputSchema": {"type": "object", "properties": {}},
    },
]


def run_tool(name, args):
    if name == "keyso_health":
        return call("GET", "/health")
    if name == "keyso_quota":
        return call("GET", "/quota", timeout=120)
    if name == "keyso_searchkeys":
        payload = {"phrases": args["phrases"], "exact_only": args.get("exact_only", True),
                   "minus_words": args.get("minus_words") or [], "adult": bool(args.get("adult"))}
        res = call("POST", "/searchkeys", payload)
        if not res.get("ok"):
            return res
        return wait_job(res["job_id"], args.get("wait_s", 90))
    if name == "keyso_wordstat":
        payload = {"phrases": args["phrases"], "region": args.get("region", "RU"),
                   "types": args.get("types") or ["base", "phrase", "exact", "strict"]}
        if args.get("name"):
            payload["name"] = args["name"]
        res = call("POST", "/wordstat", payload)
        if not res.get("ok"):
            return res
        if args.get("wait_s"):
            return wait_job(res["job_id"], args["wait_s"])
        return res
    if name == "keyso_wordstat_report":
        res = call("POST", "/wordstat_report", {"name": args["name"]})
        if not res.get("ok"):
            return res
        return wait_job(res["job_id"], args.get("wait_s", 120))
    if name == "keyso_job":
        return wait_job(args["job_id"], args.get("wait_s", 0))
    if name == "keyso_stop":
        return call("POST", "/stop", {})
    return {"ok": False, "code": "unknown_tool", "message": name}


def reply(msg_id, result=None, error=None):
    out = {"jsonrpc": "2.0", "id": msg_id}
    if error is not None:
        out["error"] = error
    else:
        out["result"] = result
    sys.stdout.write(json.dumps(out, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def handle(msg):
    method = msg.get("method")
    msg_id = msg.get("id")
    if method == "initialize":
        return reply(msg_id, {
            "protocolVersion": msg.get("params", {}).get("protocolVersion", "2024-11-05"),
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "keyso", "version": "0.1.0"},
        })
    if method in ("notifications/initialized", "initialized"):
        return None
    if method == "ping":
        return reply(msg_id, {})
    if method == "tools/list":
        return reply(msg_id, {"tools": TOOLS})
    if method == "tools/call":
        params = msg.get("params") or {}
        try:
            result = run_tool(params.get("name"), params.get("arguments") or {})
        except Exception as exc:  # noqa: BLE001
            result = {"ok": False, "code": "internal", "message": str(exc)[:300]}
        return reply(msg_id, {"content": [{"type": "text", "text": json.dumps(result, ensure_ascii=False)}],
                              "isError": not result.get("ok", False)})
    if method in ("resources/list", "prompts/list"):
        key = "resources" if method.startswith("resources") else "prompts"
        return reply(msg_id, {key: []})
    if msg_id is not None:
        return reply(msg_id, error={"code": -32601, "message": "method not found: %s" % method})
    return None


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except Exception:  # noqa: BLE001
            continue
        if isinstance(msg, list):
            for item in msg:
                handle(item)
        else:
            handle(msg)


if __name__ == "__main__":
    main()
