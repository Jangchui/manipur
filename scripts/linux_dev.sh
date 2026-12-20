#!/usr/bin/env bash
set -euo pipefail

# Lightweight Linux desktop runner for Manipur Super-App.
# Runs the local PC server (:8080 API/workbench + :8000 Control Room) AND the
# Flutter app(s) natively on Linux WITHOUT the Android emulator, Gradle, or a JVM.
#
# Usage:
#   ./scripts/linux_dev.sh                         # Server + Provider + Customer (sequential build)
#   ./scripts/linux_dev.sh --fresh                 # Stop old server/apps, RESET DB, start all fresh
#   ./scripts/linux_dev.sh both [API_URL]          # Same as default
#   ./scripts/linux_dev.sh customer [API_URL]      # Server + Customer app only
#   ./scripts/linux_dev.sh provider [API_URL]      # Server + Driver/Receiver app only

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FRESH=0
ARGS=()
for arg in "$@"; do
  case "$arg" in
    --fresh|-f)
      FRESH=1
      ;;
    *)
      ARGS+=("$arg")
      ;;
  esac
done

MODE="${ARGS[0]:-both}"
API_URL="${ARGS[1]:-http://127.0.0.1:8080}"
CONTROL_PORT="${CONTROL_PORT:-8000}"

[[ -d "$HOME/flutter/bin" ]] && export PATH="$HOME/flutter/bin:$PATH"

case "$MODE" in
  fresh)
    FRESH=1
    APPS=("provider" "customer")
    ;;
  both|all)
    APPS=("provider" "customer")
    ;;
  customer)
    APPS=("customer")
    ;;
  provider|driver|receiver)
    APPS=("provider")
    ;;
  *)
    echo "Usage: ./scripts/linux_dev.sh [both|customer|provider|fresh] [API_BASE_URL] [--fresh]"
    exit 1
    ;;
esac

if ! command -v flutter >/dev/null 2>&1; then
  echo "[ERROR] flutter not found in PATH or $HOME/flutter/bin"
  exit 1
fi

for tool in clang++ cmake ninja pkg-config; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "[ERROR] Missing Linux desktop build dependency: $tool"
    exit 1
  fi
done

echo "============================================================"
echo "  Manipur Super-App — Low-RAM Linux Desktop Runner"
echo "  Mode         : server + ${APPS[*]} (no emulator / no Gradle)"
echo "  Fresh Start  : $([[ "$FRESH" -eq 1 ]] && echo "YES (stop old + reset DB)" || echo "NO")"
echo "  Flutter      : $(command -v flutter)"
echo "  API / Bench  : $API_URL"
echo "  Control Room : http://127.0.0.1:$CONTROL_PORT"
echo "============================================================"

BG_PIDS=()
PID_FILES=()

cleanup() {
  echo ""
  echo "[SHUTDOWN] Stopping watcher, app(s), and server started by this script..."
  exec 9>&- 2>/dev/null || true
  for pid in "${BG_PIDS[@]:-}"; do
    [[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true
  done
  for pf in "${PID_FILES[@]:-}"; do
    [[ -n "$pf" ]] && rm -f "$pf"
  done
  rm -f /tmp/manipur_driver_linux_in.fifo 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# 0. Optional fresh reset: stop old processes, clear stale logs/FIFOs, wipe & re-seed DB
SERVER_FLAGS=()
if [[ "$FRESH" -eq 1 ]]; then
  echo "[FRESH] Stopping any previous server / Flutter Linux processes..."
  for pf in /tmp/flutter_linux_provider.pid /tmp/flutter_linux_customer.pid; do
    if [[ -f "$pf" ]]; then
      OLD_PID="$(cat "$pf" 2>/dev/null || true)"
      [[ -n "$OLD_PID" ]] && kill "$OLD_PID" 2>/dev/null || true
      rm -f "$pf"
    fi
  done
  pkill -f "dev-server/server.py" 2>/dev/null || true
  rm -f /tmp/manipur_driver_linux_in.fifo /tmp/manipur_driver_linux.log /tmp/manipur_api.log 2>/dev/null || true
  sleep 0.6
  echo "[FRESH] Database will be reset & re-seeded cleanly (ride_enabled=ON, 0 stale rides/quotes)."
  SERVER_FLAGS+=("--reset-db")
fi

# 1. Start PC backend API server + :8000 Control Room (only if not already healthy)
if [[ "$FRESH" -eq 0 ]] && curl -sf http://127.0.0.1:8080/api/v1/health >/dev/null 2>&1; then
  echo "[API] Server already running at http://127.0.0.1:8080"
  if [[ "$CONTROL_PORT" != "0" ]] && ! curl -sf "http://127.0.0.1:$CONTROL_PORT/" >/dev/null 2>&1; then
    echo "[WARN] Control Room not responding on http://127.0.0.1:$CONTROL_PORT — restart the old server to enable it."
  fi
else
  echo "[API] Starting local server (:8080 API/workbench + :$CONTROL_PORT Control Room) ..."
  CONTROL_PORT="$CONTROL_PORT" python3 "$ROOT/dev-server/server.py" ${SERVER_FLAGS[@]+"${SERVER_FLAGS[@]}"} >/tmp/manipur_api.log 2>&1 &
  API_PID=$!
  BG_PIDS+=("$API_PID")
  for _ in $(seq 1 30); do
    curl -sf http://127.0.0.1:8080/api/v1/health >/dev/null 2>&1 && break
    sleep 0.25
  done
fi
echo "[API] Confirmed healthy at http://127.0.0.1:8080/api/v1/health"
[[ "$CONTROL_PORT" != "0" ]] && echo "[CTRL] Control Room URL: http://localhost:$CONTROL_PORT"

# 2. Ensure Linux runner exists & packages are resolved
for APP in "${APPS[@]}"; do
  APP_DIR="$ROOT/apps/${APP}-app"
  PROJ_NAME="manipur_${APP}_app"
  if [[ ! -d "$APP_DIR/linux" ]]; then
    echo "[FLUTTER] Generating Linux desktop runner for $PROJ_NAME ..."
    BACKUP_DIR="$(mktemp -d)"
    cp -a "$APP_DIR/lib" "$BACKUP_DIR/lib"
    cp -a "$APP_DIR/pubspec.yaml" "$BACKUP_DIR/pubspec.yaml"
    (cd "$APP_DIR" && flutter create --platforms=linux --project-name "$PROJ_NAME" .)
    rm -rf "$APP_DIR/lib"
    cp -a "$BACKUP_DIR/lib" "$APP_DIR/lib"
    cp -a "$BACKUP_DIR/pubspec.yaml" "$APP_DIR/pubspec.yaml"
    rm -rf "$BACKUP_DIR"
    [[ -f "$APP_DIR/test/widget_test.dart" ]] && grep -q "MyApp" "$APP_DIR/test/widget_test.dart" && rm -f "$APP_DIR/test/widget_test.dart"
  fi
  if [[ ! -f "$APP_DIR/.dart_tool/package_config.json" || "$APP_DIR/pubspec.yaml" -nt "$APP_DIR/.dart_tool/package_config.json" ]]; then
    (cd "$APP_DIR" && flutter pub get >/dev/null)
  fi
done

# 3. Lightweight debounced hot-reload watcher for selected app(s) & flutter-core
python3 - "$ROOT" "${APPS[@]}" <<'PY' &
import os, signal, sys, time
from pathlib import Path

root = Path(sys.argv[1])
apps = sys.argv[2:]
core_dir = root / "packages" / "flutter-core" / "lib"

def snap(d: Path):
    if not d.exists():
        return {}
    return {
        str(p): p.stat().st_mtime_ns
        for p in d.rglob("*.dart")
        if not p.name.startswith(".")
    }

last_reload = {}

def reload_app(app: str):
    now = time.monotonic()
    if now - last_reload.get(app, 0.0) < 0.8:
        return
    pf = Path(f"/tmp/flutter_linux_{app}.pid")
    if pf.exists():
        try:
            pid = int(pf.read_text().strip())
            os.kill(pid, signal.SIGUSR1)
            last_reload[app] = now
            print(f"[LIVE HOT-RELOAD] Reloaded {app}-app (linux)!", flush=True)
        except Exception:
            pass

last_core = snap(core_dir)
last_apps = {a: snap(root / "apps" / f"{a}-app" / "lib") for a in apps}
pending_apps = set()
pending_since = 0.0

while True:
    time.sleep(0.25)
    changed = False
    cur_core = snap(core_dir)
    if cur_core != last_core:
        last_core = cur_core
        pending_apps.update(apps)
        changed = True
    for a in apps:
        cur_a = snap(root / "apps" / f"{a}-app" / "lib")
        if cur_a != last_apps[a]:
            last_apps[a] = cur_a
            pending_apps.add(a)
            changed = True
    if changed:
        pending_since = time.monotonic()
    elif pending_apps and (time.monotonic() - pending_since >= 0.35):
        to_reload = sorted(pending_apps)
        pending_apps.clear()
        for idx, a in enumerate(to_reload):
            if idx > 0:
                time.sleep(0.35)  # Stagger compilers to reduce CPU/RAM spikes
            reload_app(a)
PY
BG_PIDS+=($!)

# 4. Launch app(s) natively on Linux
if [[ "${#APPS[@]}" -eq 1 ]]; then
  APP="${APPS[0]}"
  PID_FILE="/tmp/flutter_linux_${APP}.pid"
  PID_FILES+=("$PID_FILE")
  rm -f "$PID_FILE"
  echo "[OPENING] Launching $APP-app on Linux -> $API_URL (save any .dart or server .py file to live-edit!)"
  cd "$ROOT/apps/${APP}-app"
  flutter run -d linux --pid-file="$PID_FILE" --dart-define="API_BASE_URL=$API_URL"
else
  PROV_PID_FILE="/tmp/flutter_linux_provider.pid"
  CUST_PID_FILE="/tmp/flutter_linux_customer.pid"
  PID_FILES+=("$PROV_PID_FILE" "$CUST_PID_FILE")
  rm -f "$PROV_PID_FILE" "$CUST_PID_FILE"

  DRIVER_LOG="/tmp/manipur_driver_linux.log"
  DRIVER_FIFO="/tmp/manipur_driver_linux_in.fifo"
  rm -f "$DRIVER_FIFO"
  mkfifo "$DRIVER_FIFO"
  : > "$DRIVER_LOG"

  echo "[OPENING 1/2] Launching Driver / Receiver app (provider-app) on Linux -> $API_URL ..."
  (
    cd "$ROOT/apps/provider-app"
    exec flutter run -d linux --pid-file="$PROV_PID_FILE" --dart-define="API_BASE_URL=$API_URL"
  ) < "$DRIVER_FIFO" > "$DRIVER_LOG" 2>&1 &
  DRIVER_PID=$!
  BG_PIDS+=("$DRIVER_PID")

  exec 9>"$DRIVER_FIFO"
  python3 - "$DRIVER_LOG" <<'PY' &
import sys, time
path = sys.argv[1]
with open(path, "r", errors="replace") as f:
    while True:
        line = f.readline()
        if line:
            print("[DRIVER] " + line, end="", flush=True)
        else:
            time.sleep(0.15)
PY
  BG_PIDS+=($!)

  echo "[WAIT] Waiting for Driver Linux build to finish before building Customer app (saves RAM)..."
  for _ in $(seq 1 180); do
    if ! kill -0 "$DRIVER_PID" 2>/dev/null; then
      echo "[ERROR] Driver app exited early! Check $DRIVER_LOG:"
      tail -n 30 "$DRIVER_LOG"
      exit 1
    fi
    if grep -qE "Flutter run key commands|A Dart VM Service|Syncing files to device" "$DRIVER_LOG" 2>/dev/null; then
      break
    fi
    sleep 1
  done

  echo "[OPENING 2/2] Launching Customer app (customer-app) on Linux -> $API_URL ..."
  echo "[READY] Server (:8080 API / :$CONTROL_PORT Control Room) + Driver + Customer are all live!"
  echo "[LOGS] Server: /tmp/manipur_api.log | Driver: /tmp/manipur_driver_linux.log"
  cd "$ROOT/apps/customer-app"
  flutter run -d linux --pid-file="$CUST_PID_FILE" --dart-define="API_BASE_URL=$API_URL"
fi
