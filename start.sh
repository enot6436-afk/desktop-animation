#!/usr/bin/env bash
# Run the companion and its local brain as one foreground session.
# Ctrl+C stops both.
#
# Works from any directory and on any machine with Ryoku + Quickshell:
#   ./start.sh
#
# Optional environment:
#   DESKTOP_ANIMATION_MODEL=qwen3:4b-instruct-2507-q4_K_M   (default)
#   DESKTOP_ANIMATION_SOCKET=/path/to/brain.sock            (default: runtime dir)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
export DESKTOP_ANIMATION_HOME="$PWD"

if ! command -v qs >/dev/null 2>&1; then
    echo "Не найден qs (Quickshell). Без него фигуру не показать." >&2
    echo "В Ryoku он уже стоит; если запускаете вручную — установите quickshell." >&2
    exit 1
fi

python3 brain/brain.py &
brain_pid=$!

cleanup() {
    kill "$brain_pid" 2>/dev/null || true
    wait "$brain_pid" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

qs -p "$PWD" "$@"
