"""Сервер WARKEY: комнаты, пересылка данных между игроками и общие карты.

Запуск:  python server.py                        (настройки из server.json рядом, если он есть)
         python server.py --config my.json --port 9000

Все настройки описаны в README.md в этой папке.

Нужен Python 3.9+, сторонних библиотек нет.

Кадр протокола: 4 байта длины (little-endian), 1 байт типа, данные.
  J  управляющее сообщение JSON
  D  игровые данные. От ведущего: 4 байта id получателя (0 = всем) + данные.
     Игроку приходят чистые данные, ведущему приходят 4 байта id отправителя + данные.
Матч считает компьютер ведущего, сервер его правил не знает.
"""
import argparse
import asyncio
import hashlib
import hmac
import ipaddress
import json
import logging
import os
import pathlib
import secrets
import signal
import socket
import struct
import time

VERSION = "1.5"
PROTOCOL = 4
MAX_FRAME = 64 * 1024
MAX_PLAYERS = 10
IDLE_SECONDS = 20
# кадров и байт в секунду. Ведущий раздаёт голос: 9 говорящих по 25 пакетов 9 слушателям, это 2025 кадров.
# Обычный игрок шлёт ввод и свой голос
RATE = {"host": (4000, 4_000_000), "guest": (150, 60_000)}
BURST = 5  # за столько секунд копится запас: после обрыва мобильной сети данные приходят разом
TRIES = 10  # неверных паролей с одного адреса за 10 минут
BACKLOG = 512 * 1024  # отстающего клиента отключаем, чтобы он не съел память
MODES = {"short", "full", "dm"}
DISCOVERY_PORT = 7778
DISCOVERY_ASK = b"WARKEY??"
MAP_SIDE = (16, 64)
MAP_TILES = set(".#w123rdotc")
MAP_MARKS = set(".ABTD")
UPLOADS_PER_HOUR = 20  # карт с одного адреса
DEFAULTS = {
    "name": "WARKEY",      # имя сервера в списке
    "host": "0.0.0.0",            # адрес, на котором слушать
    "port": 7777,
    "max_rooms": 100,
    "max_per_ip": 12,             # соединений с одного адреса
    "discovery": True,            # отвечать на поиск в локальной сети
    "maps_dir": "maps",           # где лежат общие карты
    "max_maps": 500,
    "allow_upload": True,         # можно ли игрокам загружать карты
    "upload_password": "",        # если задан, загрузка только с паролем
}
log = logging.getLogger("warkey")


def load_config(path):
    """Настройки по умолчанию, поверх них файл, поверх него переменные WARKEY_*."""
    config = dict(DEFAULTS)
    if path.exists():
        data = json.loads(path.read_text(encoding="utf-8-sig"))
        unknown = set(data) - set(DEFAULTS)
        if unknown:
            raise ValueError(f"неизвестные настройки в {path.name}: {', '.join(sorted(unknown))}")
        config.update(data)
    for key, default in DEFAULTS.items():
        value = os.environ.get("WARKEY_" + key.upper())
        if value is not None:
            config[key] = value.lower() in ("1", "true", "yes") if isinstance(default, bool) else type(default)(value)
    for key, default in DEFAULTS.items():
        if type(config[key]) is not type(default):
            raise ValueError(f"настройка {key}: нужен тип {type(default).__name__}")
    return config


def clean_map(data):
    """Карта от игрока: остаются только известные поля, иначе None."""
    if not isinstance(data, dict):
        return None
    w, d, theme = data.get("w"), data.get("d"), data.get("theme", 0)
    for side in (w, d):
        if not isinstance(side, (int, float)) or side != side or not MAP_SIDE[0] <= side <= MAP_SIDE[1] or side != int(side):
            return None
    w, d = int(w), int(d)
    cells, marks = data.get("cells"), data.get("marks")
    for text, letters in ((cells, MAP_TILES), (marks, MAP_MARKS)):
        if not isinstance(text, str) or len(text) != w * d or not set(text) <= letters:
            return None
    if marks.count("T") < 5 or marks.count("D") < 5 or "A" not in marks:
        return None
    theme = int(theme) if isinstance(theme, (int, float)) and theme in (0, 1, 2, 3) else 0
    return {"v": 1, "name": clean(data.get("name"), 28, "Без названия"), "w": w, "d": d, "theme": theme,
            "cells": cells, "marks": marks}


class MapStore:
    """Общие карты: по файлу на карту. Чтобы убрать карту, удалите файл и перезапустите сервер."""

    def __init__(self, folder, limit=500):
        self.folder = pathlib.Path(folder) if folder else None
        self.limit = limit
        self.maps = {}
        if self.folder and self.folder.is_dir():
            for path in sorted(self.folder.glob("*.json"))[:limit]:
                try:
                    data = json.loads(path.read_text(encoding="utf-8"))
                    item = clean_map(data)
                except (ValueError, OSError):
                    item = None
                if item:
                    item["author"] = clean(data.get("author"), 16, "")
                    self.maps[path.stem] = item
                else:
                    log.warning("карта %s повреждена, пропускаю", path.name)

    def add(self, item, author):
        """Возвращает id карты или None, если нет места. Одинаковые карты не дублируются."""
        key = hashlib.sha256((item["cells"] + item["marks"] + str(item["w"])).encode()).hexdigest()[:16]
        if key in self.maps:
            return key
        if len(self.maps) >= self.limit:
            return None
        item = dict(item, author=author)
        if self.folder:
            self.folder.mkdir(parents=True, exist_ok=True)
            part = self.folder / (key + ".part")
            part.write_text(json.dumps(item, ensure_ascii=False), encoding="utf-8")
            part.replace(self.folder / (key + ".json"))
        self.maps[key] = item
        return key

    def listing(self):
        # ответ должен поместиться в один кадр протокола
        last = list(self.maps.items())[-300:]
        return [{"id": k, "name": m["name"], "w": m["w"], "d": m["d"], "author": m["author"]} for k, m in reversed(last)]


def clean(value, limit, default):
    """Имя без управляющих символов и лишних пробелов."""
    if not isinstance(value, str):
        return default
    text = " ".join("".join(c if c.isprintable() else " " for c in value).split())
    return text[:limit] or default


class Client:
    def __init__(self, cid, writer):
        self.id = cid
        self.writer = writer
        self.ip = (writer.get_extra_info("peername") or ("?",))[0]
        self.name = "Игрок"
        self.room = None
        self.seen = time.monotonic()
        self.role = None
        self.frames = self.bytes = 0  # сколько ещё можно прислать

    def send(self, kind, data):
        if self.writer.is_closing():
            return
        if self.writer.transport.get_write_buffer_size() > BACKLOG:
            log.info("клиент %s отстал, отключаю", self.id)
            self.writer.transport.abort()
            return
        self.writer.write(struct.pack("<IB", len(data), ord(kind)) + data)

    def json(self, **message):
        self.send("J", json.dumps(message, ensure_ascii=False).encode())

    def over_limit(self, size):
        role = "host" if self.room and self.room.host is self else "guest"
        frames, volume = RATE[role]
        now = time.monotonic()
        past = BURST if role != self.role else now - self.seen  # новая роль: полный запас
        self.seen, self.role = now, role
        self.frames = min(frames * BURST, self.frames + frames * past) - 1
        self.bytes = min(volume * BURST, self.bytes + volume * past) - size
        return self.frames < 0 or self.bytes < 0


class Room:
    def __init__(self, rid, name, mode, password, host, map_name="", bots=True):
        self.id = rid
        self.name = name
        self.mode = mode
        self.password = password
        self.host = host
        self.map = map_name
        self.bots = bots
        self.members = {host.id: host}

    def info(self):
        return {"id": self.id, "name": self.name, "mode": self.mode, "host": self.host.name, "map": self.map, "bots": self.bots,
                "players": len(self.members), "max": MAX_PLAYERS, "locked": bool(self.password)}


class Server:
    def __init__(self, max_rooms=100, max_per_ip=12, name=DEFAULTS["name"], maps=None, allow_upload=True, upload_password=""):
        self.name = name
        self.sid = secrets.token_hex(6)  # по нему игра узнаёт один и тот же сервер под разными адресами
        self.maps = maps or MapStore(None)
        self.allow_upload = allow_upload
        self.upload_password = upload_password
        self.uploads = {}
        self.misses = {}  # адрес -> когда ошибались с паролем комнаты
        self.clients = {}
        self.rooms = {}
        self.max_rooms = max_rooms
        self.max_per_ip = max_per_ip
        self.next_id = 1

    def new_id(self):
        self.next_id += 1
        return self.next_id - 1

    async def handle(self, reader, writer):
        client = Client(self.new_id(), writer)
        if sum(c.ip == client.ip for c in self.clients.values()) >= self.max_per_ip:
            writer.close()
            return
        self.clients[client.id] = client
        try:
            while True:
                head = await asyncio.wait_for(reader.readexactly(5), IDLE_SECONDS)
                size, kind = struct.unpack("<IB", head)
                if size > MAX_FRAME:
                    log.info("клиент %s прислал слишком большой кадр", client.id)
                    break
                data = await asyncio.wait_for(reader.readexactly(size), IDLE_SECONDS)
                if client.over_limit(size + 5):
                    client.json(op="error", text="Слишком много данных, соединение закрыто")
                    break
                if kind == ord("D"):
                    self.relay(client, data)
                elif kind == ord("J"):
                    self.control(client, data)
                else:
                    break
        except (asyncio.IncompleteReadError, asyncio.TimeoutError, ConnectionError, OSError):
            pass
        finally:
            self.leave(client)
            self.clients.pop(client.id, None)
            writer.close()

    def relay(self, client, data):
        room = client.room
        if not room:
            return
        if room.host is not client:
            room.host.send("D", struct.pack("<I", client.id) + data)
            return
        if len(data) < 4:
            return
        target = struct.unpack_from("<I", data)[0]
        if target:
            member = room.members.get(target)
            if member and member is not client:
                member.send("D", data[4:])
        else:
            for member in list(room.members.values()):
                if member is not client:
                    member.send("D", data[4:])

    def control(self, client, data):
        try:
            message = json.loads(data)
        except (ValueError, RecursionError):
            return
        if not isinstance(message, dict):
            return
        op = message.get("op")
        if op == "ping":
            client.json(op="pong", t=message.get("t") if isinstance(message.get("t"), (int, float)) else 0)
        elif op == "list":
            client.json(op="list", protocol=PROTOCOL, version=VERSION, sid=self.sid, name=self.name, rooms=[r.info() for r in self.rooms.values()])
        elif op in ("create", "join"):
            if message.get("protocol") != PROTOCOL:
                client.json(op="error", text="Версия игры не подходит этому серверу")
            elif client.room:
                client.json(op="error", text="Вы уже в комнате")
            else:
                client.name = clean(message.get("player"), 16, "Игрок")
                (self.create if op == "create" else self.join)(client, message)
        elif op == "leave":
            self.leave(client)
        elif op == "kick":
            self.kick(client, message.get("id"))
        elif op == "maps":
            client.json(op="maps", maps=self.maps.listing())
        elif op == "map_get":
            key = message.get("id")
            item = self.maps.maps.get(key) if isinstance(key, str) else None
            if item:
                client.json(op="map", map=item)
            else:
                client.json(op="error", text="Такой карты на сервере нет")
        elif op == "map_put":
            self.upload(client, message)

    def upload(self, client, message):
        now = time.monotonic()
        recent = [t for t in self.uploads.get(client.ip, []) if now - t < 3600]
        if not self.allow_upload:
            error = "Загрузка карт на этом сервере выключена"
        elif self.upload_password and not hmac.compare_digest(self.upload_password.encode(), clean(message.get("password"), 64, "").encode()):
            error = "Неверный пароль для загрузки карт"
        elif len(recent) >= UPLOADS_PER_HOUR:
            error = "Слишком много карт за час, попробуйте позже"
        else:
            item = clean_map(message.get("map"))
            error = "Карта не подходит: проверьте её в редакторе" if not item else None
        # неудачные попытки тоже считаются, иначе пароль можно подбирать
        self.uploads[client.ip] = recent + [now]
        if len(self.uploads) > 10000:
            self.uploads.clear()
        if not error:
            try:
                key = self.maps.add(item, clean(message.get("player"), 16, "Игрок"))
            except OSError as problem:
                log.error("не удалось сохранить карту: %s", problem)
                key = None
            if key:
                log.info("карта %s «%s» загружена", key, item["name"])
                client.json(op="map_saved", id=key, name=item["name"])
                return
            error = "Сервер не смог сохранить карту"
        client.json(op="error", text=error)

    def kick(self, client, target):
        room = client.room
        member = room.members.get(target) if room and room.host is client and isinstance(target, int) else None
        if member and member is not client:
            self.leave(member)
            member.json(op="closed", text="Ведущий исключил вас из комнаты")

    def create(self, client, message):
        if len(self.rooms) >= self.max_rooms:
            client.json(op="error", text="На сервере нет места для новых комнат")
            return
        mode = message.get("mode")
        room = Room(self.new_id(), clean(message.get("name"), 28, "Комната " + client.name),
                    mode if isinstance(mode, str) and mode in MODES else "short",
                    clean(message.get("password"), 32, ""), client,
                    clean(message.get("map"), 28, ""), message.get("bots") is not False)
        self.rooms[room.id] = room
        client.room = room
        client.json(op="created", room=room.id, id=client.id)
        log.info("комната %s «%s» создана", room.id, room.name)

    def join(self, client, message):
        rid = message.get("room")
        room = self.rooms.get(rid) if isinstance(rid, int) else None
        if not room:
            client.json(op="error", text="Комната уже закрыта")
        elif len(room.members) >= MAX_PLAYERS:
            client.json(op="error", text="Комната заполнена")
        elif room.password and not self.password_ok(client, room, message):
            client.json(op="error", text="Неверный пароль")
        else:
            room.members[client.id] = client
            client.room = room
            client.json(op="joined", room=room.id, id=client.id, mode=room.mode)
            room.host.json(op="peer_join", id=client.id, name=client.name)
            log.info("клиент %s вошёл в комнату %s", client.id, room.id)

    def password_ok(self, client, room, message):
        """После TRIES ошибок адрес ждёт: иначе пароль можно подобрать."""
        now = time.monotonic()
        recent = [t for t in self.misses.get(client.ip, []) if now - t < 600]
        ok = len(recent) < TRIES and hmac.compare_digest(room.password.encode(), clean(message.get("password"), 32, "").encode())
        if not ok:
            if len(self.misses) > 10000:
                self.misses.clear()
            self.misses[client.ip] = (recent + [now])[-TRIES:]
        return ok

    def stop(self):
        """Сервер останавливают: предупреждаем всех в комнатах."""
        for client in list(self.clients.values()):
            if client.room:
                client.room = None
                client.json(op="closed", text="Сервер остановлен")
            client.writer.close()
        self.rooms.clear()

    def leave(self, client):
        room, client.room = client.room, None
        if not room:
            return
        room.members.pop(client.id, None)
        if room.host is client:
            self.rooms.pop(room.id, None)
            for member in list(room.members.values()):
                member.room = None
                member.json(op="closed", text="Ведущий закрыл комнату")
            log.info("комната %s закрыта", room.id)
        else:
            room.host.json(op="peer_leave", id=client.id)


class Discovery(asyncio.DatagramProtocol):
    """Отвечает на поиск серверов. Только домашней сети, чтобы сервер не использовали для атак."""

    def __init__(self, server, port):
        self.server = server
        self.port = port

    def connection_made(self, transport):
        self.transport = transport

    def datagram_received(self, data, addr):
        if data != DISCOVERY_ASK or not ipaddress.ip_address(addr[0]).is_private:
            return
        rooms = [r.info() for r in self.server.rooms.values()][:4]
        answer = {"protocol": PROTOCOL, "sid": self.server.sid, "name": self.server.name, "port": self.port, "rooms": rooms}
        self.transport.sendto(json.dumps(answer, ensure_ascii=False).encode(), addr)


def addresses():
    """Адреса этого компьютера в домашней сети. Ничего не отправляет: система только выбирает, откуда отправляла бы."""
    found = []
    for target in ("192.168.0.1", "10.255.255.255", "1.1.1.1"):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            try:
                s.connect((target, 1))
                found.append(s.getsockname()[0])
            except OSError:
                pass
    return list(dict.fromkeys(found))


async def report(server):
    """Раз в час, если кто-то играет, пишет в журнал, сколько людей."""
    while True:
        await asyncio.sleep(3600)
        if server.rooms:
            log.info("комнат: %s, игроков: %s", len(server.rooms), sum(len(r.members) for r in server.rooms.values()))


async def main():
    here = pathlib.Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(description="Сервер WARKEY")
    parser.add_argument("--config", type=pathlib.Path, default=here / "server.json", help="файл настроек")
    parser.add_argument("--host", help="адрес, на котором слушать")
    parser.add_argument("--port", type=int)
    parser.add_argument("--max-rooms", type=int)
    parser.add_argument("--version", action="version", version=f"WARKEY server {VERSION}, протокол {PROTOCOL}")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s", datefmt="%H:%M:%S")
    try:
        config = load_config(args.config)
    except (ValueError, OSError) as problem:
        raise SystemExit(f"Ошибка в настройках: {problem}")
    for key in ("host", "port", "max_rooms"):
        if getattr(args, key) is not None:
            config[key] = getattr(args, key)
    maps = MapStore(here / config["maps_dir"], config["max_maps"])
    server = Server(config["max_rooms"], config["max_per_ip"], config["name"], maps,
                    config["allow_upload"], config["upload_password"])
    try:
        listener = await asyncio.start_server(server.handle, config["host"], config["port"])
    except OSError as problem:
        raise SystemExit(f"Порт {config['port']} открыть не удалось, возможно, сервер уже запущен: {problem}")
    log.info("WARKEY %s. Сервер «%s» слушает %s:%s, карт: %s. Остановить: Ctrl+C", VERSION, config["name"], config["host"], config["port"], len(maps.maps))
    if config["host"] in ("0.0.0.0", "::"):
        for ip in addresses():
            log.info("Адрес для игроков в вашей сети: %s:%s", ip, config["port"])
    if config["discovery"]:
        try:
            await asyncio.get_running_loop().create_datagram_endpoint(
                lambda: Discovery(server, config["port"]), local_addr=(config["host"], DISCOVERY_PORT))
        except OSError:
            log.warning("порт %s занят: поиск в локальной сети не работает", DISCOVERY_PORT)
    end = asyncio.Event()
    for name in ("SIGINT", "SIGTERM"):
        try:
            asyncio.get_running_loop().add_signal_handler(getattr(signal, name), end.set)
        except (NotImplementedError, AttributeError):
            pass  # в Windows Ctrl+C прерывает ожидание ниже
    log_task = asyncio.create_task(report(server))
    try:
        await end.wait()
    finally:
        log_task.cancel()
        listener.close()
        server.stop()
        await asyncio.sleep(.2)  # даём прощанию уйти
        log.info("Сервер остановлен")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
