"""Проверка каталога с настоящим сервером: python -m unittest test_catalog"""
import asyncio
import pathlib
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "server"))
import catalog
import server


def form(name="Мой сервер", address="127.0.0.1:7777", region="Москва", about="_No response_"):
    return {"issue": {"body": f"### Название\n\n{name}\n\n### Адрес и порт\n\n{address}\n\n### Где находится\n\n{region}\n\n### Описание\n\n{about}"}}


class Catalog(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.loop = asyncio.new_event_loop()
        threading.Thread(target=cls.loop.run_forever, daemon=True).start()
        game = server.Server()
        cls.listener = asyncio.run_coroutine_threadsafe(asyncio.start_server(game.handle, "127.0.0.1", 0), cls.loop).result()
        cls.address = "127.0.0.1:%d" % cls.listener.sockets[0].getsockname()[1]

    @classmethod
    def tearDownClass(cls):
        cls.loop.call_soon_threadsafe(cls.listener.close)

    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.addCleanup(self.folder.cleanup)
        catalog.FILE = pathlib.Path(self.folder.name) / "servers.json"
        catalog.save([])

    def test_protocol_is_same(self):
        self.assertEqual(catalog.PROTOCOL, server.PROTOCOL)

    def test_add_update_status(self):
        catalog.add(form(address=self.address), public=False)
        catalog.add(form(name="Новое имя", address=self.address), public=False)
        self.assertEqual([s["name"] for s in catalog.load()], ["Новое имя"])
        self.assertEqual(catalog.load()[0]["about"], "")
        row = catalog.status(public=False)["servers"][0]
        self.assertTrue(row["online"])
        self.assertEqual((row["rooms"], row["players"]), (0, 0))

    def test_home_address_is_refused(self):
        for address in (self.address, "192.168.1.5:7777", "localhost:7777", "169.254.169.254:80"):
            with self.assertRaises(catalog.Bad):
                catalog.add(form(address=address))
        self.assertEqual(catalog.load(), [])

    def test_bad_address(self):
        for address in ("", "host", "host:0", "host:99999", "a b:7777", "-x:7777", "host:7777; ls", "http://host:7777"):
            with self.assertRaises(catalog.Bad):
                catalog.parse(form(address=address)["issue"]["body"])

    def test_markup_is_removed(self):
        item = catalog.parse(form(name="<b>@all</b> [x](y)\x00" + "я" * 90)["issue"]["body"])
        self.assertLessEqual(len(item["name"]), 28)
        self.assertFalse(set("<>@[]") & set(item["name"]))

    def test_dead_server(self):
        catalog.save([{"name": "x", "address": "127.0.0.1:1", "region": "", "about": ""}])
        self.assertFalse(catalog.status(public=False)["servers"][0]["online"])


if __name__ == "__main__":
    unittest.main()
