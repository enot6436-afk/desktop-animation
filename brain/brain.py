#!/usr/bin/env python3
"""Local brain for the desktop companion.

The QML panel only draws; this process owns the conversation, the Unix socket
and the Ollama connection. Protocol: newline-delimited JSON.

  client -> brain   {"t":"ask","id":"...","text":"..."}
                    {"t":"cancel","id":"..."}
                    {"t":"reset"}
                    {"t":"status"}
                    {"t":"ping"}

  brain -> client   {"type":"delta","id":"...","text":"..."}
                    {"type":"done","id":"..."}
                    {"type":"cancelled","id":"..."}
                    {"type":"error","id":"...","message":"..."}
                    {"type":"status","model":"...","installed":true,"ollama":true}
                    {"type":"reset"}

No tools, no shell, no screen reading: this step is only a chat. The model is
kept for a short while so a follow-up question is instant, then explicitly
unloaded so the GPU goes back to the rest of the desktop.
"""

from __future__ import annotations

import json
import os
import signal
import socket
import socketserver
import sys
import threading
import urllib.error
import urllib.request

MODEL = os.environ.get("DESKTOP_ANIMATION_MODEL", "qwen3:4b-instruct-2507-q4_K_M")
KEEP_ALIVE = os.environ.get("DESKTOP_ANIMATION_KEEP_ALIVE", "30s")
UNLOAD_AFTER = float(os.environ.get("DESKTOP_ANIMATION_UNLOAD_AFTER", "30"))
NUM_CTX = int(os.environ.get("DESKTOP_ANIMATION_NUM_CTX", "8192"))
NUM_PREDICT = int(os.environ.get("DESKTOP_ANIMATION_NUM_PREDICT", "512"))
MAX_HISTORY = 8  # messages, i.e. four question/answer turns


def _ollama_host() -> str:
    raw = os.environ.get("OLLAMA_HOST", "127.0.0.1:11434").strip()
    if not raw.startswith("http"):
        raw = "http://" + raw
    return raw.rstrip("/")


OLLAMA = _ollama_host()


def _socket_path() -> str:
    override = os.environ.get("DESKTOP_ANIMATION_SOCKET")
    if override:
        return override
    runtime = os.environ.get("XDG_RUNTIME_DIR") or "/tmp"
    return os.path.join(runtime, "desktop-animation", "brain.sock")


SOCKET_PATH = _socket_path()

SYSTEM_PROMPT = (
    "Ты — небольшой компаньон на рабочем столе Linux (Arch Linux, Hyprland, "
    "сборка Ryoku). Отвечай по-русски, коротко и по делу: не больше пяти "
    "предложений. Ты пока не умеешь выполнять команды, не видишь экран и не "
    "можешь менять систему; не выдумывай факты о компьютере. На этой машине "
    "Wayland (Hyprland), поэтому не советуй X11-утилиты вроде xrandr или xset. "
    "Мониторы здесь смотрит `hyprctl monitors`, а меняет Ryoku Hub "
    "(Super+comma → Displays) или `ryoku-hub outputs apply`. Раскладку "
    "переключает `hyprctl switchxkblayout`, а настраивает страница Input в том "
    "же Hub. Если просят действие, честно скажи, что кнопки «Система», "
    "«Мониторы» и «Раскладка» пока только показывают сведения, а менять "
    "систему компаньон ещё не умеет."
)

MISSING_MODEL = (
    f"Модель {MODEL} не скачана (около 2.5 ГБ).\n\n"
    f"Команда:\n  ollama pull {MODEL}"
)
OLLAMA_DOWN = (
    "Ollama не отвечает.\n\n"
    "Проверь службу:\n  systemctl status ollama"
)


def log(message: str) -> None:
    print(f"[brain] {message}", file=sys.stderr, flush=True)


class State:
    def __init__(self) -> None:
        self.conn: socket.socket | None = None
        self.write_lock = threading.Lock()
        self.lock = threading.Lock()
        self.busy = False
        self.request_id = ""
        self.cancel: threading.Event | None = None
        self.history: list[dict[str, str]] = []
        self.unload_timer: threading.Timer | None = None


STATE = State()


def send(obj: dict) -> None:
    line = (json.dumps(obj, ensure_ascii=False) + "\n").encode("utf-8")
    with STATE.write_lock:
        conn = STATE.conn
        if conn is None:
            return
        try:
            conn.sendall(line)
        except OSError:
            STATE.conn = None


def trim_history() -> None:
    # Drop whole turns, never an orphan answer.
    while len(STATE.history) > MAX_HISTORY:
        del STATE.history[0]


def model_installed() -> bool | None:
    """True/False, or None when Ollama itself cannot be reached."""
    try:
        with urllib.request.urlopen(OLLAMA + "/api/tags", timeout=3) as resp:
            data = json.load(resp)
    except (urllib.error.URLError, TimeoutError, OSError, ValueError):
        return None
    names = [m.get("name", "") for m in data.get("models", []) if isinstance(m, dict)]
    return MODEL in names or f"{MODEL}:latest" in names


def status_payload() -> dict:
    installed = model_installed()
    with STATE.lock:
        busy = STATE.busy
    return {
        "type": "status",
        "model": MODEL,
        "installed": bool(installed),
        "ollama": installed is not None,
        "busy": busy,
        "keepAlive": KEEP_ALIVE,
    }


def unload_model(reason: str = "idle") -> None:
    payload = json.dumps({"model": MODEL, "keep_alive": 0, "prompt": ""}).encode()
    req = urllib.request.Request(
        OLLAMA + "/api/generate",
        data=payload,
        headers={"Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            resp.read()
        log(f"model unloaded ({reason})")
    except urllib.error.HTTPError as exc:
        # keep_alive already expired on its own: nothing to unload, not an error.
        if exc.code == 404:
            log(f"model already idle ({reason})")
        else:
            log(f"unload skipped: {exc}")
    except Exception as exc:  # noqa: BLE001 - logging is the whole point here
        log(f"unload skipped: {exc}")


def _unload_if_idle() -> None:
    with STATE.lock:
        STATE.unload_timer = None
        if STATE.busy:
            return
    unload_model("idle")


def schedule_unload() -> None:
    with STATE.lock:
        if STATE.unload_timer is not None:
            STATE.unload_timer.cancel()
        timer = threading.Timer(UNLOAD_AFTER, _unload_if_idle)
        timer.daemon = True
        STATE.unload_timer = timer
        timer.start()


class Cancelled(Exception):
    pass


def run_generation(request_id: str, text: str) -> None:
    parts: list[str] = []
    try:
        with STATE.lock:
            messages = [{"role": "system", "content": SYSTEM_PROMPT}]
            messages.extend(STATE.history)

        payload = {
            "model": MODEL,
            "messages": messages,
            "stream": True,
            "keep_alive": KEEP_ALIVE,
            "options": {
                "num_ctx": NUM_CTX,
                "num_predict": NUM_PREDICT,
                "temperature": 0.6,
            },
        }
        req = urllib.request.Request(
            OLLAMA + "/api/chat",
            data=json.dumps(payload).encode("utf-8"),
            headers={"Content-Type": "application/json"},
        )

        with urllib.request.urlopen(req, timeout=600) as resp:
            for raw in resp:
                with STATE.lock:
                    cancelled = STATE.cancel is not None and STATE.cancel.is_set()
                if cancelled:
                    raise Cancelled()

                line = raw.decode("utf-8", "replace").strip()
                if not line:
                    continue
                try:
                    obj = json.loads(line)
                except ValueError:
                    continue
                if obj.get("error"):
                    raise RuntimeError(str(obj["error"]))

                chunk = (obj.get("message") or {}).get("content") or ""
                if chunk:
                    parts.append(chunk)
                    send({"type": "delta", "id": request_id, "text": chunk})
                if obj.get("done"):
                    break

        with STATE.lock:
            cancelled = STATE.cancel is not None and STATE.cancel.is_set()
        if cancelled:
            raise Cancelled()

        answer = "".join(parts).strip()
        with STATE.lock:
            if answer:
                STATE.history.append({"role": "assistant", "content": answer})
                trim_history()
        send({"type": "done", "id": request_id, "chars": len(answer)})
        log(f"reply {len(answer)} chars for {request_id}")

    except Cancelled:
        with STATE.lock:
            if STATE.history and STATE.history[-1]["role"] == "user":
                STATE.history.pop()
        send({"type": "cancelled", "id": request_id})
        log(f"cancelled {request_id}")

    except urllib.error.HTTPError as exc:
        body = ""
        try:
            body = exc.read().decode("utf-8", "replace")
        except Exception:
            pass
        with STATE.lock:
            if STATE.history and STATE.history[-1]["role"] == "user":
                STATE.history.pop()
        if exc.code == 404 or "not found" in body.lower():
            send({"type": "error", "id": request_id, "message": MISSING_MODEL, "code": "model"})
            log("model is not installed")
        else:
            send({
                "type": "error",
                "id": request_id,
                "message": f"Ollama ответил ошибкой {exc.code}.\n{body[:300]}",
            })
            log(f"ollama http {exc.code}: {body[:200]}")

    except (urllib.error.URLError, ConnectionError, TimeoutError, socket.timeout) as exc:
        with STATE.lock:
            if STATE.history and STATE.history[-1]["role"] == "user":
                STATE.history.pop()
        send({"type": "error", "id": request_id, "message": OLLAMA_DOWN, "code": "ollama"})
        log(f"ollama unreachable: {exc}")

    except Exception as exc:  # noqa: BLE001 - report anything to the panel
        with STATE.lock:
            if STATE.history and STATE.history[-1]["role"] == "user":
                STATE.history.pop()
        send({
            "type": "error",
            "id": request_id,
            "message": "Не получилось получить ответ.\n" + str(exc),
        })
        log(f"generation failed: {exc}")

    finally:
        with STATE.lock:
            STATE.busy = False
            STATE.request_id = ""
            STATE.cancel = None
        schedule_unload()


def handle_ask(request_id: str, text: str) -> None:
    if not text:
        send({"type": "error", "id": request_id, "message": "Пустой вопрос."})
        return
    with STATE.lock:
        if STATE.busy:
            send({
                "type": "error",
                "id": request_id,
                "message": "Ещё думаю над прошлым вопросом. Подожди или закрой панель.",
            })
            return
        STATE.busy = True
        STATE.request_id = request_id
        STATE.cancel = threading.Event()
        STATE.history.append({"role": "user", "content": text})
        trim_history()
    log(f"ask {request_id}: {text[:80]!r}")
    threading.Thread(
        target=run_generation, args=(request_id, text), daemon=True
    ).start()


def handle_reset() -> None:
    with STATE.lock:
        event = STATE.cancel
        STATE.history.clear()
    if event is not None:
        event.set()
    send({"type": "reset"})


def handle_cancel() -> None:
    with STATE.lock:
        event = STATE.cancel
    if event is not None:
        event.set()


class Handler(socketserver.StreamRequestHandler):
    def setup(self) -> None:
        super().setup()
        with STATE.write_lock:
            STATE.conn = self.request
        log("client connected")

    def finish(self) -> None:
        with STATE.write_lock:
            if STATE.conn is self.request:
                STATE.conn = None
        log("client disconnected")
        super().finish()

    def handle(self) -> None:
        for raw in self.rfile:
            try:
                line = raw.decode("utf-8", "replace").strip()
            except Exception:
                continue
            if not line:
                continue
            try:
                msg = json.loads(line)
            except ValueError:
                send({"type": "error", "message": "Некорректный JSON."})
                continue
            if not isinstance(msg, dict):
                continue

            kind = msg.get("t")
            request_id = str(msg.get("id") or "")
            if kind == "ask":
                handle_ask(request_id, str(msg.get("text") or "").strip())
            elif kind == "cancel":
                handle_cancel()
            elif kind == "reset":
                handle_reset()
            elif kind == "status":
                send(status_payload())
            elif kind == "ping":
                send({"type": "pong"})
            else:
                send({
                    "type": "error",
                    "id": request_id,
                    "message": f"Неизвестная команда: {kind}",
                })


class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = True


def socket_is_live(path: str) -> bool:
    probe = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    probe.settimeout(0.5)
    try:
        probe.connect(path)
        return True
    except OSError:
        return False
    finally:
        probe.close()


def main() -> int:
    os.makedirs(os.path.dirname(SOCKET_PATH), mode=0o700, exist_ok=True)
    if os.path.exists(SOCKET_PATH):
        if socket_is_live(SOCKET_PATH):
            log("another brain is already listening; exiting")
            return 0
        os.unlink(SOCKET_PATH)

    server = Server(SOCKET_PATH, Handler)
    os.chmod(SOCKET_PATH, 0o600)
    log(f"listening on {SOCKET_PATH}")
    log(
        f"model={MODEL} keep_alive={KEEP_ALIVE} "
        f"unload_after={UNLOAD_AFTER:.0f}s ctx={NUM_CTX} predict={NUM_PREDICT}"
    )

    installed = model_installed()
    if installed is True:
        log("model is installed")
    elif installed is False:
        log(f"model is NOT installed — run: ollama pull {MODEL}")
    else:
        log(f"ollama is not reachable at {OLLAMA}")

    def stop(*_args) -> None:
        threading.Thread(target=server.shutdown, daemon=True).start()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    try:
        server.serve_forever()
    finally:
        server.server_close()
        try:
            os.unlink(SOCKET_PATH)
        except FileNotFoundError:
            pass
        with STATE.lock:
            busy = STATE.busy
            event = STATE.cancel
        if event is not None:
            event.set()
        if not busy:
            unload_model("shutdown")
        log("stopped")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
