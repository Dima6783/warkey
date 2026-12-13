#!/usr/bin/env bash
# Ставит сервер из архива на эту машину, проверяет и удаляет. Только для одноразовых машин CI: нужны sudo и systemd.
set -euxo pipefail
T="$(mktemp -d)"
tar xzf "$1" -C "$T"
ask() { # отвечает ли сервер на этом порту и как его зовут
	python3 - "$1" "$2" <<'PY'
import json, socket, struct, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), 5)
d = b'{"op":"list"}'
s.sendall(struct.pack("<IB", len(d), ord("J")) + d)
n = struct.unpack("<IB", s.recv(5))[0]
a = json.loads(s.recv(n))
print(a)
assert a["name"] == sys.argv[2], a
PY
}
sudo bash "$T/server/install.sh" --yes
ask 7777 WARKEY
warkey-server status
# настройка с ответами: имя, порт, комнаты, адреса, домашняя сеть, карты, пароль
printf 'Тест сервер\n80\n7790\n20\n5\nнет\nда\nproverka\n' | sudo warkey-server config
ask 7790 "Тест сервер"
[ "$(sudo stat -c '%U:%G %a' /etc/warkey/server.json)" = "root:warkey 640" ]
sudo grep -q '"max_rooms": 20' /etc/warkey/server.json
sudo grep -q '"upload_password": "proverka"' /etc/warkey/server.json
# обновление не трогает настройки
sudo bash "$T/server/install.sh" --yes
ask 7790 "Тест сервер"
sudo warkey-server stop
if warkey-server status; then exit 1; fi
sudo warkey-server start
ask 7790 "Тест сервер"
sudo warkey-server remove
if systemctl is-active warkey; then exit 1; fi
sudo test -f /etc/warkey/server.json
echo "Установка сервера проверена"
