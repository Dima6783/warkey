"""Каталог серверов WARKEY. Список лежит в servers.json, его читают игра и сайт.

  python catalog.py check адрес:порт        отвечает ли сервер
  python catalog.py review заявка.json      проверить заявку с GitHub, ответ печатается для комментария
  python catalog.py add заявка.json         проверить и внести в servers.json
  python catalog.py remove адрес:порт       убрать из servers.json
  python catalog.py status status.json      опросить все серверы для сайта

Заявку присылает незнакомый человек, поэтому каждое поле проверяется.
"""
import concurrent.futures
import ipaddress
import json
import pathlib
import re
import socket
import struct
import sys
import time

PROTOCOL = 3
MAX_SERVERS = 60
MAX_FRAME = 64 * 1024
FILE = pathlib.Path(__file__).resolve().parent / "servers.json"
ADDRESS = re.compile(r"([A-Za-z0-9](?:[A-Za-z0-9.-]{0,78}[A-Za-z0-9])?):(\d{1,5})")
# заголовки полей в .github/ISSUE_TEMPLATE/server.yml
FIELDS = {"Название": "name", "Адрес и порт": "address", "Где находится": "region", "Описание": "about"}
LIMITS = {"name": 28, "region": 24, "about": 80}


class Bad(Exception):
    """Ошибка, которую надо показать автору заявки."""


def clean(text, limit):
    """Одна строка без управляющих знаков и разметки."""
    text = "".join(c if c.isprintable() and c not in "<>`[]|*@#\\" else " " for c in str(text))
    return " ".join(text.split())[:limit].strip()


def split(address):
    m = ADDRESS.fullmatch(address)
    if not m or not 1 <= int(m.group(2)) <= 65535:
        raise Bad("Адрес нужен в виде `адрес:порт`, например `play.example.com:7777`")
    return m.group(1).lower(), int(m.group(2))


def ask(address, public=True, timeout=5):
    """Спрашивает у сервера список комнат так же, как это делает игра."""
    host, port = split(address)
    try:
        ip = socket.getaddrinfo(host, port, socket.AF_INET, socket.SOCK_STREAM)[0][4][0]
    except OSError:
        raise Bad("Такой адрес не найден")
    if public and not ipaddress.ip_address(ip).is_global:
        raise Bad("Это адрес домашней сети, из интернета он не виден")
    end = time.monotonic() + timeout * 2
    try:
        begin = time.monotonic()
        with socket.create_connection((ip, port), timeout) as s:
            ping = round((time.monotonic() - begin) * 1000)
            body = b'{"op":"list"}'
            s.sendall(struct.pack("<IB", len(body), ord("J")) + body)

            def read(n):
                data = b""
                while len(data) < n:
                    part = s.recv(min(65536, n - len(data)))
                    if not part or time.monotonic() > end:
                        raise OSError
                    data += part
                return data

            size, kind = struct.unpack("<IB", read(5))
            if size > MAX_FRAME or kind != ord("J"):
                raise Bad("По этому адресу отвечает не сервер WARKEY")
            answer = json.loads(read(size))
    except (ValueError, RecursionError):
        raise Bad("По этому адресу отвечает не сервер WARKEY")
    except OSError:
        raise Bad("Сервер не отвечает. Проверьте, что он запущен и порт TCP открыт для интернета")
    if not isinstance(answer, dict) or answer.get("op") != "list" or not isinstance(answer.get("rooms"), list):
        raise Bad("По этому адресу отвечает не сервер WARKEY")
    if answer.get("protocol") != PROTOCOL:
        raise Bad(f"У сервера протокол {clean(answer.get('protocol'), 10)}, а нужен {PROTOCOL}. Обновите сервер")
    players = [r.get("players") for r in answer["rooms"] if isinstance(r, dict)]
    return {"rooms": len(players), "players": sum(p for p in players if type(p) is int and 0 <= p <= 10), "ping": ping}


def load():
    return json.loads(FILE.read_text(encoding="utf-8"))["servers"]


def save(servers):
    FILE.write_text(json.dumps({"v": 1, "servers": servers}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")


def parse(body):
    """Поля формы GitHub: заголовок третьего уровня, под ним ответ."""
    found = {}
    for part in re.split(r"^### ", (body or "").replace("\r", ""), flags=re.M)[1:]:
        title, _, value = part.partition("\n")
        key = FIELDS.get(title.strip())
        if key and key not in found:
            value = value.strip()
            found[key] = "" if value == "_No response_" else value
    item = {k: clean(found.get(k, ""), n) for k, n in LIMITS.items()}
    if not item["name"]:
        raise Bad("Впишите название сервера")
    host, port = split(found.get("address", "").strip())
    return {"name": item["name"], "address": f"{host}:{port}", "region": item["region"], "about": item["about"]}


def review(event, public=True):
    item = parse(event["issue"].get("body"))
    servers = load()
    if len(servers) >= MAX_SERVERS and all(s["address"] != item["address"] for s in servers):
        raise Bad("В каталоге нет места")
    return item, ask(item["address"], public)


def add(event, public=True):
    item, _ = review(event, public)
    servers = [s for s in load() if s["address"] != item["address"]]
    save(servers + [item])
    return item


def status(public=True):
    def one(item):
        try:
            return {**item, "online": True, **ask(item["address"], public)}
        except Bad:
            return {**item, "online": False, "rooms": 0, "players": 0}
    with concurrent.futures.ThreadPoolExecutor(16) as pool:
        rows = list(pool.map(one, load()))
    rows.sort(key=lambda r: (not r["online"], -r["players"], r["name"]))
    return {"v": 1, "time": int(time.time()), "servers": rows}


def main():
    sys.stdout.reconfigure(encoding="utf-8")
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    command, arg = sys.argv[1:]
    try:
        if command == "check":
            r = ask(arg, public=False)
            print(f"Сервер отвечает: комнат {r['rooms']}, игроков {r['players']}, {r['ping']} мс")
        elif command == "review":
            item, r = review(json.loads(pathlib.Path(arg).read_text(encoding="utf-8")))
            print(f"Сервер `{item['address']}` отвечает, комнат: {r['rooms']}. Заявка ждёт одобрения автора игры.")
        elif command == "add":
            item = add(json.loads(pathlib.Path(arg).read_text(encoding="utf-8")))
            print(f"Сервер «{item['name']}» (`{item['address']}`) в каталоге. В игре он появится через несколько минут.")
        elif command == "remove":
            before = load()
            after = [s for s in before if s["address"] != arg.lower()]
            save(after)
            print(f"Убрано серверов: {len(before) - len(after)}")
        elif command == "status":
            pathlib.Path(arg).write_text(json.dumps(status(), ensure_ascii=False), encoding="utf-8")
        else:
            raise SystemExit(__doc__)
    except Bad as problem:
        print(problem)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
