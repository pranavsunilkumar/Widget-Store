# Notebook Workflow (Widget Store)

Covers: notebook customization, Study Mode capture, and the Timeline / Unified Notes workspace.
Builds on what exists today: SQLite v2 (`notebooks`, `notes`), the "Send to Notebook" selection-menu capture (`CaptureSheet` + `NoteProcessor`), the overlay window, and the per-user cloud sync.

Wireframes are in the separate "Notebook Workflow wireframes" artifact. The Study Mode state diagram is in "Study Mode state machine".

---

## 0. The constraint that shapes Study Mode

**Android does not let a background app read the clipboard.** Since Android 10, only the app that currently has focus, or the default keyboard, can read it. A foreground service or an overlay does not change that. Android 12 and later also show the user a notice whenever an app reads clipboard data it didn't write. (Sources: [Android 10 restriction as quoted from the platform docs](https://stackoverflow.com/questions/73725886/how-to-know-whether-any-link-was-copied-even-when-the-app-is-closed), [Android 12 access notice](https://digitash.com/google/android/inspect-clipboard-contents-listeners-access-android-adb/). Content was rephrased for compliance with licensing restrictions.)

So "copy anywhere, and it is captured with no further action" cannot be done reliably without an Accessibility Service or being the user's keyboard. Both were ruled out earlier in this project for Play Store policy reasons, and I'd keep them out.

**What "silent" means in this design:** after the user confirms a notebook once, every capture is zero-confirmation. No sheet, no notebook question, no AI wait. The user's only action per clip is one of the lightweight triggers below.

| # | Capture channel | User action per clip | Needs clipboard access? | Status |
|---|---|---|---|---|
| C1 | Selection menu "Send to Notebook" | Select text, tap menu item | No (text arrives in the intent) | Exists; becomes silent in Study Mode |
| C2 | Share sheet | Share, pick Widget Market | No | Exists; becomes silent in Study Mode |
| C3 | Pill button "Capture clipboard" | Copy, tap the pill | Yes, via a transparent activity that has focus for about 300 ms | New |
| C4 | Return to the app | Open Widget Market | Yes (app is focused) | New: imports a changed clipboard once |
| C5 | Auto-capture every copy | None | Accessibility Service or keyboard | **Not in scope. Open question 1.** |

C1 is the primary channel because it needs no permission and does not trigger the Android 12 clipboard notice. C3 covers apps that don't offer the selection-menu item. Expect the system notice on C3 and C4. It can't be suppressed, and the UI should say so once.

---

## 1. End-to-end user flows

### Flow A: Customize a notebook
1. Notebooks list → tap **+** (new) or a notebook's **⋮ → Edit**.
2. **Edit notebook** opens with a live preview card at the top. Everything below changes the preview instantly.
3. Name → Theme (4 choices) → Texture (4 choices) → Cover.
4. Cover has three tabs:
   - **Library:** topic chips (Science, Math, History, Language…) over a thumbnail grid.
   - **My photos:** opens the system photo picker (`image_picker`, gallery; camera optional).
   - **Color:** a solid cover using the notebook accent color.
5. Tap **Save**. The change is written to SQLite first, the preview card updates everywhere, and a sync is scheduled. Footer reads "Saved on this device · syncing…", then "Synced".
6. **Discard** or Back with changes asks "Discard changes?".

Cover from "My photos": the image is resized to 1200 px on the long edge and saved as JPEG (q 75, about 150 KB) into the app's private folder, then referenced by id. It is never read from the gallery path again, so deleting the original photo doesn't break the cover.

### Flow B: Study Mode and silent capture
1. Notebooks list or the notebook header → **Study Mode**. From inside a notebook it is preselected, but still needs a confirm.
2. **Start Study Mode** sheet: choose a notebook (or **New notebook**), see permission status, then tap **Start in "Physics"**. The button stays disabled until a notebook is selected.
3. A pill appears over other apps: `● Physics · Study Mode · 0 clips · ⏸ ■`.
4. The user opens a browser or reader.
   - **Selects text → "Send to Notebook":** a toast shows "Saved to Physics · 13  Undo". No sheet, no questions.
   - **Copies text → taps the pill → "Capture clipboard":** a brief flash, a haptic tick, the pill count goes up.
5. Each clip is saved raw immediately. Summary and cleanup run in the background and never block capture.
6. The user can **Pause** (captures are ignored and the pill shows paused), **Switch** notebook (confirm required), or **Stop**.
7. **Stop** shows a session summary: clips captured, duration, skipped, summaries still pending. Buttons: **Open notebook**, **Read unified notes**.

### Flow C: Review in the workspace
1. Open a notebook. The header uses its theme, texture and cover. A segmented control switches **Timeline | Notes**. The choice is remembered per notebook.
2. **Timeline:** newest first, grouped by day and by Study Mode session. Tap a card to expand it (raw text, media, actions).
3. Switch to **Notes:** one reading page with headed sections and numbered source markers. Tap a marker to see when and where that sentence came from, with the original quote and **Open in timeline**.
4. If clips arrived since the page was built, a banner offers **Refresh**. The page never rewrites itself while the user is reading.
5. **Copy** or **Export** (Markdown or plain text through the share sheet). **Sources: on/off** includes or omits markers in the output.

---

## 2. Screens, components and states

### 2.1 Notebooks list (extends the existing screen)
- Card shows cover thumbnail with theme tint, name, clip count, last capture time, and a small sync dot.
- **Empty (no notebooks):** "Create your first notebook" with a button, plus a suggested starter (General, Science).
- **Study Mode running:** a banner at the top, "Study Mode on · Physics · 13 clips · Open".

### 2.2 Edit notebook
| Control | Behavior |
|---|---|
| Name | Required, max 60 characters. The existing case-insensitive unique rule applies and shows "You already have a notebook with this name". |
| Theme | Clean Light, Editorial, Tactical Dark/HUD, Warm Paper. See tokens below. |
| Texture | Plain, Ruled, Dot grid, Paper grain. Only drawn behind reading surfaces. |
| Accent | The existing `color`. Used for chips, markers, progress. |
| Cover | Library / My photos / Color, plus **Remove cover**. |
| Preview | Real notebook card plus a mini timeline snippet using the chosen theme. |

States: **Offline** (library tab shows only the bundled pack plus "Connect to see more"), **image too large or unreadable** (auto-resized; if it still fails, "Couldn't use that photo. Try another."), **saving**, **unsaved changes**.

### 2.3 Theme and texture tokens
| Theme | Background | Text | Accent | Type | Character |
|---|---|---|---|---|---|
| Clean Light | white | slate 900 | notebook color | system sans | quiet, high contrast |
| Editorial | warm off-white | near black | notebook color | serif headings, sans body | generous line height, rules between sections |
| Tactical Dark/HUD | near-black blue | pale blue-grey | cyan | monospace labels, sans body | 1 px outlines, corner brackets on cards |
| Warm Paper | cream | brown-black | terracotta | sans, slightly warm | soft shadows |

Textures: **Ruled** lines match the body line height. **Dot grid** has 24 px spacing. **Paper grain** is a small tiled image. All are drawn at low opacity and **never under text-heavy cards**. Text contrast stays at least 4.5:1, and a **Reading mode** toggle turns textures off. Unknown theme or texture ids from a newer app version fall back to Clean Light / Plain.

### 2.4 Study Mode start sheet
- Notebook list with radio selection, and **New notebook**.
- **No target selected yet:** Start is disabled with the hint "Choose a notebook to capture into".
- Toggles: **AI summaries** (defaults to the current AI setting; shows "clip text is sent to Gemini" when that provider is on).
- Status rows: Display over other apps (needed for the pill), Notifications, Usage access (optional, improves "source app").
- **Overlay permission missing:** a notification with Capture / Pause / Stop actions replaces the pill, with a "Allow the floating pill" link. Capture still works.

### 2.5 The pill (overlay)
| State | Look | Behavior |
|---|---|---|
| Active | dark pill, green dot, notebook, count | Auto-collapses to a dot after a few seconds; drag to move, snaps to the edge |
| Capturing | count ticks, green flash, haptic | About 400 ms |
| Duplicate | amber flash "Already captured" | Not saved |
| Skipped sensitive | amber "Skipped, looks sensitive" | Not saved; counted in the session summary |
| Paused | amber dot, dimmed, "Paused" | Captures ignored; **Resume** |
| Switching | list of notebooks | Needs **Confirm**; Cancel keeps the old target |
| Error | red dot with message | See edge cases (notebook deleted, permission revoked) |

Expanded panel: **Capture clipboard**, current notebook with **Switch**, **Pause**, **Stop**, **Undo last capture**, **Open notebook**. One line states the Android rule: "Copied something? Tap Capture. Android only lets the app in focus read the clipboard."

### 2.6 Notebook workspace (shell)
- Header: cover, name, theme applied, sync chip, overflow (Edit, Export, Delete).
- Segmented **Timeline | Notes**. Remembered per notebook.
- Floating **Study Mode** button (preselected notebook, still confirms).
- **Sync chip states:** Synced HH:MM, Syncing…, Pending (offline, will sync), Error (tap for the reason and **Retry**).

### 2.7 Timeline view
- Day headers and session groups: "Today · Study session · 42 min · 13 clips".
- Card (collapsed): time, source chip (app name, "Shared text", or "Clipboard"), two-line summary.
- Card (expanded): full summary, raw text, attached media, actions **Copy · Move · Hide from Notes · Delete**.
- Search and filters: text, source, date range, session.

| State | Behavior |
|---|---|
| Empty notebook | Illustration plus the three capture methods and a **Start Study Mode** button |
| Filtered, no results | "No clips match" with **Clear filters** |
| Summary pending | Shimmer lines; the raw text is already readable |
| Summary failed | Raw text shown, "Summary unavailable · Retry" |
| Delete | Removed with an Undo snackbar (tombstone, see section 3) |
| Loading older clips | Paged, 50 at a time |

### 2.8 Unified Notes view
- Title, "Arranged from 13 clips · updated 10:20", stale banner when newer clips exist.
- Sections with headings and flowing paragraphs. Each sentence carries a small numbered marker.
- Tap or long-press a marker: bottom sheet with source number, time, app, the original quote, **Open in timeline**, **Copy source**.
- Toolbar: Copy, Export, Sources on/off, text size (Aa).

| State | Behavior |
|---|---|
| 0 clips | "Nothing to read yet. Capture some text first." |
| 1 clip | Shown as is, no synthesis |
| Generating | Skeleton for the page; the structured offline draft appears at once so the user isn't stuck |
| Generation failed | Offline structured version plus "AI arrangement failed · Retry" |
| Stale | Banner with **Refresh**; the existing page stays |
| Offline | Last built page opens; **Refresh** is disabled with a reason |

### 2.9 Session summary (after Stop)
Clips captured, duration, skipped (duplicates and sensitive), summaries pending or failed, notebook link, **Read unified notes**.

---

## 3. Data and sync design

Principle: **local first.** Every action writes to SQLite and works offline. Sync only copies rows. Nothing waits on the network, including capture.

### 3.1 Local SQLite, migration v3 (additive only; steps 1 and 2 are never edited)
**`notebooks` adds:**
| Column | Type | Notes |
|---|---|---|
| `theme` | TEXT, default `clean_light` | `clean_light` \| `editorial` \| `tactical` \| `warm_paper` |
| `texture` | TEXT, default `plain` | `plain` \| `ruled` \| `dots` \| `grain` |
| `cover_type` | TEXT, default `none` | `none` \| `color` \| `library` \| `device` |
| `cover_ref` | TEXT NULL | library image id, media id, or color |
| `style_version` | INTEGER, default 1 | forward compatibility |
| `updated_at` | INTEGER | epoch ms; set on every edit |
| `deleted_at` | INTEGER NULL | tombstone |
| `view_mode` | TEXT, default `timeline` | last chosen view (local only) |

**`notes` adds:**
| Column | Type | Notes |
|---|---|---|
| `captured_via` | TEXT | `selection` \| `share` \| `clipboard` \| `manual` |
| `session_id` | TEXT NULL | Study Mode session |
| `source_label` | TEXT NULL | display name; existing `source_app` keeps the package id |
| `content_hash` | TEXT | hash of normalized `raw_text`, for duplicate detection |
| `summary_status` | TEXT | `none` \| `pending` \| `done` \| `failed` |
| `media_id` | TEXT NULL | attached image, if any |
| `in_notes` | INTEGER, default 1 | 0 = hidden from the unified view |
| `updated_at`, `deleted_at` | INTEGER | as above |

Existing columns stay: `raw_text`, `content`, `summary`, `title`, `created_at`.

**New tables:**
- `study_sessions(id, notebook_id, started_at, ended_at, clip_count, skipped_count, state)`
- `media(id, kind, mime, local_path, width, height, bytes, updated_at, remote_synced INTEGER)`
- `notebook_digest(notebook_id PK, body_md, sections_json, refs_json, based_on_hash, generator, generated_at, status)`

### 3.2 Capture pipeline (what happens to one clip)
1. **Gate (synchronous, under 50 ms):** Study Mode active and not paused; text length at least 3 characters (very long text is truncated to 20k with a flag); not flagged sensitive; hash not seen in this notebook in the last 10 minutes.
2. **Save:** insert the note with `summary_status = pending`, a heuristic title, the raw text, `captured_via`, `session_id`, and the time. Increment the pill count. Done.
3. **Enrich (background queue, one at a time):** `NoteProcessor` with `autoRoute = false`, because the target is fixed. It fills `title`, `summary`, `content` and sets `summary_status`. On failure it keeps the offline result and marks `failed`.
4. **Source app (best effort):** from the intent for C1 and C2; for C3 and C4, the last foreground app via Usage access, which the app already uses for the cricket timer. If unknown, the label is "Clipboard".

Clips flagged sensitive by Android (API 33+) and clips that look like one-time codes or card numbers are never saved. This matters because Study Mode captures without asking.

### 3.3 Cloud sync, and a required change to what exists
**Current behavior, stated plainly:** the sync I built pushes a full snapshot, and a pull only adds rows that are missing locally. That means an edit made on one device (a new theme, a renamed notebook) will **never** replace the older copy on another device. It also has no way to represent "this was deleted on purpose".

For this feature the contract becomes:
- **Last write wins per row**, using `updated_at`. A pull replaces a local row only when the cloud row is newer.
- **Tombstones:** delete = set `deleted_at` and keep the row for 30 days, so deletes propagate and can't be resurrected by a stale device.
- **Push sends changed rows** (`updated_at` > last successful push) in the first step. A `since` cursor can follow later. The "pull before push" safeguard stays.
- **Server tables** get the new columns. New: `sync_media`, `sync_digests`, `sync_study_sessions`.
- **Media travels separately**, not inside notebook rows: `PUT /api/media/{id}` then `GET /api/media/{id}`. A notebook row only holds `cover_ref`. A device that lacks the file downloads it lazily and shows the theme color meanwhile.
- **Library covers** are referenced by id. The bundled pack works offline. A fetched pack comes from `GET /api/covers` (id, topic, url, credit, license) and is cached on the device. Use CC0 or equivalently licensed images only, and show credits.

Example payloads:

```json
// notebook
{ "id": "nb-7f3", "name": "Physics", "color": 4281000000, "icon_key": "science",
  "theme": "editorial", "texture": "dots", "cover_type": "library", "cover_ref": "lib/science-03",
  "style_version": 1, "created_at": 1796186000000, "updated_at": 1796189000000, "deleted_at": null }

// note (clip)
{ "id": "n-91c", "notebook_id": "nb-7f3", "session_id": "ss-12",
  "raw_text": "An object at rest remains at rest…", "title": "Newton's first law",
  "summary": "A body stays at rest or in uniform motion unless a net force acts.",
  "summary_status": "done", "content": "## Inertia\n…",
  "source_app": "com.android.chrome", "source_label": "Chrome", "captured_via": "selection",
  "media_id": null, "in_notes": true, "created_at": 1796187720000, "updated_at": 1796187735000, "deleted_at": null }
```

Sync state shown to the user comes from the data, not a separate field: a notebook is **pending** when any of its rows has `updated_at` newer than the last successful push, **error** when the last attempt failed, otherwise **synced**.

### 3.4 Unified view: ordering and synthesis
Source of truth is always the clips. The unified page is a **derived cache** and can be rebuilt at any time.

**Input:** clips with `in_notes = 1` and not deleted, ordered by `created_at`.

**AI path (when configured):** one structured request listing the numbered clips, returning sections with headings and paragraphs, each paragraph naming the clip numbers it draws on.
- Rules in the prompt: add no facts; keep numbers, formulas and quotes verbatim; every sentence cites at least one clip.
- **Validation after the response:** all cited numbers must exist. Any clip not cited anywhere is appended unchanged under "Other notes". This guarantees no clip silently disappears.
- Long notebooks are processed in chunks of about 40 clips, then the section list is merged.

**Offline path:** clips are grouped by shared key terms (the existing keyword and entity logic), and a new section also starts after a 30-minute gap. Sections get a heading from the most frequent term. Paragraphs are the cleaned clip text joined in time order. This is organized, but it is **not** true synthesis. The UI says "Basic arrangement (no AI)".

**Storage:** `body_md` uses footnote markers (`[^3]`). `refs_json` maps `[{ "n": 3, "note_id": "n-91c" }]`. Attribution (time, source) is looked up from the note at tap time, so a changed source label never leaves the page stale.

**When it rebuilds:** only when the user opens Notes with new clips, or taps **Refresh**. Never while reading. It is skipped if `based_on_hash` (hash of included note ids and their `updated_at`) still matches.

**Sync:** the digest row syncs as a cache. If two devices differ, the one whose `based_on_hash` matches the current clips wins, otherwise it is rebuilt. It is read-only in this version. Editing it would require a separate "user edited" copy, which is deliberately left out.

---

## 4. Edge cases
| Situation | Behavior |
|---|---|
| Phone's battery manager kills the overlay service (common on Realme/ColorOS) | Detect on app open; session becomes **Interrupted**; banner "Study Mode stopped. Resume?". First-run tip links to the battery-optimization setting. |
| Selected notebook deleted during a session | Pill turns red "Notebook deleted"; captures pause; user picks another or stops. Nothing is lost. |
| Notebook renamed mid-session | Pill updates on next tick; capture continues. |
| Same text copied twice | Second one ignored with an amber "Already captured". |
| Very large copy | Truncated to 20k characters, flagged "Truncated". |
| Copy from a password manager or one-time code | Not captured; counted as skipped. |
| Overlay permission revoked mid-session | Falls back to the notification controls and says so. |
| No network | Capture, review and customization all work. Summaries use the offline fallback. Sync shows Pending. |
| Two devices edit the same notebook style | Newest `updated_at` wins; the older edit is overwritten. |
| Delete on one device, stale second device | Tombstone wins; the item is not resurrected. |
| App process killed during a session | Session recovered from `study_sessions` on next open as Interrupted. |
| Android clipboard notice appears on C3/C4 | Explained once in the start sheet: "Android shows a notice when an app reads the clipboard." |

---

## 5. Suggested build order
1. **Data and sync foundation:** migration v3, `updated_at` last-write-wins, tombstones, server columns. Everything else depends on this.
2. **Customization:** editor, themes, textures, bundled cover pack, device photo covers with media upload.
3. **Study Mode:** sessions, silent C1/C2, the pill, C3 transparent capture activity, notification fallback, session summary.
4. **Workspace:** Timeline, then Unified Notes (offline arrangement first, AI second).
5. **Fetched cover library** (`/api/covers`).

---

## 6. Open questions (with the default I'd use)
1. **True auto-capture of every copy** would need an Accessibility Service or a custom keyboard. **Default:** no. Use the lightweight triggers in section 0, which are Play-safe.
2. **Should the unified page be editable?** **Default:** read-only with Regenerate.
3. **Cover images:** where should the fetched library come from? **Default:** about 20 bundled CC0 images plus a simple backend list later.
4. **Privacy of AI use:** Study Mode can send many clips to Gemini. **Default:** follows your current AI setting, with the choice shown at Study Mode start. A local Ollama model avoids sending anything out.
5. **Export formats:** **Default:** Markdown and plain text first; PDF later.
6. **Theme scope:** **Default:** a notebook's theme applies only to that notebook's screens, not the whole app.
