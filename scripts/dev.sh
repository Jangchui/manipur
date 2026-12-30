#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CMD="${1:-both}"
PORT="${PORT:-8080}"

case "$CMD" in
  fresh|clean)
    shift || true
    exec "$ROOT/scripts/linux_dev.sh" both --fresh "$@"
    ;;
  both|all|linux|desktop)
    shift || true
    exec "$ROOT/scripts/linux_dev.sh" both "$@"
    ;;
  customer)
    shift || true
    exec "$ROOT/scripts/linux_dev.sh" customer "$@"
    ;;
  provider|driver|receiver)
    shift || true
    exec "$ROOT/scripts/linux_dev.sh" provider "$@"
    ;;
  provider2|merchant|restaurant)
    shift || true
    exec "$ROOT/scripts/linux_dev.sh" provider2 "$@"
    ;;
  provider3|courier|parcel)
    shift || true
    exec "$ROOT/scripts/linux_dev.sh" provider3 "$@"
    ;;
  android|app|android-both)
    shift || true
    exec "$ROOT/scripts/android_dev.sh" both "$@"
    ;;
  android-customer)
    shift || true
    exec "$ROOT/scripts/android_dev.sh" customer "$@"
    ;;
  android-provider)
    shift || true
    exec "$ROOT/scripts/android_dev.sh" provider "$@"
    ;;
  start|server)
    exec python3 "$ROOT/dev-server/server.py"
    ;;
  reset)
    exec python3 "$ROOT/dev-server/server.py" --reset-db
    ;;
  test)
    exec python3 "$ROOT/scripts/test_api.py" "http://127.0.0.1:$PORT"
    ;;
  test-iso)
    exec python3 "$ROOT/scripts/test_backend_isolated.py"
    ;;
  test-tax)
    exec python3 "$ROOT/scripts/test_tax_matrix.py"
    ;;
  watch)
    exec python3 "$ROOT/scripts/watch_and_test.py" "http://127.0.0.1:$PORT"
    ;;
  *)
    echo "Usage: ./scripts/dev.sh [fresh|both|linux|customer|provider|provider2|provider3|android|android-customer|android-provider|server|reset|test|test-iso|test-tax|watch]"
    exit 1
    ;;
esac
