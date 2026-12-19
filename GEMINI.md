# Workspace Rules

## Low-Memory Machine Constraints (~7.6 GiB RAM)

- **Do NOT launch the Android emulator** (`emulator -avd ...` or `./scripts/android_dev.sh` / `./scripts/dev.sh android*`) unless the user explicitly asks to test on Android/emulator.
- **Default to lightweight testing:**
  - Headless first: `flutter analyze`, `flutter test`, and `./scripts/dev.sh test` (`scripts/test_api.py`).
  - UI testing: use the native Linux desktop runner (`./scripts/dev.sh` or `./scripts/linux_dev.sh customer|provider`), which avoids the emulator, Gradle, and JVM.
- **Run one app/build at a time.** Never run concurrent `flutter run` or Gradle builds for `customer-app` and `provider-app`.
- **Clean up background processes.** Do not leave detached emulators, watchers, or dev servers running after a task finishes; stop anything you started.
- **Before heavy builds**, check `free -h` if memory pressure is a concern.
- **Project root:** Build files directly inside `/home/jpan/manipur`; do not create a nested wrapper folder for the project.

## Live Hot-Reload Dev Server

- **Assume `dev-server` is already live.** Put backend changes in hot-reloadable files (`dev-server/config.py`, `dev-server/db.py`, `dev-server/handlers.py`, `dev-server/public/index.html`, `dev-server/public/control.html`) rather than `dev-server/server.py`, so changes apply automatically with zero restart.
- Avoid asking the user to restart the server unless a change literally cannot hot-reload (e.g., socket/port binding).
