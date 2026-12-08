# WWAN FCC unlock: ThinkPad T14 Gen 4, Intel XMM7560 (8086:7560)

Fibocom L860R+ / Intel XMM7560 (`8086:7560`, драйвер `iosm`), Slackware с
SysV init, без systemd.

**ModemManager не патчится, ядро не патчится, systemd не используется.**
Фикс — это shell-dispatcher плюс SysV hook, который запускает его до
NetworkManager.

## Проблема

ModemManager запускает FCC-dispatcher только после того, как MBIM
`Radio State (ON)` вернул `Busy`, и убивает dispatcher через 5 секунд.
На этой платформе модем не успевает ответить на `at+gtfcclockgen` за
внутренний таймаут 2 секунды, dispatcher получает пустой ответ, и модем
остаётся `disabled`. В логах это выглядит как `Busy` / `Invalid transition`
и пустой challenge.

## Решение

Тот же dispatcher запускается из `/etc/rc.d/rc.wwanfcc` **до** старта
NetworkManager/ModemManager, когда модем ещё никто не трогал. Используется
таймаут 6 секунд и до трёх попыток. После этого NetworkManager стартует,
ModemManager видит уже разблокированный модем с включённым радио и не
получает `Busy`.

Dispatcher остаётся установленным как запасной вариант для resume и
сброса модема, но на холодной загрузке до него дело не доходит.

## Файлы

- `fcc-unlock.d/8086:7560` — patched dispatcher: Lenovo-последовательность
  `at+gtfcclockgen` → `at+gtfcclockver` → `at+gtfcclockmodeunlock` →
  `at+cfun=1` → `at+gtfcclockstate`, плюс настраиваемый `FCC_AT_TIMEOUT`;
- `rc.wwanfcc` — boot-hook: ждёт wwan-порты, разблокирует rfkill, запускает
  dispatcher;
- `install-boot-unlock.sh` — устанавливает dispatcher, hook и строку в
  `/etc/rc.d/rc.M`;
- `uninstall-boot-unlock.sh` — убирает hook и восстанавливает `rc.M`;
- `restore-fcc.sh` — возвращает dispatcher из `.orig`-бэкапа;
- `check-wwan-fix.sh` — проверка после обновлений.

## Установка

Команды выполняются из каталога с этими файлами.

```sh
sudo sh install-boot-unlock.sh
```

Установщик идемпотентен. Он:

1. сохраняет текущий dispatcher в
   `/etc/ModemManager/fcc-unlock.d/8086:7560.orig`, если бэкапа ещё нет;
2. ставит `fcc-unlock.d/8086:7560` в
   `/etc/ModemManager/fcc-unlock.d/8086:7560` (0755, root:root);
3. ставит `rc.wwanfcc` в `/etc/rc.d/rc.wwanfcc`;
4. добавляет вызов hook в `/etc/rc.d/rc.M` перед
   `# Start wicd or networkmanager:`;
5. сохраняет исходный `rc.M` как `/etc/rc.d/rc.M.orig-wwanfcc`.

Если `rc.M` уже содержит hook, файл не трогается. Если в новом `rc.M` не
находится ожидаемый якорь, установщик восстанавливает бэкап и завершается
с ошибкой, а не оставляет частично пропатченный файл.

После установки перезагрузиться и проверить:

```sh
sh check-wwan-fix.sh
mmcli -L
mmcli -m 0
```

Успешная загрузка выглядит так:

```text
wwan-fcc: unlock attempt 1 ...
fcc-unlock-fibocom: FCC unlock: SUCCESS (Lenovo method, hash ...)
fcc-unlock-fibocom:   cfun=1 reply: OK
fcc-unlock-fibocom:   FCC lock state: 1
wwan-fcc: FCC unlock succeeded
```

## Штатная проверка

```sh
sh check-wwan-fix.sh
```

Скрипт проверяет:

- модем `8086:7560` и привязку к `iosm`;
- наличие AT-порта;
- dispatcher: наличие, права, `at+cfun=1`, `FCC_AT_TIMEOUT`, sha256;
- `rc.wwanfcc`, hook в `rc.M`, синтаксис `rc.M`;
- rfkill wwan;
- состояние модема в ModemManager;
- последнюю строку `wwan-fcc: FCC unlock succeeded` в логах.

Если всё в порядке:

```text
RESULT: all required checks passed
```

Предупреждение про лог при запуске без root нормально: `/var/log/messages`
читается только root.

## Что делать после обновлений

### После любого `slackpkg upgrade-all`

```sh
sudo sh install-boot-unlock.sh
sh check-wwan-fix.sh
```

Если проверка прошла — можно перезагружаться.

### Обновился пакет `ModemManager`

Пакет владеет каталогом `/etc/ModemManager/fcc-unlock.d/`, но не файлом
`8086:7560`. Обычно dispatcher не перезаписывается, но проверить надо:

```sh
sh check-wwan-fix.sh
```

Если хеш не совпадает или пропал `at+cfun=1`:

```sh
sudo sh install-boot-unlock.sh
```

### Обновился `sysvinit-scripts` или изменился `rc.M`

Пакет `sysvinit-scripts` ставит `etc/rc.d/rc.M.new`, а не `rc.M`, поэтому
hook обычно выживает. Он пропадёт, если вручную скопировать `rc.M.new`
поверх `rc.M` или заменить `rc.M`. В этом случае:

```sh
sudo sh install-boot-unlock.sh
```

`check-wwan-fix.sh` предупреждает, если рядом лежит `rc.M.new`.

### Обновилось ядро

Фикс находится в userspace, в ядро и `iosm` ничего не добавлялось.
Перезагрузиться и проверить:

```sh
sh check-wwan-fix.sh
```

`rc.wwanfcc` находит AT/MBIM-порты через `/sys/class/wwan/*/type`, поэтому
переименование портов его не ломает.

Если после обновления ядра модем `8086:7560` не найден, нет AT-порта или
`iosm` не привязан к устройству — это проблема драйвера, а не unlock-скрипта.
`check-wwan-fix.sh` покажет, какой пункт сломался.

### Обновился upstream `wwan-unlock`

Если запускать его `install.sh`, он может положить stock dispatcher без
`at+cfun=1` поверх patched. Тогда:

```sh
sh check-wwan-fix.sh
sudo sh install-boot-unlock.sh
```

### Универсальный порядок

```sh
sudo sh install-boot-unlock.sh
sh check-wwan-fix.sh
sudo reboot
```

## Откат

Убрать hook и вернуть `rc.M`:

```sh
sudo sh uninstall-boot-unlock.sh
```

Вернуть stock dispatcher:

```sh
sudo sh restore-fcc.sh
```

Важно: boot-hook рассчитан на dispatcher с `at+cfun=1`. Откатывать надо
оба компонента: сначала `uninstall-boot-unlock.sh`, затем `restore-fcc.sh`.

## Диагностика

```sh
grep -h 'wwan-fcc' /var/log/messages | tail
grep -h 'fcc-unlock-fibocom' /var/log/messages | tail
grep -hE 'ModemManager|Busy|Invalid transition' /var/log/messages | tail

mmcli -L
mmcli -m 0
ip addr show wwan0
rfkill list
```

Если после resume/reset модем снова `disabled`, можно вручную запустить тот
же hook без перезагрузки:

```sh
sudo /etc/rc.d/rc.wwanfcc start
```

## Контрольные суммы

Patched dispatcher (`fcc-unlock.d/8086:7560`):

```text
b2f69648c5a509480cbdc7680176813ec19f61c6d77e2f45932900594b99da82
```

Stock dispatcher (`.orig`):

```text
3f4e34c320a21244a408de2faacacde3ba3ed649bb9dfe7e1750769de9005eab
```
