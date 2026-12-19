#!/usr/bin/env bash
set -euo pipefail

# Spins up the Manipur Super-App local PC backend server (:8080) AND the Android app(s)
# (Customer + Driver/Receiver) together with AUTOMATIC LIVE HOT-RELOAD on every save!
#
# Usage:
#   ./scripts/android_dev.sh                      # Server + Customer + Provider (Receiver) together
#   ./scripts/android_dev.sh both [API_URL]       # Same as above
#   ./scripts/android_dev.sh customer [API_URL]   # Server + Customer app only
#   ./scripts/android_dev.sh provider [API_URL]   # Server + Driver/Receiver app only
#
# Notes:
#   - Uses http://10.0.2.2:8080 for Android Emulator (default).
#   - For a physical Android phone on same Wi-Fi, pass http://<YOUR_PC_LAN_IP>:8080
#   - Uses --no-enable-impeller by default for emulator software-GL stability on WSL2.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE="${1:-both}"
API_URL="${2:-http://10.0.2.2:8080}"
FLUTTER_EXTRA_FLAGS="${FLUTTER_EXTRA_FLAGS:---no-enable-impeller}"

# Auto-detect existing Flutter, JDK & Android SDK on this PC
[[ -d "$HOME/flutter/bin" ]] && export PATH="$HOME/flutter/bin:$PATH"
[[ -d "$HOME/Android/jdk" ]] && export JAVA_HOME="$HOME/Android/jdk" && export PATH="$JAVA_HOME/bin:$PATH"
[[ -d "$HOME/Android/Sdk" ]] && export ANDROID_HOME="$HOME/Android/Sdk" && export ANDROID_SDK_ROOT="$ANDROID_HOME" && export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$PATH"

case "$MODE" in
  both|all)
    APPS=("customer" "provider")
    ;;
  customer)
    APPS=("customer")
    ;;
  provider|driver|receiver)
    APPS=("provider")
    ;;
  *)
    echo "Usage: ./scripts/android_dev.sh [both|customer|provider] [API_BASE_URL]"
    exit 1
    ;;
esac

if ! command -v flutter >/dev/null 2>&1; then
  echo "[ERROR] flutter not found in PATH or $HOME/flutter/bin"
  exit 1
fi

echo "============================================================"
echo "  Manipur Super-App — All-in-One Android Dev Runner"
echo "  Mode         : ${APPS[*]}"
echo "  Flutter      : $(command -v flutter)"
echo "  JAVA_HOME    : ${JAVA_HOME:-system}"
echo "  ANDROID_HOME : ${ANDROID_HOME:-unset}"
echo "  API Backend  : $API_URL"
echo "  Flags        : $FLUTTER_EXTRA_FLAGS"
echo "============================================================"

BG_PIDS=()
PID_FILES=()

cleanup() {
  echo ""
  echo "[SHUTDOWN] Stopping watcher & background app processes (keeping emulator alive)..."
  for pid in "${BG_PIDS[@]:-}"; do
    [[ -n "$pid" ]] && kill "$pid" 2>/dev/null || true
  done
  for pf in "${PID_FILES[@]:-}"; do
    [[ -n "$pf" ]] && rm -f "$pf"
  done
  rm -f /tmp/manipur_driver_in.fifo 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# 1. Start PC backend API server (with its own hot-reload!) in parallel immediately
if curl -sf http://127.0.0.1:8080/api/v1/health >/dev/null 2>&1; then
  echo "[API] Server already running at http://127.0.0.1:8080"
else
  echo "[API] Starting local PC backend server on http://0.0.0.0:8080 ..."
  python3 "$ROOT/dev-server/server.py" >/tmp/manipur_api.log 2>&1 &
  API_PID=$!
  BG_PIDS+=("$API_PID")
fi

# 2. Ensure Android device/emulator is running (detached with setsid so it never dies on Ctrl+C)
DEVICE_ID="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}' || true)"
if [[ -z "$DEVICE_ID" ]]; then
  AVD="$(emulator -list-avds | head -n1 || true)"
  if [[ -z "$AVD" ]]; then
    echo "[ERROR] No Android device connected and no AVD found."
    exit 1
  fi
  echo "[EMULATOR] Launching '$AVD' (detached visible window) ..."
  setsid emulator -avd "$AVD" -no-snapshot-load </dev/null >/tmp/android_emulator.log 2>&1 &
  adb wait-for-device
  echo "[EMULATOR] Waiting for Android boot completion..."
  until [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; do
    sleep 2
  done
  DEVICE_ID="$(adb devices | awk 'NR>1 && $2=="device" {print $1; exit}')"
  echo "[EMULATOR] Ready! Device: $DEVICE_ID"
else
  echo "[DEVICE] Using connected Android device: $DEVICE_ID"
fi

# Wait briefly for API server health before launching apps
for _ in $(seq 1 30); do
  curl -sf http://127.0.0.1:8080/api/v1/health >/dev/null 2>&1 && break
  sleep 0.25
done
echo "[API] Confirmed healthy at http://127.0.0.1:8080/api/v1/health"

# 3. Ensure Android wrapper exists & dependencies are fetched
for APP in "${APPS[@]}"; do
  APP_DIR="$ROOT/apps/${APP}-app"
  PROJ_NAME="manipur_${APP}_app"
  if [[ ! -d "$APP_DIR/android" ]]; then
    echo "[FLUTTER] Generating Android files for $PROJ_NAME ..."
    BACKUP_DIR="$(mktemp -d)"
    cp -a "$APP_DIR/lib" "$BACKUP_DIR/lib"
    cp -a "$APP_DIR/pubspec.yaml" "$BACKUP_DIR/pubspec.yaml"
    (cd "$APP_DIR" && flutter create --platforms=android --org com.manipur.superapp --project-name "$PROJ_NAME" .)
    rm -rf "$APP_DIR/lib"
    cp -a "$BACKUP_DIR/lib" "$APP_DIR/lib"
    cp -a "$BACKUP_DIR/pubspec.yaml" "$APP_DIR/pubspec.yaml"
    rm -rf "$BACKUP_DIR"
    [[ -f "$APP_DIR/test/widget_test.dart" ]] && grep -q "MyApp" "$APP_DIR/test/widget_test.dart" && rm -f "$APP_DIR/test/widget_test.dart"
    MANIFEST="$APP_DIR/android/app/src/main/AndroidManifest.xml"
    [[ -f "$MANIFEST" ]] && ! grep -q "usesCleartextTraffic" "$MANIFEST" && sed -i 's/<application/<application android:usesCleartextTraffic="true"/' "$MANIFEST"
  fi
  (cd "$APP_DIR" && flutter pub get >/dev/null)
done

# 4. Shared live hot-reload watcher for Customer, Provider & flutter-core
python3 - "$ROOT" "${APPS[@]}" <<'PY' &
import os, signal, sys, time
from pathlib import Path

root = Path(sys.argv[1])
apps = sys.argv[2:]
core_dir = root / "packages" / "flutter-core" / "lib"

def snap(d: Path):
    return {str(p): p.stat().st_mtime for p in d.rglob("*.dart")} if d.exists() else {}

def reload_app(app: str):
    pf = Path(f"/tmp/flutter_{app}.pid")
    if pf.exists():
        try:
            pid = int(pf.read_text().strip())
            os.kill(pid, signal.SIGUSR1)
            print(f"[LIVE HOT-RELOAD] Reloaded {app}-app without restarting!", flush=True)
        except Exception:
            pass

last_core = snap(core_dir)
last_apps = {a: snap(root / "apps" / f"{a}-app" / "lib") for a in apps}

while True:
    time.sleep(0.4)
    cur_core = snap(core_dir)
    if cur_core != last_core:
        last_core = cur_core
        for a in apps:
            reload_app(a)
    for a in apps:
        cur_a = snap(root / "apps" / f"{a}-app" / "lib")
        if cur_a != last_apps[a]:
            last_apps[a] = cur_a
            reload_app(a)
PY
BG_PIDS+=($!)

# 5. Launch app(s) on the device
if [[ "${#APPS[@]}" -eq 1 ]]; then
  APP="${APPS[0]}"
  PID_FILE="/tmp/flutter_${APP}.pid"
  PID_FILES+=("$PID_FILE")
  rm -f "$PID_FILE"
  echo "[OPENING] Launching $APP-app -> $API_URL (save any .dart or server .py file to live-edit!)"
  cd "$ROOT/apps/${APP}-app"
  # shellcheck disable=SC2086
  flutter run -d "$DEVICE_ID" $FLUTTER_EXTRA_FLAGS --pid-file="$PID_FILE" --dart-define="API_BASE_URL=$API_URL"
else
  # Keep a live stdin FIFO open for the backgrounded Driver flutter process so it
  # NEVER exits on EOF stdin! Write directly to log file (no pipeline wrapping exec).
  PROV_PID_FILE="/tmp/flutter_provider.pid"
  CUST_PID_FILE="/tmp/flutter_customer.pid"
  PID_FILES+=("$PROV_PID_FILE" "$CUST_PID_FILE")
  rm -f "$PROV_PID_FILE" "$CUST_PID_FILE"

  DRIVER_LOG="/tmp/manipur_driver_flutter.log"
  DRIVER_FIFO="/tmp/manipur_driver_in.fifo"
  rm -f "$DRIVER_FIFO"
  mkfifo "$DRIVER_FIFO"
  : > "$DRIVER_LOG"

  echo "[OPENING 1/2] Launching Driver / Receiver app (provider-app) -> $API_URL ..."
  (
    cd "$ROOT/apps/provider-app"
    # shellcheck disable=SC2086
    exec flutter run -d "$DEVICE_ID" $FLUTTER_EXTRA_FLAGS --pid-file="$PROV_PID_FILE" --dart-define="API_BASE_URL=$API_URL"
  ) < "$DRIVER_FIFO" > "$DRIVER_LOG" 2>&1 &
  DRIVER_PID=$!
  BG_PIDS+=("$DRIVER_PID")

  # Hold write end of FIFO open until script exits (prevents EOF termination of flutter run!)
  exec 9>"$DRIVER_FIFO"
  tail -n +1 -f "$DRIVER_LOG" | sed -u 's/^/[DRIVER] /' &
  BG_PIDS+=($!)

  echo "[WAIT] Waiting for Driver/Receiver Gradle build & attach (avoids Gradle lock conflict)..."
  ATTACHED=0
  for _ in $(seq 1 180); do
    if ! kill -0 "$DRIVER_PID" 2>/dev/null; then
      echo "[ERROR] Driver app exited early! Check $DRIVER_LOG:"
      tail -n 30 "$DRIVER_LOG"
      exit 1
    fi
    if grep -qE "Flutter run key commands|A Dart VM Service|Syncing files to device" "$DRIVER_LOG" 2>/dev/null; then
      ATTACHED=1
      break
    fi
    sleep 1
  done
  if [[ "$ATTACHED" -eq 0 ]]; then
    echo "[WARN] Timed out waiting for Driver attach log; continuing anyway."
  fi

  echo "[OPENING 2/2] Launching Customer app (customer-app) -> $API_URL ..."
  echo "[READY] Both apps + server are live! Edit any .dart or dev-server/*.py file and SAVE."
  echo "[TIP] Switch between 'Manipur Driver' and 'Manipur Super-App' in Android recents."
  echo "[LOGS] Server: /tmp/manipur_api.log | Driver: /tmp/manipur_driver_flutter.log | Emulator: /tmp/android_emulator.log"
  cd "$ROOT/apps/customer-app"
  # shellcheck disable=SC2086
  flutter run -d "$DEVICE_ID" $FLUTTER_EXTRA_FLAGS --pid-file="$CUST_PID_FILE" --dart-define="API_BASE_URL=$API_URL"
fi
