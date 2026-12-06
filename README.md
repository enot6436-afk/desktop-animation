<div align="center">

# Desktop Animation

Живой компаньон на рабочем столе: светящийся сигил в углу экрана, который
раскрывается веером быстрых действий. Нарисован целиком на QML, красится
палитрой Ryoku с обоев, не запускает модель без спроса и не трогает чужие
конфиги без подтверждения.

[![Лицензия: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Quickshell](https://img.shields.io/badge/Quickshell-QML-blue.svg)](https://quickshell.org)
[![Wayland](https://img.shields.io/badge/Wayland-Hyprland-blue.svg)](https://hyprland.org)

<table>
  <tr>
    <td align="center"><img src="docs/preview.png" width="320" alt="Сигил в покое"><br><sub>В покое</sub></td>
    <td align="center"><img src="docs/preview-fan.png" width="320" alt="Сигил с веером действий"><br><sub>Веер действий</sub></td>
  </tr>
</table>

</div>

Проект самостоятельный: это отдельный конфиг Quickshell, а не плагин Ryoku.
Его можно склонировать в любую папку и запустить на любой машине с Ryoku,
Hyprland и Quickshell.

## Что уже есть

- **Фигура.** Астролябия с плазменным ядром, двумя спиральными рукавами,
  орбитами с кометами, пылью и тихим импульсом раз в несколько секунд.
  Наведение «будит» её: кольца ярче, вращение быстрее. Во время
  ответа модели ядро пульсирует сильнее. Фигура живёт на слое `bottom` — над обоями,
  но под окнами, и кликается только там, где нарисована.
- **Веер действий.** Клик по фигуре раскрывает кнопки: язык (`RU`/`EN`),
  мониторы, система и чат. Кнопки без подписей; их число и углы подстраиваются
  под машину. С монитором один «Мониторы» не показывается, с одной раскладкой
  нет кружка языка.
- **Система.** Процессор с температурой, память, нагрузка, подкачка,
  видеокарта (VRAM, загрузка, температура), диски, раскладки, ядро, сессия,
  версия Ryoku. Только чтение: `/proc`, `/sys`, `hyprctl`, `ryoku-hub`.
- **Мониторы.** Список выходов и включение/выключение через `ryoku-hub`.
  Перед изменением показывается точная команда; конфиги бэкапятся.
- **Язык.** Кружок с текущим кодом в веере переключает раскладку сразу:
  это состояние сессии, как Alt+Shift, файлы не меняются.
- **Локальный чат.** Отдельная кнопка «Спросить» — единственное место, где
  запускается Ollama. Модель живёт в памяти не дольше 30 секунд и явно
  выгружается после ответа.
- **Универсальность.** Любое число мониторов (1, 2, 3, 4+), любые имена
  выходов, любые размеры экранов. Никаких зашитых `DP-1`, `1920x1080` или
  `/home/пользователь`. Пути — из `XDG_*`, каталог проекта — из расположения
  самого проекта.

## Как выглядит

Центр — плазменное ядро с горячей точкой и медленно облетающим бликом.
Вокруг — наклонный диск: тонкий обод с делениями, три дуги с кометами, две
спиральные руки из светящихся бусинок, пыль на независимых орбитах. Раз в
девять секунд от ядра уходит тихая волна до самого обода.

Состояния:

| Состояние | Что меняется |
| --- | --- |
| Покой | один оборот за ~34 с, дыхание ~4.2 с, 24 fps |
| Наведение / веер | кольца ярче, вращение до ~18 с на оборот, 30 fps |
| Ответ модели | ядро пульсирует сильнее, спирали быстрее |
| Нажатие | фигура слегка сжимается |
| Раскрытие веера | от центра уходит световая волна, кнопки выезжают по дуге |

## Управление

- **Клик по фигуре** — открыть или закрыть веер.
- **Кружок `RU`/`EN`** — следующий язык. Веер остаётся открытым, код меняется
  на месте.
- **Монитор / система / чат** — открыть панель на том экране, где нажали.
- **Клик мимо панели** — закрыть её. **Esc** тоже закрывает.
- **Чат** — `Enter` отправляет, `Shift+Enter` — новая строка, `Esc` — закрыть.

## Установка

Нужны:

- Ryoku с Hyprland (палитра, `ryoku-hub`, `hyprctl`);
- Quickshell, команда `qs`;
- Python 3 (только стандартная библиотека);
- Ollama — только для кнопки «Спросить».

```bash
git clone https://github.com/enot6436-afk/desktop-animation ~/Desktop_animation
cd ~/Desktop_animation
./start.sh
```

`start.sh` находит свой каталог через `readlink -f`, поэтому запускать можно
откуда угодно и через симлинк. Конфиги берутся из `XDG_CONFIG_HOME`,
`XDG_CACHE_HOME` и `XDG_RUNTIME_DIR`, а не из жёстко прописанного домашнего
каталога.

Если Ryoku нет, фигура останется скрытой и в лог уйдёт предупреждение: проект
не придумывает цвета, а берёт палитру у Ryoku. Quickshell при этом запустится.

### Автозапуск

Пока вручную. Готовый юнит и хоткей — в [плане](docs/ROADMAP.md). Быстрый
вариант для себя:

```ini
# ~/.config/systemd/user/desktop-animation.service
[Unit]
Description=Desktop Animation companion
PartOf=graphical-session.target
After=graphical-session.target

[Service]
WorkingDirectory=%h/Desktop_animation
ExecStart=%h/Desktop_animation/start.sh
Restart=on-failure

[Install]
WantedBy=graphical-session.target
```

```bash
systemctl --user daemon-reload
systemctl --user enable --now desktop-animation.service
```

## Мозг

Ответы даёт локальная модель через Ollama. Никакого интернета, кроме
`127.0.0.1:11434`, и никаких инструментов: это честный чат.

```bash
ollama pull qwen3:4b-instruct-2507-q4_K_M   # ~2.5 ГБ, один раз
```

Пока модель не скачана, панель пишет команду и не выдумывает ответ. Модель
простаивает не больше 30 секунд, затем брокер выгружает её (`keep_alive: 0`),
чтобы VRAM оставалась свободной. Ответ ограничен 512 токенами, контекст —
8192. На 16 ГБ VRAM модель 4B занимает около 4–5 ГБ во время ответа; первый
ответ после простоя — несколько секунд.

Проверить, что модель не висит в памяти:

```bash
ollama ps
```

Настройки через окружение:

| Переменная | По умолчанию | Что делает |
| --- | --- | --- |
| `DESKTOP_ANIMATION_MODEL` | `qwen3:4b-instruct-2507-q4_K_M` | модель Ollama |
| `DESKTOP_ANIMATION_KEEP_ALIVE` | `30s` | сколько держать после ответа |
| `DESKTOP_ANIMATION_UNLOAD_AFTER` | `30` | через сколько секунд выгрузить |
| `DESKTOP_ANIMATION_NUM_CTX` | `8192` | контекст |
| `DESKTOP_ANIMATION_NUM_PREDICT` | `512` | лимит ответа |
| `DESKTOP_ANIMATION_SOCKET` | `$XDG_RUNTIME_DIR/desktop-animation/brain.sock` | сокет брокера |
| `DESKTOP_ANIMATION_SCREEN` | — | монитор для отладочных IPC-команд |

```bash
DESKTOP_ANIMATION_MODEL=qwen3:4b-instruct-2507-q4_K_M ./start.sh
```

Если `ollama pull` замирает на одном проценте (провайдер отдаёт блоб по IPv6),
помогает временный пин IPv4:

```bash
sudo cp -a /etc/hosts /etc/hosts.bak-desktop-animation
printf '172.64.66.1 dd20bb891979d25aebc8bec07b2b3bbc.r2.cloudflarestorage.com\n' | sudo tee -a /etc/hosts
ollama pull qwen3:4b-instruct-2507-q4_K_M
sudo mv /etc/hosts.bak-desktop-animation /etc/hosts
```

Адрес и хост меняются, поэтому перед повтором сверьтесь с
`journalctl -u ollama -n 50`. Это разовая проблема закачки, на работу модели
она не влияет.

## Безопасность действий

| Действие | Меняет файлы | Подтверждение | Бэкап |
| --- | --- | --- | --- |
| Система, мониторы (просмотр) | нет | не нужно | — |
| Переключение языка | нет, состояние сессии | не нужно | — |
| Включить/выключить монитор | да, через `ryoku-hub` | да, с точной командой | да |
| Вопрос модели | нет | не нужно | — |

Мониторы применяются только через `tools/actions.py apply`: он вызывает
`ryoku-hub outputs apply`, а перед этим копирует `monitors-applied.json` и
`monitors.lua` в `*.bak-desktop-animation` и после команды перечитывает
состояние. Главный монитор (выход в `0,0`, иначе первый включённый) из фигуры
выключить нельзя — это ломает раскладку окон; для этого есть Ryoku Hub.
Последний включённый выход тоже не выключается. Если панель открыта на
выключаемом экране, она сначала переезжает на другой.

`sudo` из интерфейса не вызывается нигде.

## Откуда цвета и формы

Порядок тот же, что в Ryoku (`Scheme.qml`):

1. `$XDG_RUNTIME_DIR/ryoku-wall-preview.json` — предпросмотр обоев;
2. `~/.config/ryoku/shell.json` → `themePalette` — выбранная тема;
3. `~/.cache/ryoku/colors.json` — живая палитра обоев, если
   `~/.config/ryoku/theme.json` не выключает `followWallpaper`.

Все файлы под наблюдением: смена обоев или темы перекрашивает фигуру и панели
без перезапуска. Если роли `primary` нет ни в одном источнике, фигура не
рисуется, а в лог уходит предупреждение. Своих цветов проект не придумывает.

Роли: `primary`, `secondary`, `tertiary`, `primaryContainer`,
`onPrimaryContainer`, `surfaceContainer`, `surfaceContainerHigh`,
`surfaceContainerHighest`, `onSurface`, `onSurfaceVariant`, `outline`,
`outlineVariant`, `error`.

Шрифт — `fontFamily`, `fontSize * fontScale` из `shell.json`. Скругления —
`qsbar.barCornerRadius` оттуда же.

## Архитектура коротко

```
start.sh
├── brain/brain.py        Unix-сокет, Ollama, keep_alive, выгрузка
└── qs -p <каталог>       shell.qml
    ├── PaletteStore      палитра + токены (живые файлы)
    ├── LayoutState       hyprctl devices, switchxkblayout
    ├── Variants          по одному FigureWindow на каждый выход
    ├── InputWindow       чат (Overlay)
    ├── InfoWindow        факты и подтверждения (Overlay)
    └── Scrim × N         клик мимо панели закрывает её (Top)
```

Подробно: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Замена фигуры на
свой арт: [docs/ART.md](docs/ART.md). План: [docs/ROADMAP.md](docs/ROADMAP.md).

## Управление и отладка

```bash
qs ipc -p ~/Desktop_animation call desktopAnimation status       # всё состояние
qs ipc -p ~/Desktop_animation call desktopAnimation figuresState  # каждая фигура
qs ipc -p ~/Desktop_animation call desktopAnimation fan          # веер на всех экранах
qs ipc -p ~/Desktop_animation call desktopAnimation input        # открыть/закрыть ввод
qs ipc -p ~/Desktop_animation call desktopAnimation ask "вопрос" # спросить без мыши
qs ipc -p ~/Desktop_animation call desktopAnimation info system  # панель фактов
qs ipc -p ~/Desktop_animation call desktopAnimation layoutInfo   # раскладки
qs ipc -p ~/Desktop_animation call desktopAnimation layoutNext   # следующий язык
qs ipc -p ~/Desktop_animation call desktopAnimation layoutTo 0   # конкретный язык
qs ipc -p ~/Desktop_animation call desktopAnimation close        # закрыть всё
```

`DESKTOP_ANIMATION_SCREEN` не скрывает фигуры: она нужна только отладочным
командам (`ask`, `status`), чтобы выбрать монитор по умолчанию.

## Файлы

```
shell.qml              точка входа, IPC, панели, фигуры по выходам
ui/PaletteStore.qml    палитра и токены, живые обновления
ui/LayoutState.qml     живая раскладка: события Hyprland, переключение
ui/FigureWindow.qml    фигура, веер, язык, fps/пауза, маска кликов
ui/Sigil.qml           вся графика фигуры (шов для своего арта)
ui/Scrim.qml           невидимая подложка: клик мимо панели закрывает её
ui/InputWindow.qml     панель ввода и потокового ответа
ui/InfoWindow.qml      общая панель фактов и подтверждений
ui/ConfirmButton.qml   кнопки панели
ui/Brain.qml           клиент сокета, поток токенов, статус
ui/Glyph.qml           геометрические иконки, красятся палитрой
tools/info.py          read-only факты: system, monitors, layout
tools/actions.py       план и применение: мониторы, раскладка, бэкапы
brain/brain.py         брокер Ollama: история, поток, выгрузка
start.sh               запуск брокера и `qs -p`
docs/                  архитектура, план, контракт арта
```

## Если что-то не так

- **Фигуры нет.** Проверьте `~/.cache/ryoku/colors.json`: если нет `primary`,
  в логе будет `[palette] no primary role`. Ещё фигура скрыта под
  полноэкранным окном на этом мониторе — это задумано.
- **Монитор вернулся пустым.** Кварцевый баг слоёв: фигура ждёт 900 мс после
  появления выхода и создаёт поверхность заново. В логе будет
  `surface ready for <имя>`.
- **`ollama` не отвечает.** `ollama ps`, `journalctl -u ollama -n 50`.
- **Quickshell падает после обновления Qt.** Предупреждение
  `built against Qt 6.12.0 but the system has Qt 6.12.1` означает, что пакет
  `quickshell` надо пересобрать; к проекту это не относится.

## Лицензия

MIT. См. [LICENSE](LICENSE).
