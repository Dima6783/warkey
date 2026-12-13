"""Собирает папку выпуска: python make_release.py 1.4

Берёт готовые сборки из builds, складывает архивы в release/v1.4 и считает контрольные суммы.
Если есть makensis и dpkg-deb, собирает ещё установщик для Windows и пакет .deb для Linux.
"""
import hashlib
import io
import os
import pathlib
import shutil
import subprocess
import sys
import tarfile
import tempfile
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent
GAME = ROOT / "warkey"
SKIP = {".godot", "__pycache__"}

HOWTO = """WARKEY {v}
Ключ от боя у тебя.

Бесплатный командный шутер 5 на 5. Без доната и без рекламы.
Открытый код, лицензия MIT.

Windows: запустите установщик windows-setup.exe или распакуйте архив и запустите Warkey.exe.
Linux:   установите пакет .deb или распакуйте архив и запустите ./Warkey.x86_64
Android: откройте APK на телефоне и разрешите установку из этого источника. Нужен Android 7 или новее.

Игра по сети: всем нужна одна и та же версия игры.
В одной Wi-Fi сети один игрок нажимает «Создать в своей сети», остальные «Найти комнаты».
Язык: правый верхний угол меню. Голос: держите V, на телефоне кнопку «Голос».

ENGLISH
The key to the fight is yours.
Free 5 on 5 team shooter. Open source, MIT license.
Windows: unzip and run Warkey.exe. Linux: unpack and run ./Warkey.x86_64. Android 7+: open the APK and allow installation.
Multiplayer: everyone needs the same game version. One player picks "Create on local network", the others pick "Find rooms". Voice chat: hold V.

TÜRKÇE
Savaşın anahtarı sende.
Ücretsiz 5'e 5 takım nişancı oyunu. Açık kaynak, MIT lisansı.
Windows: arşivi aç ve Warkey.exe'yi çalıştır. Linux: arşivi aç ve ./Warkey.x86_64'ü çalıştır. Android 7+: APK'yı aç ve yüklemeye izin ver.
Çok oyunculu: herkeste aynı oyun sürümü olmalı. Bir oyuncu "Yerel ağda oluştur", diğerleri "Oda bul" seçer. Sesli sohbet: V tuşunu basılı tut.

УКРАЇНСЬКА
Ключ від бою в тебе.
Безкоштовний командний шутер 5 на 5. Відкритий код, ліцензія MIT.
Windows: розпакуйте архів і запустіть Warkey.exe. Linux: розпакуйте й запустіть ./Warkey.x86_64. Android 7+: відкрийте APK і дозвольте встановлення.
Гра в мережі: у всіх має бути однакова версія гри. Один гравець натискає «Створити локально», решта «Знайти кімнати». Голосовий чат: тримайте V.
"""


def licenses():
    """Тексты лицензий Godot и его библиотек: их нужно прикладывать к игре."""
    exe = os.environ.get("GODOT") or next((ROOT / "godot-editor" / "app").glob("*console*.exe"))
    script = ROOT / "release" / "_licenses.gd"
    target = ROOT / "release" / "_licenses.txt"
    script.parent.mkdir(exist_ok=True)
    script.write_text('''extends SceneTree
func _init():
	var f := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	f.store_string("Игра создана на Godot Engine.\\n\\n" + Engine.get_license_text() + "\\n\\n")
	for c in Engine.get_copyright_info():
		f.store_string(c.name + "\\n")
		for p in c.parts: f.store_string("  (c) " + ", ".join(p.copyright) + "\\n  " + p.license + "\\n")
	var l := Engine.get_license_info()
	for k in l: f.store_string("\\n===== " + k + " =====\\n" + l[k] + "\\n")
	quit()
''', encoding="utf-8")
    subprocess.run([str(exe), "--headless", "--script", str(script), "--", str(target)], check=True, capture_output=True, timeout=60)
    text = target.read_bytes()
    script.unlink()
    target.unlink()
    if len(text) < 1000:
        raise SystemExit("Не удалось получить тексты лицензий Godot")
    return text


def tree(folder):
    for p in sorted(folder.rglob("*")):
        if p.is_file() and not SKIP & set(p.relative_to(folder).parts) and p.name != "server.json" and (ROOT / "server" / "maps") not in p.parents:
            yield p


def installers(out, base, version):
    """Установщик Windows и пакет .deb. Не хватает программы: пропускаем и говорим об этом."""
    pack = ROOT / "installer"
    if shutil.which("makensis"):
        subprocess.run(["makensis", "-V2", "-INPUTCHARSET", "UTF8", f"-DVERSION={version}", f"-DOUT={out / (base + 'windows-setup.exe')}", str(pack / "windows.nsi")], check=True)
    else:
        print("makensis нет, выпуск будет без установщика Windows")
    if not shutil.which("dpkg-deb"):
        print("dpkg-deb нет, выпуск будет без пакета .deb")
        return
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp) / "deb"

        def put(source, target, mode=0o644):
            p = root / target
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(source if isinstance(source, bytes) else source.read_bytes())
            p.chmod(mode)
        put(ROOT / "builds/linux/Warkey.x86_64", "usr/lib/warkey/Warkey.x86_64", 0o755)
        put(b"#!/bin/sh\nexec /usr/lib/warkey/Warkey.x86_64 \"$@\"\n", "usr/games/warkey", 0o755)
        put(pack / "warkey.desktop", "usr/share/applications/warkey.desktop")
        put(GAME / "icon.svg", "usr/share/icons/hicolor/scalable/apps/warkey.svg")
        put((ROOT / "LICENSE").read_bytes() + b"\n\n" + licenses(), "usr/share/doc/warkey/copyright")
        size = sum(p.stat().st_size for p in root.rglob("*") if p.is_file()) // 1024
        put((pack / "control").read_text(encoding="utf-8").format(version=version, size=size).encode(), "DEBIAN/control")
        for p in [root, *root.rglob("*")]:
            if p.is_dir():
                p.chmod(0o755)
        subprocess.run(["dpkg-deb", "--root-owner-group", "-Zxz", "--build", str(root), str(out / (base + "linux.deb"))], check=True)


def main():
    version = sys.argv[1] if len(sys.argv) > 1 else "1.4"
    out = ROOT / "release" / ("v" + version)
    out.mkdir(parents=True, exist_ok=True)
    for old in out.iterdir():
        if old.name.startswith("Warkey-") or old.name == "SHA256.txt":
            old.unlink()
    base = f"Warkey-{version}-"
    howto = HOWTO.format(v=version).encode("utf-8-sig")
    lic = licenses()
    mit = (ROOT / "LICENSE").read_bytes()

    with zipfile.ZipFile(out / (base + "windows.zip"), "w", zipfile.ZIP_DEFLATED) as z:
        z.write(ROOT / "builds/windows/Warkey.exe", "Warkey.exe")
        z.writestr("Прочти меня.txt", howto)
        z.writestr("Лицензии Godot.txt", lic)
        z.writestr("LICENSE.txt", mit)

    with tarfile.open(out / (base + "linux.tar.gz"), "w:gz") as t:
        info = t.gettarinfo(ROOT / "builds/linux/Warkey.x86_64", "Warkey/Warkey.x86_64")
        info.mode = 0o755  # иначе Linux не даст запустить файл
        with open(ROOT / "builds/linux/Warkey.x86_64", "rb") as f:
            t.addfile(info, f)
        for name, data in (("README.txt", howto), ("GODOT_LICENSES.txt", lic), ("LICENSE.txt", mit)):
            info = tarfile.TarInfo("Warkey/" + name)
            info.size = len(data)
            t.addfile(info, io.BytesIO(data))

    apk = ROOT / "builds/android/Warkey.apk"
    fresh = max(p.stat().st_mtime for p in GAME.rglob("*.gd") if "tests" not in p.parts)
    if apk.exists() and apk.stat().st_mtime < fresh:
        print("APK старее кода: соберите его заново через sign_android.ps1. Выпуск будет без Android")
    elif apk.exists():
        shutil.copyfile(apk, out / (base + "android.apk"))
    else:
        print("APK нет, выпуск будет без Android")

    with zipfile.ZipFile(out / (base + "server.zip"), "w", zipfile.ZIP_DEFLATED) as z:
        for p in tree(ROOT / "server"):
            z.write(p, "server/" + p.relative_to(ROOT / "server").as_posix())
        z.writestr("server/LICENSE", mit)
    with tarfile.open(out / (base + "server-linux.tar.gz"), "w:gz") as t:
        for name, data in [*((p.relative_to(ROOT / "server").as_posix(), p.read_bytes()) for p in tree(ROOT / "server")), ("LICENSE", mit)]:
            if name.endswith(".bat"):
                continue
            info = tarfile.TarInfo("server/" + name)
            info.size = len(data)
            info.mode = 0o755 if name.endswith(".sh") else 0o644
            t.addfile(info, io.BytesIO(data))
    installers(out, base, version)
    with zipfile.ZipFile(out / (base + "source.zip"), "w", zipfile.ZIP_DEFLATED) as z:
        for folder in (GAME, ROOT / "server", ROOT / "servers", ROOT / "docs", ROOT / "installer"):
            for p in tree(folder):
                z.write(p, p.relative_to(ROOT).as_posix())
        for name in ("README.md", "LICENSE", "make_release.py", "tools/bake_models.py", "ci/build.sh", "sign_android.ps1"):
            z.write(ROOT / name, name)

    files = sorted(p for p in out.iterdir() if p.name.startswith(base))
    sums = [f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.name}" for p in files]
    (out / "SHA256.txt").write_text("\n".join(sums) + "\n", encoding="utf-8")
    for p in files:
        print(f"{p.stat().st_size / 1e6:7.1f} МБ  {p.name}")


if __name__ == "__main__":
    main()
