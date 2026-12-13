#!/usr/bin/env bash
# Ставит и настраивает сервер WARKEY на Linux с systemd.
#   sudo bash install.sh          установить или обновить
#   sudo bash install.sh --yes    то же без вопросов
# После установки: warkey-server status | config | log | start | stop | restart | remove
set -euo pipefail

APP=/opt/warkey
CONF=/etc/warkey/server.json
MAPS=/var/lib/warkey
UNIT=/etc/systemd/system/warkey.service
TOOL=/usr/local/bin/warkey-server
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
YES=0

die() { echo "Ошибка: $*" >&2; exit 1; }
need_root() { [ "$(id -u)" = 0 ] || die "нужны права администратора: добавьте sudo в начало команды"; }

ask() { # ask <вопрос> <ответ по умолчанию>
	local a=""
	if [ "$YES" = 0 ]; then read -r -p "$1 [$2]: " a || true; fi
	echo "${a:-$2}"
}
yes_no() { # yes_no <вопрос> <да|нет>
	local a
	a="$(ask "$1, да или нет" "$2")"
	case "$a" in [дДyYeE] | да | Да | ДА | [yY]es | YES | [eE]vet) return 0 ;; *) return 1 ;; esac
}
number() { # number <вопрос> <по умолчанию> <от> <до>
	local a
	while true; do
		a="$(ask "$1" "$2")"
		if [[ "$a" =~ ^[0-9]{1,6}$ ]] && [ "$a" -ge "$3" ] && [ "$a" -le "$4" ]; then echo "$((10#$a))"; return; fi
		[ "$YES" = 0 ] || die "не подходит: $1 = $a"
		echo "Нужно число от $3 до $4" >&2
	done
}
get() { # текущая настройка
	python3 - "$CONF" "$1" "$2" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
v = (json.loads(p.read_text(encoding="utf-8-sig")) if p.exists() else {}).get(sys.argv[2], sys.argv[3])
print({True: "да", False: "нет"}.get(v, v) if isinstance(v, bool) else v)
PY
}

configure() {
	local name port rooms ip home upload pass old
	echo "Настройка сервера. Enter оставляет значение в скобках."
	name="$(ask "Имя сервера" "$(get name WARKEY)")"
	port="$(number "Порт TCP" "$(get port 7777)" 1024 65535)"
	rooms="$(number "Сколько комнат одновременно" "$(get max_rooms 100)" 1 1000)"
	ip="$(number "Сколько игроков с одного адреса" "$(get max_per_ip 12)" 1 100)"
	home=false; yes_no "Показывать сервер сам в домашней сети (для сервера в интернете: нет)" "$(get discovery нет)" && home=true
	upload=false; yes_no "Игроки могут загружать карты" "$(get allow_upload да)" && upload=true
	old="$(get upload_password "")"; pass="$old"
	if [ "$upload" = true ] && [ "$YES" = 0 ]; then
		read -r -s -p "Пароль для загрузки карт (Enter: $([ -n "$old" ] && echo "оставить прежний, минус: убрать" || echo "без пароля")): " pass || true; echo
		case "$pass" in "") pass="$old" ;; -) pass="" ;; esac
	fi
	mkdir -p "$(dirname "$CONF")"
	WK_PASS="$pass" python3 - "$CONF" "$name" "$port" "$rooms" "$ip" "$home" "$upload" "$MAPS" <<'PY'
import json, os, pathlib, sys
path, name, port, rooms, ip, home, upload, maps = sys.argv[1:]
p = pathlib.Path(path)
c = json.loads(p.read_text(encoding="utf-8-sig")) if p.exists() else {}
c.update(name=name, port=int(port), max_rooms=int(rooms), max_per_ip=int(ip), discovery=home == "true",
         allow_upload=upload == "true", upload_password=os.environ["WK_PASS"], maps_dir=maps)
p.write_text(json.dumps(c, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY
	chown root:warkey "$CONF"; chmod 640 "$CONF" # в файле может быть пароль
	firewall "$port" "$home"
}

firewall() {
	local rules=("$1/tcp") r
	[ "$2" = true ] && rules+=("7778/udp")
	if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -q "^Status: active"; then
		yes_no "Открыть порт $1 в ufw" да && for r in "${rules[@]}"; do ufw allow "$r" >/dev/null; done
	elif command -v firewall-cmd >/dev/null && firewall-cmd --state >/dev/null 2>&1; then
		yes_no "Открыть порт $1 в firewalld" да && for r in "${rules[@]}"; do firewall-cmd -q --permanent --add-port="$r"; done && firewall-cmd -q --reload
	fi
	return 0
}

status() {
	local port; port="$(get_port)"
	if systemctl is-active -q warkey; then echo "Сервер работает: $(python3 "$APP/server.py" --version)"; else echo "Сервер остановлен. Журнал: warkey-server log"; fi
	for a in $(hostname -I 2>/dev/null); do case "$a" in *:*) ;; *) echo "Адрес: $a${port:+:$port}" ;; esac; done
	echo "Настройки: $CONF, карты: $MAPS"
	systemctl is-active -q warkey
}
get_port() { [ -r "$CONF" ] && get port 7777 || true; }

start() {
	systemctl restart warkey
	sleep 2
	systemctl is-active -q warkey || { journalctl -u warkey -n 15 --no-pager; die "сервер не запустился, причина выше"; }
}

install_all() {
	need_root
	command -v systemctl >/dev/null || die "нужен Linux с systemd. Без него запускайте python3 server.py"
	command -v python3 >/dev/null || die "нет Python. Debian и Ubuntu: apt install python3. Fedora: dnf install python3"
	python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' || die "нужен Python 3.9 или новее, здесь $(python3 -V)"
	[ -f "$HERE/server.py" ] || die "рядом с install.sh нет server.py"
	id warkey >/dev/null 2>&1 || useradd --system --user-group --home-dir "$MAPS" --no-create-home --shell /usr/sbin/nologin warkey
	mkdir -p "$APP"
	for f in server.py install.sh README.md LICENSE; do if [ -f "$HERE/$f" ]; then install -m 644 "$HERE/$f" "$APP/$f"; fi; done
	printf '#!/bin/sh\nexec bash %s/install.sh "$@"\n' "$APP" > "$TOOL"; chmod 755 "$TOOL"
	install -m 644 "$HERE/warkey.service" "$UNIT"
	if [ -f "$CONF" ]; then echo "Настройки уже есть, оставляю их. Изменить: sudo warkey-server config"; else configure; fi
	systemctl daemon-reload
	systemctl enable -q warkey
	start
	status
	echo "Готово. Управление: warkey-server status | config | log | restart | stop | remove"
}

case "${1:-install}" in
	install) install_all ;;
	--yes | -y) YES=1; install_all ;;
	config) need_root; configure; start; status ;;
	status) status ;;
	log) exec journalctl -u warkey -f -n 50 ;;
	start | restart) need_root; start; status ;;
	stop) need_root; systemctl stop warkey; echo "Сервер остановлен" ;;
	remove)
		need_root
		systemctl disable -q --now warkey 2>/dev/null || true
		rm -f "$UNIT" "$TOOL" "$APP/server.py" "$APP/install.sh" "$APP/README.md" "$APP/LICENSE"
		rm -rf "$APP/__pycache__"; rmdir "$APP" 2>/dev/null || true
		systemctl daemon-reload
		echo "Сервер удалён. Настройки ($CONF) и карты ($MAPS) оставлены, удалите их сами, если не нужны"
		;;
	*) die "неизвестная команда $1. Есть: status, config, log, start, stop, restart, remove" ;;
esac
