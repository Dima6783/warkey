"""Проверка сервера: python -m unittest test_server -v"""
import asyncio
import json
import os
import pathlib
import struct
import tempfile
import unittest

import server as srv


class Peer:
    @classmethod
    async def open(cls, port):
        self = cls()
        self.r, self.w = await asyncio.open_connection("127.0.0.1", port)
        return self

    def raw(self, kind, data):
        self.w.write(struct.pack("<IB", len(data), ord(kind)) + data)

    def json(self, **m):
        m.setdefault("protocol", srv.PROTOCOL)
        self.raw("J", json.dumps(m).encode())

    async def get(self):
        size, kind = struct.unpack("<IB", await asyncio.wait_for(self.r.readexactly(5), 2))
        data = await self.r.readexactly(size)
        return json.loads(data) if kind == ord("J") else data

    async def ended(self):
        while await asyncio.wait_for(self.r.read(4096), 2):
            pass
        return True


def sample_map(**extra):
    marks = "." * 256
    marks = "T" * 5 + "D" * 5 + "AB" + marks[12:]
    return dict({"v": 1, "name": "Двор", "w": 16, "d": 16, "theme": 1, "cells": "." * 256, "marks": marks}, **extra)


class ServerTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.s = srv.Server(max_rooms=2, maps=srv.MapStore(self.tmp.name, 3))
        self.l = await asyncio.start_server(self.s.handle, "127.0.0.1", 0)
        self.port = self.l.sockets[0].getsockname()[1]
        self.peers = []

    async def asyncTearDown(self):
        for p in self.peers:
            p.w.close()
        self.l.close()
        await asyncio.sleep(.02)

    async def peer(self):
        p = await Peer.open(self.port)
        self.peers.append(p)
        return p

    async def pair(self, **extra):
        host, guest = await self.peer(), await self.peer()
        host.json(op="create", name="Порт", player="Аня", mode="dm", **extra)
        room = (await host.get())["room"]
        return host, guest, room

    async def test_list_join_relay(self):
        host, guest, room = await self.pair()
        guest.json(op="list")
        rooms = (await guest.get())["rooms"]
        self.assertEqual([(r["name"], r["mode"], r["players"]) for r in rooms], [("Порт", "dm", 1)])
        guest.json(op="join", room=room, player="Боря")
        gid = (await guest.get())["id"]
        self.assertEqual((await host.get())["name"], "Боря")
        guest.raw("D", b"input")
        self.assertEqual(await host.get(), struct.pack("<I", gid) + b"input")
        host.raw("D", struct.pack("<I", 0) + b"all")
        host.raw("D", struct.pack("<I", gid) + b"one")
        self.assertEqual([await guest.get(), await guest.get()], [b"all", b"one"])

    async def test_password(self):
        _, guest, room = await self.pair(password="соль")
        guest.json(op="join", room=room, password="нет")
        self.assertEqual((await guest.get())["op"], "error")
        guest.json(op="join", room=room, password="соль")
        self.assertEqual((await guest.get())["op"], "joined")

    async def test_host_leaves(self):
        host, guest, room = await self.pair()
        guest.json(op="join", room=room)
        await guest.get()
        host.w.close()
        self.assertEqual((await guest.get())["op"], "closed")
        self.assertEqual(self.s.rooms, {})

    async def test_guest_leaves(self):
        host, guest, room = await self.pair()
        guest.json(op="join", room=room)
        await guest.get()
        await host.get()
        guest.w.close()
        self.assertEqual((await host.get())["op"], "peer_leave")

    async def test_bad_input(self):
        p = await self.peer()
        for bad in (b"{", b"[]", b'{"op":"join","room":[],"protocol":4}', b'{"op":"create","mode":[],"name":5,"protocol":4}'):
            p.raw("J", bad)
        self.assertEqual((await p.get())["op"], "error")
        self.assertEqual((await p.get())["op"], "created")

    async def test_old_version(self):
        p = await self.peer()
        p.json(op="create", protocol=0)
        self.assertEqual((await p.get())["op"], "error")

    async def test_oversized_frame(self):
        p = await self.peer()
        p.w.write(struct.pack("<IB", srv.MAX_FRAME + 1, ord("D")))
        self.assertTrue(await p.ended())

    async def test_flood(self):
        p = await self.peer()
        for _ in range(srv.RATE["guest"][0] * (srv.BURST + 1)):
            p.raw("D", b"x")
        self.assertTrue(await p.ended())

    async def test_burst_after_stall(self):
        """Три секунды ввода и голоса одним куском: так бывает, когда телефон терял сеть"""
        host, guest, room = await self.pair()
        guest.json(op="join", room=room)
        await guest.get()
        await host.get()
        for _ in range(3 * 55):
            guest.raw("D", b"x" * 100)
        for _ in range(3 * 55):
            await host.get()
        guest.json(op="ping", t=1)
        self.assertEqual((await guest.get())["op"], "pong")

    async def test_everyone_talks(self):
        """Секунда, в которой говорят все девять гостей: ведущий раздаёт каждый пакет каждому"""
        host, guest, room = await self.pair()
        guest.json(op="join", room=room)
        gid = (await guest.get())["id"]
        await host.get()

        async def count():
            return len([await guest.get() for _ in range(9 * 25 * 3)])
        got = asyncio.create_task(count())
        for _ in range(3):  # три секунды подряд
            for i in range(9 * 25 * 9):
                host.raw("D", struct.pack("<I", gid if i % 9 == 0 else 999999) + b"v" * 263)
            await host.w.drain()
            await asyncio.sleep(1)
        self.assertEqual(await got, 9 * 25 * 3)
        host.json(op="ping", t=1)
        self.assertEqual((await host.get())["op"], "pong")

    async def test_password_guessing(self):
        _, guest, room = await self.pair(password="соль")
        for _ in range(srv.TRIES):
            guest.json(op="join", room=room, password="нет")
            self.assertEqual((await guest.get())["op"], "error")
        guest.json(op="join", room=room, password="соль")
        self.assertEqual((await guest.get())["op"], "error")
        self.s.misses.clear()
        guest.json(op="join", room=room, password="соль")
        self.assertEqual((await guest.get())["op"], "joined")

    async def test_stop(self):
        host, guest, room = await self.pair()
        guest.json(op="join", room=room)
        await guest.get()
        self.s.stop()
        self.assertEqual((await guest.get())["op"], "closed")
        self.assertTrue(await guest.ended())

    async def test_room_info(self):
        _, guest, _ = await self.pair(map="Склад", bots=False)
        guest.json(op="list")
        room = (await guest.get())["rooms"][0]
        self.assertEqual((room["map"], room["bots"]), ("Склад", False))

    async def test_kick(self):
        host, guest, room = await self.pair()
        guest.json(op="join", room=room)
        gid = (await guest.get())["id"]
        await host.get()
        guest.json(op="kick", id=gid - 1)  # гость исключать не может
        host.json(op="kick", id=gid)
        self.assertEqual((await host.get())["op"], "peer_leave")
        self.assertEqual((await guest.get())["op"], "closed")
        self.assertEqual(len(self.s.rooms), 1)

    async def test_maps(self):
        p = await self.peer()
        p.json(op="map_put", player="Аня", map=sample_map(evil="x"))
        saved = await p.get()
        self.assertEqual(saved["op"], "map_saved")
        p.json(op="maps")
        listed = (await p.get())["maps"]
        self.assertEqual([(m["name"], m["author"]) for m in listed], [("Двор", "Аня")])
        p.json(op="map_get", id=saved["id"])
        got = (await p.get())["map"]
        self.assertEqual(got["cells"], "." * 256)
        self.assertNotIn("evil", got)
        # карта переживает перезапуск
        self.assertIn(saved["id"], srv.MapStore(self.tmp.name).maps)
        self.assertEqual(len(list(pathlib.Path(self.tmp.name).iterdir())), 1)

    async def test_bad_maps(self):
        p = await self.peer()
        for bad in (None, [], sample_map(w=15), sample_map(w=1e9), sample_map(cells="x" * 256), sample_map(cells="."),
                    sample_map(marks="." * 256), sample_map(w="16"), sample_map(d=float("nan"))):
            p.json(op="map_put", map=bad)
            self.assertEqual((await p.get())["op"], "error", bad)
        p.json(op="map_get", id="../server")
        self.assertEqual((await p.get())["op"], "error")
        self.assertEqual(self.s.maps.maps, {})

    async def test_upload_rules(self):
        p = await self.peer()
        self.s.upload_password = "соль"
        p.json(op="map_put", map=sample_map(), password="нет")
        self.assertEqual((await p.get())["op"], "error")
        p.json(op="map_put", map=sample_map(), password="соль")
        self.assertEqual((await p.get())["op"], "map_saved")
        self.s.allow_upload = False
        p.json(op="map_put", map=sample_map(), password="соль")
        self.assertEqual((await p.get())["op"], "error")

    async def test_discovery(self):
        loop = asyncio.get_running_loop()
        answer = loop.create_future()

        class Ask(asyncio.DatagramProtocol):
            def datagram_received(self, data, addr):
                answer.set_result(json.loads(data))

        t1, _ = await loop.create_datagram_endpoint(lambda: srv.Discovery(self.s, 7777), local_addr=("127.0.0.1", 0))
        t2, _ = await loop.create_datagram_endpoint(Ask, local_addr=("127.0.0.1", 0))
        t2.sendto(b"other", t1.get_extra_info("sockname"))
        t2.sendto(srv.DISCOVERY_ASK, t1.get_extra_info("sockname"))
        self.assertEqual((await asyncio.wait_for(answer, 2))["sid"], self.s.sid)
        t1.close()
        t2.close()

    def test_config(self):
        path = pathlib.Path(self.tmp.name) / "server.json"
        path.write_text('{"port": 9000}', encoding="utf-8")
        os.environ["WARKEY_ALLOW_UPLOAD"] = "false"
        self.addCleanup(os.environ.pop, "WARKEY_ALLOW_UPLOAD")
        config = srv.load_config(path)
        self.assertEqual((config["port"], config["allow_upload"], config["max_rooms"]), (9000, False, 100))
        for bad in ('{"prot": 1}', '{"port": "9000"}'):
            path.write_text(bad, encoding="utf-8")
            self.assertRaises(ValueError, srv.load_config, path)

    async def test_room_limits(self):
        for _ in range(2):
            (await self.peer()).json(op="create")
        await asyncio.sleep(.05)
        p = await self.peer()
        p.json(op="create")
        self.assertEqual((await p.get())["op"], "error")


if __name__ == "__main__":
    unittest.main()
