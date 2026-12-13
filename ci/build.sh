#!/usr/bin/env bash
# Проверяет игру и собирает её для Linux и Windows. Работает в GitHub Actions, GitLab CI и на любом Linux x86_64.
# Нужны: curl, unzip, python3, fontconfig. Для установщиков: nsis и dpkg-deb, без них выйдут только архивы.
# Запуск из корня проекта: bash ci/build.sh [версия]
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:-1.5}"
GODOT_VERSION="4.8-stable"
CACHE="$PWD/.godot-ci"
URL="https://github.com/godotengine/godot/releases/download/$GODOT_VERSION"
ENGINE="Godot_v${GODOT_VERSION}_linux.x86_64"
TEMPLATES="Godot_v${GODOT_VERSION}_export_templates.tpz"
export GODOT="$CACHE/$ENGINE"
# сборка не трогает настройки пользователя
export XDG_DATA_HOME="$CACHE/data" XDG_CONFIG_HOME="$CACHE/config"
TARGET="$XDG_DATA_HOME/godot/export_templates/${GODOT_VERSION/-/.}"

BAD='SCRIPT ERROR|Parse Error|Failed to load script'

mkdir -p "$CACHE" "$TARGET"
if [ ! -x "$GODOT" ] || [ ! -f "$TARGET/linux_release.x86_64" ]; then
	echo "== Скачиваю Godot $GODOT_VERSION"
	for f in SHA512-SUMS.txt "$ENGINE.zip" "$TEMPLATES"; do curl -fsSL --retry 3 -o "$CACHE/$f" "$URL/$f"; done
	(cd "$CACHE" && grep -F -e "  $ENGINE.zip" -e "  $TEMPLATES" SHA512-SUMS.txt | sha512sum -c -)
	unzip -oq "$CACHE/$ENGINE.zip" -d "$CACHE"
	unzip -ojq "$CACHE/$TEMPLATES" 'templates/version.txt' 'templates/linux_release.x86_64' 'templates/windows_release_x86_64*.exe' -d "$TARGET"
	chmod +x "$GODOT"
	rm -f "$CACHE"/*.zip "$CACHE"/*.tpz
fi

echo "== Проверки"
(cd server && python3 -B -m unittest test_server)
(cd servers && python3 -B -m unittest test_catalog)
"$GODOT" --headless --path warkey --import
"$GODOT" --headless --path warkey --script res://tests/people.gd
"$GODOT" --headless --path warkey --script res://tests/voice.gd
"$GODOT" --headless --path warkey --script res://tests/room.gd
"$GODOT" --headless --path warkey --script res://tests/house.gd
timeout 600 "$GODOT" --headless --path warkey --script res://tests/sim.gd 2>&1 | tee "$CACHE/sim.log"
if grep -qE "$BAD" "$CACHE/sim.log"; then echo "Проверка матчей не прошла"; exit 1; fi

echo "== Сборка"
mkdir -p builds/linux builds/windows
"$GODOT" --headless --path warkey --export-release Linux
"$GODOT" --headless --path warkey --export-release Windows
test -s builds/linux/Warkey.x86_64
test -s builds/windows/Warkey.exe

echo "== Пробный запуск Linux-версии"
chmod +x builds/linux/Warkey.x86_64
timeout 120 builds/linux/Warkey.x86_64 --headless --quit-after 300 2>&1 | tee "$CACHE/run.log"
if grep -qE "$BAD" "$CACHE/run.log"; then echo "Игра запустилась с ошибками"; exit 1; fi

python3 -B make_release.py "$VERSION"
