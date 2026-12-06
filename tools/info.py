#!/usr/bin/env python3
"""Read-only facts for the figure's action buttons.

The three action buttons never touch the network and never change the system:
this script only reads /proc, /sys, Hyprland's socket and Ryoku's own output
list, then prints one JSON document for the QML panel to render.

    python3 tools/info.py system|monitors|layout

Exit code is 0 even when a fact is missing; errors are reported in JSON.
"""

import json
import os
import platform
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

GIB = 1024 ** 3


def run(cmd, timeout=4.0):
    try:
        return subprocess.run(
            cmd, capture_output=True, text=True, timeout=timeout
        ).stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def row(label, value, note=""):
    item = {"label": label, "value": value}
    if note:
        item["note"] = note
    return item


def section(title, rows):
    return {"title": title, "rows": rows}


def read(path, default=""):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return default


def fmt_gib(n):
    return f"{n / GIB:.1f} ГБ"


def mount_source(path):
    """Return the device path that backs a mount, e.g. /dev/sdb2 for /."""
    best = None
    for line in read("/proc/mounts").splitlines():
        parts = line.split()
        if len(parts) < 2:
            continue
        source, mount = parts[0], parts[1].replace("\\040", " ")
        if path == mount or path.startswith(mount.rstrip("/") + "/"):
            if best is None or len(mount) > len(best[1]):
                best = (source, mount)
    return best[0] if best else ""


def fmt_uptime(seconds):
    minutes = int(seconds // 60)
    days, rest = divmod(minutes, 24 * 60)
    hours, minutes = divmod(rest, 60)
    if days:
        return f"{days} д {hours} ч {minutes} мин"
    if hours:
        return f"{hours} ч {minutes} мин"
    return f"{minutes} мин"


LAYOUT_NAMES = {
    "us": "English (US)",
    "gb": "English (UK)",
    "ru": "Русский",
    "ua": "Українська",
    "by": "Беларуская",
    "kz": "Қазақша",
    "de": "Deutsch",
    "fr": "Français",
    "es": "Español",
    "it": "Italiano",
    "pt": "Português",
    "br": "Português (BR)",
    "pl": "Polski",
    "cz": "Čeština",
    "tr": "Türkçe",
    "jp": "日本語",
    "cn": "中文",
    "kr": "한국어",
}

SWITCH_KEYS = {
    "grp:alt_shift_toggle": "Alt+Shift",
    "grp:win_space_toggle": "Super+Space",
    "grp:ctrl_space_toggle": "Ctrl+Space",
    "grp:ctrl_shift_toggle": "Ctrl+Shift",
    "grp:caps_toggle": "CapsLock",
    "grp:alt_caps_toggle": "Alt+CapsLock",
}

# Filesystems worth a row. Pseudo filesystems (proc, tmpfs, overlay, ...) are
# skipped: their numbers say nothing about the disks a person cares about.
REAL_FS = {
    "ext2", "ext3", "ext4", "btrfs", "xfs", "f2fs", "vfat", "exfat",
    "ntfs", "ntfs3", "zfs", "bcachefs", "reiserfs", "jfs",
}


def mount_points():
    """Every real mounted filesystem, in mount order, without duplicates.

    No mount point is hard-coded, so the panel works on a single-disk laptop
    and on a machine with several drives or partitions.
    """
    points = [("/", "Система")]
    seen = {"/"}
    try:
        lines = Path("/proc/self/mounts").read_text().splitlines()
    except OSError:
        return points
    for line in lines:
        parts = line.split()
        if len(parts) < 3:
            continue
        _source, mount, fstype = parts[0], parts[1], parts[2]
        if fstype not in REAL_FS or mount in seen:
            continue
        seen.add(mount)
        if mount == "/boot/efi":
            label = "Загрузчик"
        else:
            base = Path(mount).name
            label = base if base and len(base) <= 20 else "Раздел"
        points.append((mount, label))
    return points


def layout_name(code):
    code = code.strip()
    if not code:
        return ""
    base = code.split("-")[0]
    return LAYOUT_NAMES.get(base, code)


def hypr_option(name):
    out = run(["hyprctl", "getoption", f"input:{name}"])
    match = re.search(r"^str:[ \t]*(.*)$", out, re.MULTILINE)
    return match.group(1).strip() if match else ""


def main_keyboard():
    """Return the main keyboard block from `hyprctl devices` as plain lines."""
    text = run(["hyprctl", "devices"])
    blocks, current = [], []
    for line in text.splitlines():
        if re.match(r"^\s*Keyboard at ", line):
            if current:
                blocks.append(current)
            current = [line]
        elif current:
            current.append(line)
    if current:
        blocks.append(current)
    for block in blocks:
        joined = "\n".join(block)
        if re.search(r"^\s*main: yes\s*$", joined, re.MULTILINE):
            return joined
    return ""


def is_real_keyboard(name):
    """Hyprland lists media/power nodes as keyboards; they never type."""
    name = str(name or "")
    if not name or name.startswith("power-button"):
        return False
    return not (name.endswith("-system-control")
                or name.endswith("-consumer-control"))


def keyboard_json():
    """The main keyboard as Hyprland reports it in `hyprctl devices -j`."""
    raw = run(["hyprctl", "devices", "-j"])
    try:
        data = json.loads(raw)
    except ValueError:
        return None
    boards = data.get("keyboards") if isinstance(data, dict) else None
    if not isinstance(boards, list):
        return None
    main = next((b for b in boards if b.get("main")
                 and is_real_keyboard(b.get("name"))), None)
    if main is None:
        usable = [b for b in boards if is_real_keyboard(b.get("name"))]
        main = usable[0] if usable else None
    return main


def gpu_facts():
    for device in sorted(Path("/sys/class/drm").glob("card*/device")):
        total_path = device / "mem_info_vram_total"
        if not total_path.exists():
            continue
        total = int(read(total_path, "0") or 0)
        used = int(read(device / "mem_info_vram_used", "0") or 0)
        busy = read(device / "gpu_busy_percent", "")
        temps = []
        for hwmon in sorted((device / "hwmon").glob("hwmon*")):
            value = read(hwmon / "temp1_input", "")
            if value.isdigit():
                temps.append(int(value) / 1000)
        name = ""
        for line in run(["lspci"]).splitlines():
            if "VGA compatible controller" in line or "3D controller" in line:
                name = line.split(":", 2)[-1].strip()
                name = re.sub(r"^Advanced Micro Devices, Inc\. \[AMD/ATI\]\s*", "", name)
                name = re.sub(r"\s*\(rev [0-9a-f]+\)$", "", name)
                break
        return {
            "name": name or "GPU",
            "total": total,
            "used": used,
            "busy": busy,
            "temp": max(temps) if temps else None,
        }
    return None


def cpu_temp():
    """CPU package/CCD temperature in °C, or None when there is no sensor."""
    # Only drivers that really belong to the CPU. acpitz and the board's
    # gigabyte_wmi report unrelated zones, so they are deliberately ignored.
    drivers = ("k10temp", "coretemp", "zenpower", "cpu_thermal",
               "soc_thermal")
    values = []
    for hwmon in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        name = read(hwmon / "name", "").strip().lower()
        if name not in drivers:
            continue
        for sensor in sorted(hwmon.glob("temp*_input")):
            raw = read(sensor, "")
            if raw.isdigit():
                values.append(int(raw) / 1000)
    if values:
        # Package plus the CCDs: the hottest one is what throttling sees.
        return max(values)
    # Older kernels expose the package sensor only through thermal zones.
    for zone in sorted(Path("/sys/class/thermal").glob("thermal_zone*")):
        kind = read(zone / "type", "").strip().lower()
        if kind not in ("x86_pkg_temp", "cpu-thermal", "cpu_thermal"):
            continue
        raw = read(zone / "temp", "")
        if raw.lstrip("-").isdigit():
            return int(raw) / 1000
    return None


def topic_system():
    cpu_model = "неизвестно"
    logical = 0
    for line in read("/proc/cpuinfo").splitlines():
        if line.startswith("model name") and cpu_model == "неизвестно":
            cpu_model = line.split(":", 1)[1].strip()
        if line.startswith("processor"):
            logical += 1
    physical = len({line.split(":")[1].strip()
                    for line in read("/proc/cpuinfo").splitlines()
                    if line.startswith("core id")}) or logical
    load = read("/proc/loadavg").split()[:3]

    mem = {}
    for line in read("/proc/meminfo").splitlines():
        key, value = line.split(":", 1)
        mem[key] = int(value.split()[0]) * 1024
    total_ram = mem.get("MemTotal", 0)
    avail_ram = mem.get("MemAvailable", 0)
    used_ram = max(0, total_ram - avail_ram)
    swap_total = mem.get("SwapTotal", 0)
    swap_used = max(0, swap_total - mem.get("SwapFree", 0))

    gpu = gpu_facts()
    cpu_degrees = cpu_temp()
    uptime = float(read("/proc/uptime", "0").split()[0] or 0)
    session_type = os.environ.get("XDG_SESSION_TYPE", "").lower()
    wm = run(["ryoku", "wm", "status"])
    provider = ""
    version = ""
    for line in wm.splitlines():
        if line.startswith("Provider:"):
            provider = line.split(":", 1)[1].strip()
        elif line.startswith("Version:"):
            version = line.split(":", 1)[1].strip()
    ryoku_version = ""
    match = re.search(r"v?\d+\.\d+\.\d+", run(["ryoku", "--version"]))
    if match:
        ryoku_version = "v" + match.group(0).lstrip("v")
    session = " ".join(part for part in (
        provider.capitalize() if provider else "",
        version,
        "· Wayland" if session_type == "wayland" else ("· " + session_type if session_type else ""),
    ) if part)

    sections = [
        section("Компьютер", [
            row("Процессор", cpu_model,
                f"{physical} ядер · {logical} потоков"),
            row("Температура ЦП",
                f"{cpu_degrees:.0f} °C" if cpu_degrees is not None else "датчика нет",
                "пакет и ядра, максимум" if cpu_degrees is not None else ""),
            row("Память", f"{fmt_gib(used_ram)} из {fmt_gib(total_ram)}",
                f"занято {used_ram * 100 // max(total_ram, 1)}% · свободно {fmt_gib(avail_ram)}"),
            row("Нагрузка", " / ".join(load) if load else "—",
                "средняя за 1, 5 и 15 минут"),
            row("Файл подкачки",
                fmt_gib(swap_used) + " из " + fmt_gib(swap_total) if swap_total else "выключен",
                "zram или раздел подкачки"),
        ]),
    ]

    if gpu:
        gpu_note = "видеопамять: занято сейчас / всего"
        detail = []
        if gpu["busy"].isdigit():
            detail.append(f"загрузка {gpu['busy']}%")
        if gpu["temp"] is not None:
            detail.append(f"{gpu['temp']:.0f} °C")
        sections.append(section("Видеокарта", [
            row("Модель", gpu["name"]),
            row("Видеопамять", f"{fmt_gib(gpu['used'])} из {fmt_gib(gpu['total'])}",
                gpu_note),
            row("Состояние", " · ".join(detail) if detail else "—"),
        ]))

    disks = []
    seen = set()
    for path, label in mount_points():
        if not os.path.isdir(path):
            continue
        try:
            usage = shutil.disk_usage(path)
        except OSError:
            continue
        # A btrfs subvolume (for example /var/cache) shares the filesystem and
        # the free-space numbers with /; showing it again would just repeat the
        # root row. Dedupe on the source device from /proc/mounts, because
        # btrfs gives each subvolume its own st_dev.
        source = mount_source(path)
        if source and source in seen:
            continue
        if source:
            seen.add(source)
        free = usage.free
        total = usage.total
        disks.append(row(label + f" ({path})",
                         f"свободно {fmt_gib(free)} из {fmt_gib(total)}",
                         f"занято {usage.used * 100 // max(total, 1)}%"))
    if disks:
        sections.append(section("Диски", disks))

    # The fan has no separate layout entry: the code chip switches languages,
    # and the facts that matter (list + current) live here, together with the
    # one-time "where to add a language" hint. Both come from Hyprland, so the
    # list is whatever the machine really has.
    board = keyboard_json()
    if board:
        codes = [c.strip() for c in str(board.get("layout") or "").split(",")
                 if c.strip()]
    else:
        codes = [c.strip() for c in hypr_option("kb_layout").split(",")
                 if c.strip()]
    names = [layout_name(c) for c in codes]
    active = ""
    if board:
        try:
            index = int(board.get("active_layout_index"))
        except (TypeError, ValueError):
            index = -1
        if 0 <= index < len(names):
            active = names[index]
        if not active:
            active = str(board.get("active_keymap") or "")
    if names:
        sections.append(section("Клавиатура", [
            row("Раскладки", ", ".join(names),
                f"сейчас: {active}" if active else ""),
            row("Добавить или убрать", "Super+comma → Input",
                "список языков настраивается в Ryoku"),
        ]))

    sections.append(section("Система", [
        row("Ядро", platform.release()),
        row("Сессия", session or "—"),
        row("Ryoku", ryoku_version or "—"),
        row("Работает", fmt_uptime(uptime)),
    ]))

    return {
        "title": "Система",
        "note": "Только чтение: эти кнопки ничего не меняют",
        "sections": sections,
    }


def outputs_from_ryoku():
    raw = run(["ryoku-hub", "outputs", "list"], timeout=5)
    if not raw:
        return None
    try:
        data = json.loads(raw)
    except ValueError:
        return None
    return data if isinstance(data, list) else None


def topic_monitors():
    outputs = outputs_from_ryoku()
    rows = []
    if outputs is None:
        monitors = run(["hyprctl", "monitors", "-j"])
        try:
            data = json.loads(monitors)
        except ValueError:
            data = []
        outputs = [{
            "name": m.get("name", "?"),
            "make": m.get("make", ""),
            "model": m.get("model", ""),
            "width": m.get("width", 0),
            "height": m.get("height", 0),
            "refresh": round(m.get("refreshRate", 0)),
            "scale": m.get("scale", 1),
            "x": m.get("x", 0),
            "y": m.get("y", 0),
            "focused": m.get("focused", False),
            "disabled": False,
        } for m in data]

    for out in outputs:
        name = out.get("name", "?")
        vendor = " ".join(part for part in (out.get("make", ""), out.get("model", "")) if part)
        note_parts = []
        if out.get("disabled"):
            note_parts.append("выключен")
        if out.get("focused"):
            note_parts.append("в фокусе")
        if not out.get("disabled"):
            note_parts.append(f"позиция {out.get('x', 0)},{out.get('y', 0)}")
        if out.get("scale") and float(out.get("scale", 1)) != 1:
            note_parts.append(f"масштаб {out['scale']}")
        rows.append(row(
            f"{name} · {vendor}" if vendor else name,
            f"{out.get('width', 0)}×{out.get('height', 0)} @ {out.get('refresh', 0)} Гц"
                if not out.get("disabled") else "отключён",
            " · ".join(note_parts),
        ))

    if not rows:
        rows = [row("Мониторы", "не найдены")]

    # Actions are data, so the panel can draw a button per output. The button
    # opens a confirmation with the exact command; nothing runs on click.
    #
    # Nothing here assumes a monitor count: every open re-reads the live list.
    #   1 output         -> no disable action at all
    #   1 enabled + off  -> only "enable" buttons
    #   2, 3, 4 ...      -> disable every secondary, keep the main one
    enabled = [out for out in outputs if not out.get("disabled")]
    # The output that contains the global origin is where the desktop starts.
    # Negative-coordinate layouts may have none; then the first enabled output
    # plays that role, so "everything except the main one" still means something.
    main = next((out for out in enabled
                 if int(out.get("x", 0)) == 0 and int(out.get("y", 0)) == 0), None)
    if main is None and enabled:
        main = enabled[0]

    actions = []
    for out in outputs:
        name = out.get("name", "?")
        if out.get("disabled"):
            actions.append({"id": f"enable:{name}",
                            "label": f"Включить {name}",
                            "kind": "enable"})
        elif len(enabled) > 1 and out is not main:
            actions.append({"id": f"disable:{name}",
                            "label": f"Выключить {name}",
                            "kind": "danger"})

    disabled_count = sum(1 for out in outputs if out.get("disabled"))
    if len(enabled) <= 1:
        note = ("Единственный включённый монитор выключать нельзя — пропадёт "
                "рабочий стол.")
        if disabled_count:
            note += " Выключенный монитор можно включить."
    else:
        note = "Кнопка сначала покажет точную команду и спросит подтверждение."
        if main:
            note += (f" Основной {main.get('name')} "
                     f"({main.get('x', 0)},{main.get('y', 0)}) из фигуры не "
                     "выключается: это оставлено Ryoku Hub, чтобы окна и панель "
                     "не потерялись.")

    sections = [
        section(f"Подключено: {len(outputs)}", rows),
        section("Как ещё можно", [
            row("Через интерфейс", "Super+comma → Displays",
                "страница Ryoku Hub"),
            row("Списком", "ryoku-hub outputs list",
                "то же, что читает эта панель"),
        ]),
    ]
    if not actions:
        sections.append(section("Действия", [
            row("Нечего менять", "подключён один монитор" if len(outputs) == 1
                else "все доступные действия уже нельзя выполнить"),
        ]))

    doc = {
        "title": "Мониторы",
        "note": "Список того, что реально подключено",
        "sections": sections,
        "actions": actions,
        "actionNote": note,
    }
    return doc


def topic_layout():
    board = keyboard_json()
    variants_raw = hypr_option("kb_variant")
    options_raw = hypr_option("kb_options")
    active_index = None
    active_keymap = ""
    device = ""
    if board:
        # JSON is the reliable source: it names the exact device and its
        # active layout, which the text dump only shows if you parse it right.
        device = str(board.get("name") or "")
        layouts_raw = str(board.get("layout") or "")
        active_keymap = str(board.get("active_keymap") or "")
        try:
            active_index = int(board.get("active_layout_index"))
        except (TypeError, ValueError):
            active_index = None
    else:
        # Fallback for very old Hyprland: parse `hyprctl devices` as text.
        block = main_keyboard()
        layouts_raw = hypr_option("kb_layout")
        if block:
            match = re.search(r"l\s+\"([^\"]*)\"", block)
            if match:
                layouts_raw = match.group(1) or layouts_raw
            match = re.search(r"active layout index:\s*(\d+)", block)
            if match:
                active_index = int(match.group(1))
            match = re.search(r"active keymap:\s*(.+)", block)
            if match:
                active_keymap = match.group(1).strip()
        if not block:
            layouts_raw = hypr_option("kb_layout")

    codes = [c.strip() for c in layouts_raw.split(",") if c.strip()]
    names = [layout_name(c) for c in codes]
    active = None
    if active_index is not None and 0 <= active_index < len(names):
        active = names[active_index]
    elif active_keymap:
        active = active_keymap

    keys = " · ".join(SWITCH_KEYS.get(o.strip(), o.strip())
                      for o in options_raw.split(",") if o.strip())
    fcitx = shutil.which("fcitx5")

    rows = [
        row("Раскладки", ", ".join(names) if names else "—",
            "слева направо, как в системе"),
        row("Сейчас", active or "—",
            f"{active_index + 1} из {len(names)}" if active_index is not None else ""),
        row("Переключение", keys or "не задано",
            "горячая клавиша смены раскладки в Hyprland"),
    ]
    if variants_raw:
        variants = [v.strip() or "обычная" for v in variants_raw.split(",")]
        if any(v != "обычная" for v in variants):
            rows.append(row("Варианты", ", ".join(variants)))

    # One button per other layout. With a single layout there is nothing to
    # switch, so no buttons appear and the note says why.
    actions = []
    if len(names) > 1 and active_index is not None:
        for index, name in enumerate(names):
            if index == active_index:
                continue
            actions.append({
                "id": f"layout:{index}",
                "label": name,
                "kind": "normal",
            })

    if len(names) <= 1:
        action_note = ("В системе одна раскладка — переключать нечего. "
                       "Добавить вторую: Super+comma → Input.")
    else:
        by_device = f" на клавиатуре «{device}»" if device else ""
        action_note = ("Клик по языку переключает сразу, без подтверждения: "
                       "это то же, что Alt+Shift, файлы не меняются. "
                       f"Сработает{by_device}. Добавить или убрать язык: "
                       "Super+comma → Input.")

    return {
        "title": "Раскладка",
        "note": "Текущее состояние клавиатуры",
        "sections": [
            section("Клавиатура", rows),
            section("Ввод", [
                row("Метод", "Hyprland" if not fcitx else "Hyprland + fcitx5",
                    "fcitx5 не установлен — для us/ru он не нужен"
                    if not fcitx else "ввод сложных языков через fcitx5"),
                row("Через интерфейс", "Super+comma → Input",
                    "страница Ryoku Hub"),
                row("Командой", "hyprctl switchxkblayout", ""),
                row("Изменить список", "Super+comma → Input",
                    "добавить или убрать язык"),
            ]),
        ],
        "actions": actions,
        "actionNote": action_note,
    }


TOPICS = {
    "system": topic_system,
    "monitors": topic_monitors,
    "layout": topic_layout,
}


def main():
    topic = sys.argv[1] if len(sys.argv) > 1 else ""
    handler = TOPICS.get(topic)
    if handler is None:
        print(json.dumps({
            "error": f"Неизвестная тема «{topic}». Есть: {', '.join(TOPICS)}",
        }, ensure_ascii=False))
        return 0
    try:
        data = handler()
    except Exception as exc:  # noqa: BLE001 - the panel needs a readable error
        print(json.dumps({
            "error": f"Не удалось прочитать данные: {exc}",
        }, ensure_ascii=False))
        return 0
    data["readOnly"] = True
    print(json.dumps(data, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
