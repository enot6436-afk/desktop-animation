#!/usr/bin/env python3
"""Plan and apply monitor enable/disable through Ryoku's own seam.

The figure's monitor panel asks this script for a plan first; the panel then
shows the exact command and waits for the user. Only ``apply`` changes the
system, and it backs up the files Ryoku is about to rewrite.

    python3 tools/actions.py plan  disable <output>
    python3 tools/actions.py apply disable <output>

The output name is whatever `ryoku-hub outputs` reports (DP-1, HDMI-A-2,
eDP-1, ...). Nothing is tied to a monitor count or a two-screen layout.

Both subcommands print one JSON document. ``plan`` only reads: it never calls
``ryoku-hub outputs apply`` and never touches a file.
"""

import json
import os
import re
import shlex
import shutil
import subprocess
import sys
from pathlib import Path

CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config"))
APPLIED = CONFIG / "ryoku" / "monitors-applied.json"
MONITORS_LUA = CONFIG / "hypr" / "monitors.lua"
BACKUP_SUFFIX = ".bak-desktop-animation"

LAYOUT_NAMES = {
    "us": "English (US)", "gb": "English (UK)", "ru": "Русский",
    "ua": "Українська", "by": "Беларуская", "kz": "Қазақша",
    "de": "Deutsch", "fr": "Français", "es": "Español", "it": "Italiano",
    "pt": "Português", "br": "Português (BR)", "pl": "Polski",
    "cz": "Čeština", "tr": "Türkçe", "jp": "日本語", "cn": "中文",
    "kr": "한국어",
}

MODE_RE = re.compile(r"^[0-9]+x[0-9]+@")
POSITION_RE = re.compile(r"^(-?[0-9]+)x(-?[0-9]+)$")


def run(cmd, timeout=8.0):
    try:
        return subprocess.run(cmd, capture_output=True, text=True,
                              timeout=timeout)
    except (OSError, subprocess.SubprocessError) as exc:
        raise RuntimeError(str(exc)) from exc


def outputs():
    try:
        result = run(["ryoku-hub", "outputs"])
    except RuntimeError as exc:
        raise RuntimeError("нужен Ryoku: команда ryoku-hub не найдена "
                           "или не отвечает") from exc
    if result.returncode != 0:
        detail = result.stderr.strip() or "ryoku-hub outputs failed"
        raise RuntimeError("не удалось прочитать мониторы: " + detail)
    try:
        data = json.loads(result.stdout)
    except ValueError as exc:
        raise RuntimeError("ryoku-hub вернул не JSON") from exc
    if not isinstance(data, list):
        raise RuntimeError("ryoku-hub outputs did not return a list")
    return data


def layout_name(code):
    code = code.strip()
    if not code:
        return ""
    return LAYOUT_NAMES.get(code.split("-")[0], code)


def is_real_keyboard(name):
    """Hyprland lists media/power nodes as keyboards; they never type."""
    name = str(name or "")
    if not name or name.startswith("power-button"):
        return False
    return not (name.endswith("-system-control")
                or name.endswith("-consumer-control"))


def keyboard_json():
    """The main keyboard as Hyprland reports it, or None without Hyprland."""
    try:
        result = run(["hyprctl", "devices", "-j"], timeout=5)
    except RuntimeError:
        return None
    if result.returncode != 0:
        return None
    try:
        data = json.loads(result.stdout)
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


def build_layout_plan(index):
    """Plan a keyboard layout switch. Reads only; touches no file."""
    board = keyboard_json()
    if board is None:
        raise RuntimeError("hyprctl не показал клавиатуру — нужен Hyprland")
    device = str(board.get("name") or "")
    if not device:
        raise RuntimeError("у клавиатуры нет имени — переключить нечем")
    codes = [c.strip() for c in str(board.get("layout") or "").split(",")
             if c.strip()]
    if not codes:
        raise ValueError("в Hyprland не настроены раскладки")
    if index < 0 or index >= len(codes):
        raise ValueError(f"нет раскладки №{index}: всего {len(codes)}")
    try:
        active = int(board.get("active_layout_index"))
    except (TypeError, ValueError):
        active = None
    name = layout_name(codes[index])
    if active == index:
        raise ValueError(f"раскладка «{name}» уже включена")

    command = ("hyprctl switchxkblayout " + shlex.quote(device) + " "
               + str(index))
    return {
        "ok": True,
        "action": "layout",
        "output": str(index),
        "title": f"Переключить на {name}",
        "command": command,
        "payload": None,
        "effects": [
            f"активная раскладка станет «{name}»",
            "следующие нажатия клавиш пойдут в этой раскладке",
            f"изменится только клавиатура «{device}»",
        ],
        "backups": [],
        "backupsNote": "Файлы не меняются: команда только переключает "
                       "раскладку, откатывать нечего.",
        "confirmLabel": "Переключить",
        "warning": "",
        "index": index,
        "layout": name,
        "device": device,
    }


def stored_layout():
    try:
        data = json.loads(APPLIED.read_text())
    except (OSError, ValueError):
        return {}
    entries = data.get("monitors") if isinstance(data, dict) else None
    if not isinstance(entries, list):
        return {}
    return {entry.get("output"): entry for entry in entries
            if isinstance(entry, dict) and entry.get("output")}


def stored_position(entry):
    match = POSITION_RE.match(str(entry.get("position", "")))
    if not match:
        return None
    return int(match.group(1)), int(match.group(2))


def clean_mode(mode, fallback="preferred"):
    mode = str(mode or "").strip()
    if not mode or not MODE_RE.match(mode) and mode not in ("preferred", "highrr"):
        return fallback
    return mode


def spec(mon, enabled=None):
    """One entry in the payload `ryoku-hub outputs apply` expects."""
    return {
        "name": mon.get("name", ""),
        "enabled": (not bool(mon.get("disabled"))) if enabled is None else enabled,
        "mode": clean_mode(mon.get("mode")),
        "scale": mon.get("scale") or 1,
        "x": int(mon.get("x", 0)),
        "y": int(mon.get("y", 0)),
        "transform": int(mon.get("transform", 0)),
        "vrr": bool(mon.get("vrr", False)),
        "mirror": mon.get("mirror") or "",
        "colorMode": mon.get("colorMode") or "srgb",
        "sdrBrightness": mon.get("sdrBrightness", 1),
    }


def build_plan(action, name):
    if action == "layout":
        try:
            index = int(name)
        except ValueError as exc:
            raise ValueError(f"номер раскладки должен быть числом, а не «{name}»") from exc
        return build_layout_plan(index)
    if action not in ("enable", "disable"):
        raise ValueError(f"неизвестное действие «{action}»")
    monitors = outputs()
    by_name = {m.get("name"): m for m in monitors}
    target = by_name.get(name)
    if target is None:
        raise ValueError(f"монитор {name} не найден среди подключённых")
    enabled = [m for m in monitors if not m.get("disabled")]
    is_off = bool(target.get("disabled"))
    if action == "disable" and is_off:
        raise ValueError(f"{name} уже выключен")
    if action == "enable" and not is_off:
        raise ValueError(f"{name} уже включён")
    if action == "disable" and len(enabled) <= 1:
        raise ValueError("это единственный включённый монитор — выключать нельзя")

    # Same "main" rule as the panel: the output at the global origin, or the
    # first enabled one if the layout uses negative coordinates. It is left to
    # Ryoku Hub because disabling it moves every window and the panel at once.
    main = next((m for m in enabled
                 if int(m.get("x", 0)) == 0 and int(m.get("y", 0)) == 0), None)
    if main is None and enabled:
        main = enabled[0]
    if action == "disable" and target is main:
        raise ValueError("это основной монитор — его выключение оставлено "
                         "Ryoku Hub, чтобы не потерять окна и панель")

    specs = [spec(m) for m in monitors]
    target_spec = next((s for s in specs if s["name"] == name), None)
    if target_spec is None:
        raise ValueError(f"{name} пропал из списка выходов")

    stored = stored_layout().get(name, {})
    if action == "enable":
        target_spec["enabled"] = True
        mode = clean_mode(stored.get("mode"), fallback="")
        if mode:
            target_spec["mode"] = mode
        position = stored_position(stored)
        # Do not drop the returning output on top of an enabled one: after a
        # rearrangement the saved spot may already belong to someone else.
        taken = {(int(m.get("x", 0)), int(m.get("y", 0)))
                 for m in enabled if m.get("name") != name}
        if position is not None and position not in taken:
            target_spec["x"], target_spec["y"] = position
        else:
            # A disabled output reports 0x0 and -1x-1; -1 tells Ryoku to pick
            # the place automatically instead of stacking at the origin.
            target_spec["x"] = target_spec["y"] = -1
    else:
        target_spec["enabled"] = False

    payload = json.dumps(specs, ensure_ascii=False, separators=(",", ":"))
    command = "ryoku-hub outputs apply " + shlex.quote(payload)

    others = [m.get("name") for m in enabled if m.get("name") != name]
    if action == "disable":
        title = f"Выключить {name}"
        effects = [
            f"монитор {name} погаснет и выйдет из раскладки",
            (f"окна с него переедут на {others[0]}" if len(others) == 1
             else "окна с него переедут на оставшиеся мониторы"),
            "фигура на нём исчезнет и вернётся вместе с монитором",
        ]
        if target.get("focused"):
            effects.append(f"фокус перейдёт с {name} на другой монитор")
    else:
        title = f"Включить {name}"
        effects = [
            f"монитор {name} снова появится в раскладке",
            "фигура появится на нём сама, примерно через секунду",
        ]

    backups = [str(path) for path in (APPLIED, MONITORS_LUA) if path.exists()]
    return {
        "ok": True,
        "action": action,
        "output": name,
        "title": title,
        "command": command,
        "payload": specs,
        "effects": effects,
        "backups": backups,
        "backupSuffix": BACKUP_SUFFIX,
        "backupsNote": "",
        "confirmLabel": "Выключить" if action == "disable" else "Включить",
        "warning": "",
    }


def backup_files(paths):
    saved = []
    for path in paths:
        source = Path(path)
        if not source.exists():
            continue
        destination = Path(str(source) + BACKUP_SUFFIX)
        shutil.copy2(source, destination)
        saved.append(str(destination))
    return saved


def verify(action, name):
    """Read the live list back; return (state, note)."""
    try:
        monitors = outputs()
    except (RuntimeError, ValueError) as exc:
        return None, f"не удалось перечитать список: {exc}"
    target = next((m for m in monitors if m.get("name") == name), None)
    if target is None:
        return ("off" if action == "disable" else None), \
            "выход больше не числится среди подключённых" if action == "disable" \
            else "выход не появился в списке"
    if bool(target.get("disabled")):
        return "off", "в списке выходов помечен выключенным"
    width, height = target.get("width", 0), target.get("height", 0)
    return "on", f"{width}×{height} @ {round(target.get('refresh', 0))} Гц"


def apply_layout(plan):
    """Run the switch and re-read the device to confirm it really happened."""
    command = plan["command"]
    try:
        result = run(["hyprctl", "switchxkblayout", plan["device"],
                      str(plan["index"])], timeout=8)
    except RuntimeError as exc:
        return {"ok": False, "action": "layout", "command": command,
                "error": str(exc), "backups": []}

    board = keyboard_json()
    state = None
    note = ""
    if board is not None:
        try:
            state = int(board.get("active_layout_index"))
        except (TypeError, ValueError):
            state = None
        note = str(board.get("active_keymap") or "")
        device = str(board.get("name") or "")
        if device:
            note = (note + " · " if note else "") + device

    ok = result.returncode == 0 and state == plan["index"]
    if ok:
        message = f"Готово: раскладка «{plan['layout']}»"
    elif result.returncode != 0:
        message = "Команда завершилась с ошибкой"
    else:
        message = "Команда прошла, но раскладка не подтвердилась"

    return {
        "ok": ok,
        "action": "layout",
        "output": plan["output"],
        "layout": plan["layout"],
        "command": command,
        "message": message,
        "note": note,
        "state": "layout" if state is not None else None,
        "stdout": result.stdout.strip(),
        "stderr": result.stderr.strip(),
        "backups": [],
    }


def main():
    if len(sys.argv) < 4:
        print(json.dumps({"ok": False,
                          "error": "нужно: plan|apply <enable|disable|layout> "
                                   "<output|number>"},
                         ensure_ascii=False))
        return 0
    mode, action, name = sys.argv[1], sys.argv[2], sys.argv[3]
    if mode not in ("plan", "apply"):
        print(json.dumps({"ok": False, "error": f"неизвестный режим «{mode}»"},
                         ensure_ascii=False))
        return 0
    try:
        plan = build_plan(action, name)
    except (RuntimeError, ValueError, KeyError) as exc:
        print(json.dumps({"ok": False, "error": str(exc)}, ensure_ascii=False))
        return 0
    if mode == "plan":
        print(json.dumps(plan, ensure_ascii=False))
        return 0
    if action == "layout":
        print(json.dumps(apply_layout(plan), ensure_ascii=False))
        return 0

    saved = backup_files(plan["backups"])
    payload = json.dumps(plan["payload"], ensure_ascii=False, separators=(",", ":"))
    try:
        result = run(["ryoku-hub", "outputs", "apply", payload], timeout=25)
    except RuntimeError as exc:
        print(json.dumps({"ok": False, "command": plan["command"],
                          "error": str(exc), "backups": saved},
                         ensure_ascii=False))
        return 0

    state, note = verify(action, name)
    expected = "off" if action == "disable" else "on"
    ok = result.returncode == 0 and state == expected
    if ok:
        message = (f"Готово: {name} выключен" if action == "disable"
                   else f"Готово: {name} включён")
    elif result.returncode != 0:
        message = "Команда завершилась с ошибкой"
    else:
        message = "Команда прошла, но состояние не подтвердилось"

    print(json.dumps({
        "ok": ok,
        "action": action,
        "output": name,
        "command": plan["command"],
        "message": message,
        "note": note,
        "state": state,
        "stdout": result.stdout.strip(),
        "stderr": result.stderr.strip(),
        "backups": saved,
    }, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
