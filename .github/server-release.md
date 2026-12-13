Сервер WARKEY 1.5 для игры 1.5. Нужен Python 3.9 или новее, сторонних библиотек нет.

**Обновляйте сервер вместе с игрой.** Игра 1.5 не заходит на сервер 1.4, а игра 1.4 на сервер 1.5: карты с домами изменили протокол.

## Установка на Linux

Нужен дистрибутив с systemd: Debian, Ubuntu, Fedora и другие.

```bash
tar xzf Warkey-1.5-server-linux.tar.gz
cd server
sudo bash install.sh
```

Скрипт спросит имя, порт, число комнат и пароль для загрузки карт, включит автозапуск и предложит открыть порт в брандмауэре. Потом:

- `warkey-server status`: работает ли сервер и по какому адресу
- `sudo warkey-server config`: изменить настройки
- `warkey-server log`: журнал
- `sudo warkey-server restart`, `stop`, `start`, `remove`

Чтобы обновить сервер, распакуйте новый архив и снова запустите `install.sh`. Настройки и карты сохраняются.

Если сервер уже стоит вручную в `/opt/warkey`, перенесите свои настройки: запустите `sudo warkey-server config` после установки. Карты остаются в `/var/lib/warkey`.

## Windows

Распакуйте `Warkey-1.5-server.zip` и запустите `start.bat`.

---

WARKEY server 1.5 for game version 1.5. On Linux with systemd run `sudo bash install.sh`: it asks for the name, port, room limit and map upload password, then starts the service. Manage it with `warkey-server`. On Windows run `start.bat`. Update the game and the server together: older game versions need server 1.4.
