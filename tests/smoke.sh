#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$ROOT/bin/smart-proxy.sh"
TMP_HOME="$(mktemp -d)"
PORT=18080
SERVER_PID=""

cleanup() {
  if [ -n "$SERVER_PID" ] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$TMP_HOME"
}
trap cleanup EXIT

start_server() {
  python3 -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1 &
  SERVER_PID=$!
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    if python3 - <<'PY' >/dev/null 2>&1
import socket
s = socket.socket()
s.settimeout(0.2)
try:
    s.connect(("127.0.0.1", 18080))
    raise SystemExit(0)
except Exception:
    raise SystemExit(1)
finally:
    s.close()
PY
    then
      return 0
    fi
    sleep 0.2
  done
  echo "smoke: local test server did not start" >&2
  return 1
}

echo "== syntax =="
bash -n "$SCRIPT"

echo "== print-env =="
bash "$SCRIPT" print-env --proxy-host 127.0.0.1 --http-port 8080 --profile china-api

echo "== status =="
HOME="$TMP_HOME" XDG_CONFIG_HOME="$TMP_HOME/.config" bash "$SCRIPT" status

echo "== doctor reachable =="
start_server
HOME="$TMP_HOME" XDG_CONFIG_HOME="$TMP_HOME/.config" bash "$SCRIPT" doctor --proxy-host 127.0.0.1 --http-port "$PORT"

kill "$SERVER_PID" 2>/dev/null || true
wait "$SERVER_PID" 2>/dev/null || true
SERVER_PID=""

echo "== source on/off =="
HOME="$TMP_HOME" XDG_CONFIG_HOME="$TMP_HOME/.config" bash -lc '
  source "$1" on --proxy-host 127.0.0.1 --http-port 18080 --profile china-api --skip-connectivity-check
  [ "${http_proxy:-}" = "http://127.0.0.1:18080" ]
  [ "${no_proxy:-}" = "localhost,127.0.0.1,::1,.deepseek.com" ]
  source "$1" off
  [ -z "${http_proxy:-}" ]
' bash "$SCRIPT"

echo "smoke: ok"
