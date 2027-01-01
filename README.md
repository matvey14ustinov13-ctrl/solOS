# solOS

Учебная операционная система для **x86_64**, собираемая из двух самостоятельных
проектов:

- [`kernel`](https://github.com/matvey14ustinov13-ctrl/kernel) — ядро
  (Rust + C + NASM, Legacy BIOS → Long Mode), встроенный init (аналог systemd)
  и кооперативный планировщик потоков;
- [`shlang`](https://github.com/matvey14ustinov13-ctrl/shlang) — язык shell-скриптов
  на Rust (`core` + `alloc`), используемый как интерактивный shell ОС.

Репозиторий `solOS` — отдельный проект-компоновка: ядро и язык подключаются как
git-сабмодули, а единые скрипты собирают загрузочный образ ОС и запускают его в QEMU.

Версия: **solOS 0.1.0** (ядро v0.4 + shlang 0.1).

```
Simple kernel on Rust + C + asm
================================
Welcome!
Mode: long mode (amd64)
VGA buffer address: 0x00000000000B8000
[init] service manager started
[init] started 'heartbeat' (thread 1)
[init] started 'counter' (thread 2)
[init] started 'crasher' (thread 3)
shlang shell ready. Type 'help' or 'run hello.cmd'.

/home/user> ls
hello.cmd
/home/user> run hello.cmd
Hello, World!
Hello from script
/home/user>
```

## Что уже есть в solOS 0.1

- Загрузка через Legacy BIOS (собственный boot sector, INT 13h CHS)
- 64-битный Long Mode, VGA 80×25, PS/2 клавиатура (опрос)
- Встроенный init: сервисы `heartbeat`, `counter`, `crasher` с политиками
  перезапуска `no` / `on-failure` / `always` и лимитом перезапусков
- Кооперативный планировщик потоков ядра
- Shell на языке **shlang**:
  - файлы в ramfs: `ls`/`dir`, `cd`, `mkdir`, `touch`, `write`, `cat`, `del`/`rm`, `run FILE.cmd`
  - переменные `let`, `print`/`echo` с интерполяцией `("NAME")`
  - условия `if A == B do CMD`, `if exists FILE do CMD`
  - цепочки `;`, `&&`, `||`, конвейер `| grep`, задержка `Nsec:`
  - права `root CMD`, команды `svc list/start/stop/restart`, `sysinf`, `version`, `clear`, `reboot`, `help`
- Bump-аллокатор `alloc` (куча 224 КБ)
- Демо-файлы при старте: `/sys/version` и `/home/user/hello.cmd`
- Единая сборка:
  - `build/solOS.img` — raw-образ диска (1 МБ);
  - `build/solOS.iso` — загрузочный ISO (El Torito, floppy-эмуляция, ~2 МБ);
    гибридный: также загружается с USB в Legacy BIOS (MBR + ядро в конце образа);
  - запуск обоих образов в QEMU

## Быстрый старт

Клонирование со всеми сабмодулями (включая вложенный `kernel/shlang`):

```bash
git clone --recursive https://github.com/matvey14ustinov13-ctrl/solOS.git
cd solOS
```

Если репозиторий уже склонирован без `--recursive`:

```bash
git submodule update --init --recursive
```

### Сборка

Windows (PowerShell):

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

Linux / macOS:

```bash
bash build.sh
```

Результат: `build/solOS.img`, `build/solOS.iso` и `build/build-info.txt`.
Полная очистка: `build.ps1 -Clean` или `bash build.sh --clean`.

ISO собирается через `xorriso` (на Windows скрипт использует WSL, если
`xorriso` не установлен в самом Windows), а затем патчится в гибридный образ
(MBR + ядро после ISO-ФС; в WSL нужен `python3`). Если `xorriso` недоступен,
сборка продолжается без ISO с предупреждением.

### Запуск в QEMU

Raw-образ:

```powershell
powershell -ExecutionPolicy Bypass -File run.ps1
```

```bash
bash run.sh
```

ISO-образ (как CD-ROM):

```powershell
powershell -ExecutionPolicy Bypass -File run.ps1 -Iso
```

```bash
bash run.sh --iso
# или напрямую:
qemu-system-x86_64 -cdrom build/solOS.iso -boot d
```

Отладка (маркеры через порт `0xE9` пишутся в `debug.log`):

```bash
qemu-system-x86_64 -drive format=raw,file=build/solOS.img -debugcon file:debug.log
qemu-system-x86_64 -cdrom build/solOS.iso -boot d -debugcon file:debug.log
# или
bash run.sh -debugcon file:debug.log
```

Выход из QEMU: `Ctrl+Alt+2` → `quit` (или закройте окно).

## Требования к сборке

- **NASM** 2.15+
- **Clang / LLVM** (`clang`, `ld.lld`) 12+
- **Rust** (`rustc`, edition 2021) с таргетом `x86_64-unknown-none`
  (нужны `libcore`, `liballoc`, `libcompiler_builtins` из sysroot)
- **Git** (для сабмодулей)
- **QEMU** 6.0+ (для запуска)
- **xorriso** (для сборки ISO; на Windows допускается `xorriso` внутри WSL)
- **python3** (для гибридной патча ISO в WSL/Linux)

Для запуска: x86_64 с Long Mode, минимум 16 МБ RAM. ISO загружается через
Legacy BIOS (El Torito floppy-эмуляция) или с USB как гибридный образ;
raw-образ — через Legacy BIOS с диска/USB. **UEFI пока не поддерживается**:
на UEFI-системе нужно включить CSM/Legacy Boot, иначе USB/ISO не появится
в UEFI boot menu.

## Структура репозитория

```
solOS/
  kernel/        — git-сабмодуль: ядро, init, загрузчик, сборка os.img
  shlang/        — git-сабмодуль: язык shell-скриптов (core + alloc)
  build.ps1      — сборка образа ОС под Windows
  build.sh       — сборка образа ОС под Linux/macOS
  run.ps1        — запуск QEMU под Windows (raw или `-Iso`)
  run.sh         — запуск QEMU под Linux/macOS (raw или `--iso`)
  tools/
    make_iso.sh  — сборка загрузочного ISO через xorriso
  VERSION        — версия ОС
  ROADMAP.md     — план развития
  LICENSE        — GPLv3 (ядро), shlang распространяется под MIT
  build/         — результаты сборки (не коммитятся):
                   solOS.img, solOS.iso, build-info.txt
```

Сабмодуль `kernel` сам содержит сабмодуль `shlang` (по пути `kernel/shlang`) —
именно он используется при сборке ядра; верхнеуровневый `shlang/` фиксирует
версию языка в составе ОС и удобен для запуска desktop CLI и тестов:

```bash
cd shlang
cargo test
```

## Команды shell (кратко)

| Команда | Описание |
|---|---|
| `ls` / `dir [PATH]` | список файлов (каталоги с `/`) |
| `cd [PATH]` | перейти в каталог (`cd ..`, `cd /`, `cd /sys`) |
| `mkdir PATH`, `touch PATH` | создать каталог / пустой файл |
| `write PATH "TEXT"`, `cat [PATH]` | записать / прочитать файл |
| `del PATH` / `rm PATH` | удалить файл или пустой каталог |
| `run FILE.cmd` | выполнить скрипт `.cmd` |
| `let NAME = "VALUE"` | задать переменную |
| `print "Hello, ("NAME")"` | печать с интерполяцией |
| `if A == B do CMD`, `if exists FILE do CMD` | условия |
| `a ; b`, `a && b`, `a \|\| b` | цепочки команд |
| `a \| grep TEXT` | конвейер |
| `a 2sec: b` | пауза между командами |
| `root CMD` | выполнить одну команду с правами root |
| `svc list`, `svc start\|stop\|restart NAME` | управление сервисами init |
| `sysinf` / `stats`, `version`, `clear`, `reboot`, `help` | системные команды |

Стартовый каталог — `/home/user`; запись разрешена в `/home/user`, для остального
нужен `root`. Файловая система shlang — ramfs в памяти (не сохраняется между
перезагрузками).

## Ограничения текущей версии

- Только Legacy BIOS (raw-диск/USB и ISO El Torito), без UEFI и без установщика на диск
- Нет прерываний: клавиатура опрашивается, потоки переключаются кооперативно
- Init и shell встроены в ядро: нет ring 3, ELF и системных вызовов
- Файловая система только в памяти (нет дискового драйвера и постоянной ФС)
- Клавиатура PS/2 вводит ASCII (US scancode set 1); кириллица доступна в `.cmd`
  и desktop CLI shlang, но не вводится с клавиатуры в VGA-shell
- Встроенный `help` на ASCII-английском (шрифт VGA — CP437)
- Ядро и куча работают в первых ~1.6 МБ памяти

## Лицензия

Проект распространяется под **GNU GPL v3.0** (см. [LICENSE](LICENSE)):
ядро `kernel` — GPLv3, язык `shlang` — MIT (совместим с GPLv3 при компоновке).
