---
inclusion: always
---
# Project context (handoff from earlier sessions)

Project moved from `D:\ai-projects\mobile-app` to `D:\6-ai-projects\mobile-app`. Old chat history is not importable; this file replaces it. GitHub: `pranavsunilkumar/Widget-Store` (branch `main`).

## What it is
Flutter Android app "Widget Market" (package `com.pranav.widget_market`). Marketplace of configurable built-in widget types (not downloaded code): reminders, cricket focus timer, text-notebook capture, micro-goal checklist. Floating overlay, local-first SQLite, optional cloud sync to a FastAPI + PostgreSQL backend. Distribution: own device / portfolio, Play Store rules preferred but can be bypassed if needed.

## Stack and layout
- Flutter 3.47 at `C:\src\flutter` (not on PATH; use full path). Android Studio SDK + JBR 21. Provider for state, sqflite (schema version 2), flutter_overlay_window, flutter_local_notifications, flutter_secure_storage, image_picker.
- `lib/models`, `lib/data` (db, repositories, seed catalog), `lib/state`, `lib/services` (auth, profile, cloud_sync, reminders, note_processor, ai_settings), `lib/ui`, `lib/overlay`.
- `packages/device_bridge`: local Android plugin (Kotlin) with usage stats, installed-app list, FocusMonitorService (cricket score, wickets, All Out alarm), home-screen widget, boot receiver.
- `android/.../CaptureActivity`: "Send to Notebook" via PROCESS_TEXT and share intent, transparent, Dart entry `captureMain`. Overlay entry `overlayMain`.
- `backend/`: FastAPI + SQLAlchemy. Auth (JWT, 7-day tokens), `/api/me` profile, `/api/sync/push|pull` into per-user `sync_notebooks`, `sync_notes`, `sync_widgets`. Migration adds profile columns on startup.

## Key behavior
- Cricket timer: 300 runs/day, 1 min in tracked app = 1 run, wickets for opening tracked apps in study hours, resets at midnight, All Out alarm at 0.
- Marketplace is local only (API marketplace repo/factory files are unused).
- Cloud sync: pull first, then push (mirror). Push after 2 s debounce and every 30 s. Local wins on conflicts. Never pushes before a successful pull. Logout flushes, then wipes local data; login restores from the server. "Continue without an account" = guest mode, no sync.
- Capture routing: Gemini or Ollama (configurable, key in secure storage) with an offline keyword fallback.

## Run
- Backend: `python -m uvicorn main:app --host 127.0.0.1 --port 8000` in `backend/` (needs PostgreSQL from `backend/.env`, which is git-ignored).
- Phone over USB: `adb reverse tcp:8000 tcp:8000` (repeat after every replug). adb is at `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe`.
- Install over existing app with `adb install -r` (keeps data). Do not use `flutter install` (may uninstall on signature mismatch). Do not uninstall without asking.
- Kotlin incremental compile is disabled in `android/gradle.properties` (project and pub cache on different drives).

## Known issues / open items
- `backend/.env` was committed earlier (commit 12efeca); now untracked but still in git history. DB password and SECRET_KEY must be rotated.
- Emulator once crashed with ForegroundServiceStartNotAllowedException in FocusMonitorService; not fixed.
- Overlay bubble size: resizeOverlay throws MissingPluginException during pre-warm; fix applied, not verified.
- `test/widget_test.dart` references a missing `MyApp`; `backend/test_backend.py` uses the old sync format.
- Chat exports contain secrets; never commit them.

## Pending design (not built)
See `docs/notebook-workflow-design.md`: notebook themes/textures/covers, Study Mode (silent capture via selection menu/share; clipboard needs focus on Android 10+), Timeline and Unified Notes views, sync v2 (per-row updated_at, last-write-wins, tombstones). Awaiting answers on: capture strictness, read-only unified notes, cover image source, Gemini vs Ollama default.
