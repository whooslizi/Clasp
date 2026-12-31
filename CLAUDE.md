# Clasp: developer and agent notes

Clasp is a KOReader plugin that puts a PIN lock screen over KOReader. User-facing behavior lives in [docs.md](docs.md); read it there instead of duplicating it here. This file covers how the code is built and the rules for working on it.

## Architecture

```
clasp.koplugin/
  _meta.lua        plugin metadata (name "clasp", fullname "Clasp", version)
  main.lua         plugin entry: settings, menu, PIN dialogs, triggers, lock()
  lockscreen.lua   full-screen keypad widget; swallows all input; cooldown constants at the top
  pinstore.lua     random salt, salted SHA-256, PIN validation (4 to 12 digits)
  matcher.lua      pure Lua: exact, suffix and substring matching on hashes
  confirm.lua      pure Lua: rolling 32-digit buffer and Manual/Auto decisions
  updater.lua      version comparison (pure) and the GitHub latest-release request
spec/
  run.lua          plain Lua test runner
  *_spec.lua       tests for matcher.lua, confirm.lua and updater.isNewer
.github/workflows/release.yml   test, zip and release on push to eoleun
```

- `matcher.lua` and `confirm.lua` must not require any KOReader module. The hash function is passed in, so tests use a stand-in. `updater.lua` requires its network modules inside `fetchLatest` for the same reason.
- `Updater.REPO` is the GitHub `owner/name` the update check asks. Change it if the repo is renamed; LuaSocket may not follow GitHub's redirect.
- `main.lua` keeps the settings object, the active lock and the open PIN dialog at module level. ReaderUI and FileManager each create their own `Clasp` instance, and all of them must see one lock.
- Plugin modules are found through the plugin folder that `frontend/pluginloader.lua` puts on `package.path` while loading. The names `matcher`, `confirm`, `pinstore` and `lockscreen` do not clash with KOReader core modules.

## KOReader APIs used

| API | Used for | Source |
|---|---|---|
| `WidgetContainer:extend`, `self.ui.menu:registerToMainMenu`, `sorting_hint = "more_tools"` | plugin and menu entry | `plugins/hello.koplugin/main.lua`, `frontend/ui/elements/reader_menu_order.lua` |
| `onSuspend` / `onResume` (broadcast events) | cover and power-button trigger | `frontend/device/generic/device.lua` (`_beforeSuspend`, `_afterResume`) |
| `UIManager.event_hook:registerWidget("InputEvent", self)`, `onInputEvent` | idle timer reset | `plugins/autosuspend.koplugin/main.lua`, `frontend/ui/hook_container.lua` |
| `UIManager:getElapsedTimeSinceBoot`, `time.to_number`, `UIManager:scheduleIn` / `unschedule` | idle timer | `plugins/autosuspend.koplugin/main.lua`, `frontend/ui/time.lua` |
| `UIManager:show` / `close` with `"full"`, `UIManager:setDirty(widget, fn)` with `"fast"` | e-ink refresh | `frontend/ui/uimanager.lua` |
| `modal = true` and `handleEvent` returning `true` | block all input below the lock | `frontend/ui/widget/screensaverlockwidget.lua`, `UIManager:sendEvent` in `frontend/ui/uimanager.lua` |
| `UIManager:isWidgetShown` | "is a PIN dialog open" | `frontend/ui/uimanager.lua` |
| `InputContainer`, `ButtonTable` (with `icon`), `TextWidget`, `FrameContainer`, `CenterContainer`, `VerticalGroup` | lock screen layout | `frontend/ui/widget/` |
| `Screen.bb:copy()`, `bb:blitFrom`, `bb:paintRect` | sleep-screen wallpaper behind the keypad | `frontend/ui/screensaver.lua` (`bb_copy`), koreader-base `ffi/blitbuffer.lua` |
| Icons `check` and `chevron.left` (no backspace icon exists) | confirm and backspace keys | `resources/icons/mdlight/` |
| `InputDialog` (`input_type = "number"`, `text_type = "password"`), `SpinWidget`, `InfoMessage` | PIN entry, idle minutes, notices | `frontend/ui/widget/` |
| `LuaSettings:open`, `DataStorage:getSettingsDir()` | settings file | `frontend/luasettings.lua`, `datastorage.lua`, `plugins/autostandby.koplugin/main.lua` |
| `require("ffi/sha2").sha256`, `.bin_to_hex` | hashing | koreader-base `ffi/sha2.lua` |
| `NetworkMgr:runWhenOnline` | turn on Wi-Fi before the update check | `frontend/ui/network/manager.lua` |
| `socket.http` with `ltn12` sink, `socketutil:set_timeout`, `rapidjson.decode` | GitHub releases API and zip download | `plugins/exporter.koplugin/base.lua`, `frontend/socketutil.lua` |
| `Archiver.Reader` (`open`, `iterate`, `extractToPath`), `ffi/util.purgeDir` | unpack and clean up the update | koreader-base `ffi/archiver.lua`, `ffi/util.lua` |
| `ConfirmBox`, `UIManager:askForRestart` | install prompt and restart | `frontend/ui/widget/confirmbox.lua`, `frontend/ui/uimanager.lua` |
| `lfs.attributes(file, "mode")` | first-run detection | `frontend/luasettings.lua` |
| `ges_events.Swipe` with `GestureRange`, `Device:getPowerDevice()` (`frontlightIntensity`, `setIntensity`, `turnOffFrontlight`, `updateResumeFrontlightState`), `Device:hasFrontlight()` | swipe brightness on the lock screen | `frontend/ui/widget/screensaverlockwidget.lua`, `frontend/device/devicelistener.lua`, `frontend/device/generic/powerd.lua` |
| `Device:hasFrontlight()`, `powerd:isFrontlightOn`, `turnOffFrontlight`, `turnOnFrontlight` | frontlight off across suspend, restored on resume | `frontend/device/generic/powerd.lua`, `frontend/device/kobo/powerd.lua` (`beforeSuspend`, `_suspendFrontlight`, `_resumeFrontlight`), `frontend/device/kindle/powerd.lua` (`beforeSuspend` leaves it on) |
| `Device:hasBattery()`, `powerd:getCapacity`, `isCharging`, `isCharged`, `getBatterySymbol`, font `ffont` | battery line on the lock screen | `frontend/device/generic/powerd.lua`, `frontend/apps/reader/modules/readerfooter.lua` |
| `Device:isTouchDevice()` | disable the plugin without a touchscreen | `frontend/device/generic/device.lua` |

## Settings

All in `koreader/settings/clasp.lua` (`DataStorage:getSettingsDir() .. "/clasp.lua"`). Deleting the file resets Clasp, and the next start asks for a new PIN.

| Key | Meaning | Default |
|---|---|---|
| `salt` | 32 hex chars, from `/dev/urandom` (falls back to `math.random`) | unset |
| `hash` | `sha256(salt .. pin)`, hex | unset; no hash means no lock |
| `pin_length` | digits in the PIN, needed for window matching | unset |
| `lock_on_suspend` | lock on wake after cover or power button | `true` (nil counts as true) |
| `frontlight_off_on_suspend` | turn the frontlight off while asleep, back on on wake | `true` (nil counts as true) |
| `set_time` | idle lock in minutes, `0` = off | `0` |
| `lockgate` | substring unlock | `false` |
| `confirm_mode` | `"manual"` or `"auto"` | `"manual"` |
| `keypad_size` | `"small"`, `"medium"` or `"large"` (share of the short side in `LockScreen.SIZES`) | `"medium"` |

## Testing

- Unit tests: `lua spec/run.lua` from the repo root. Any Lua 5.1 or later works; CI uses `lua5.1`. Exit code is non-zero on failure.
- Lint: `luacheck --std luajit --no-max-line-length clasp.koplugin spec`.
- `pinstore.lua` is not unit tested: koreader-base `sha2.lua` needs LuaJIT or Lua 5.1 to 5.4, and fails to load on Lua 5.5.
- In KOReader: install the desktop emulator (`./kodev run` in a koreader checkout, see its `doc/Building.md`) or a desktop KOReader build, copy `clasp.koplugin` into its `plugins/` folder, set a PIN and use Lock now. Check that taps, swipes and configured gestures do nothing while locked, and that a wrong PIN shows "Wrong PIN".

## Design decisions

- **Flag on suspend, lock on resume.** `onSuspend` only sets `lock_pending`; `onResume` shows the lock. Drawing during suspend would fight the screensaver and the suspend refresh.
- **Frontlight off across suspend.** Kindle's powerd does not turn the frontlight off when the device suspends, so Clasp does it in `onSuspend` and turns it back on in `onResume`, the way Kobo's powerd does for itself. `fl_was_on` is set only while the light is still on, so a second Suspend while already asleep, or a second Clasp instance (one per ReaderUI/FileManager), cannot overwrite the remembered state; `turnOffFrontlight` keeps the old intensity, so `turnOnFrontlight` restores it. On Kobo the powerd calls are redundant but idempotent.
- **Idempotent lock.** `lock()` returns early if a lock is up, a PIN dialog is shown, or no PIN is set. The idle timer keeps running while locked and just no-ops.
- **Fail open.** `lock()` runs inside `pcall`; on error it logs with `logger.err` and leaves the reader unlocked. Every keypad callback is wrapped the same way and unlocks on error. Nothing about the lock state is saved, so a restart always comes up unlocked.
- **Hashed sliding-window matching.** Only the salted hash and the PIN length are stored. Lockgate hashes every window of `pin_length` digits in the buffer (at most 29 for a 32-digit buffer) and compares against the stored hash. Auto mode with Lockgate only hashes the last window.
- **Input swallowing.** The lock is `modal` and its `handleEvent` always returns `true`, so `UIManager:sendEvent` stops before ReaderUI. Gestures from `gestures.koplugin` are touch zones on ReaderUI, so they never see the event. Power-button handling happens at the device layer and is unaffected.
- **First run.** If `clasp.lua` does not exist when the plugin loads, the first `Clasp` instance opens the set-PIN flow with no Cancel button, and starts over on a mismatch. Removing a PIN later keeps the file, so it does not ask again.
- **In-app update.** `updater.lua` reads the latest GitHub release, downloads its `clasp.koplugin-<tag>.zip` asset (following redirects, HTTPS only), extracts it into `plugins/clasp-update/` with `ffi/archiver`, checks for `main.lua` and `_meta.lua`, then renames the installed folder to `clasp-previous` and the new one into place. Work folders never end in `.koplugin`, so PluginLoader ignores them; any failure leaves the installed version untouched. Updates are not signed: whoever can publish a release on `Updater.REPO` can change the lock.
- **Wallpaper is a copy of the sleep screen.** On Resume, before anything repaints, `main.lua` copies the framebuffer, which still shows KOReader's sleep screen. It only does this when `screensaver_type` is an image mode with a background, and in portrait; otherwise the copy could be the book page. Idle and Lock now reuse the last copy. Clasp never builds or draws the screensaver itself.
- **Touch only.** On devices without a touchscreen the plugin returns `{ disabled = true }`, since the keypad could not be used.

## Releases

`.github/workflows/release.yml` runs on every push to `eoleun` and publishes a release each time. It runs the unit tests and reads `version` from `clasp.koplugin/_meta.lua`. If `v<version>` is already released, it takes the next free patch number (`0.4.1` taken, so `0.4.2`) and writes that into the zipped `_meta.lua` only, not into the repo. Then it zips `clasp.koplugin/` and publishes the release. Bump `version` by hand for a minor or major release. It can also be started by hand from the Actions tab (Run workflow); it only releases from `eoleun`.

## Agent rules

These are standing instructions for anyone (human or agent) working in this repo.

1. No emoji anywhere: code, comments, UI strings, commit messages, docs.
2. Never run `git push`. Never add or change remotes. Never force anything. Do not rename the repo.
3. Small, focused commits: one logical change each, Conventional Commits prefix plus imperative mood (`feat: add PIN matcher module`, `fix: ...`, `docs: ...`, `test: ...`). No "WIP", no "misc fixes", no giant commits.
4. Plan before coding: read the repo, propose the file changes and commit list, and wait for approval.
5. Stop after each agreed milestone, show `git log --oneline` and a short summary, and wait.
6. Do not guess KOReader APIs. Check the KOReader source (github.com/koreader/koreader, `frontend/` and `plugins/`) and cite the file you based a call on.
7. Do not assume the Kindle model. Use KOReader's device abstraction (`Device:...`), never model-specific paths or behavior.
8. No filler: no placeholder features, no dead code, no "TODO: implement later" in committed code.
9. User-facing strings say "Clasp", never "screenlock".
10. `AGENTS.md` contains only the text `CLAUDE.md`, pointing agents here. Do not copy this file into it.
11. Keep user-facing behavior in `docs.md` and developer detail here. Run `lua spec/run.lua` and luacheck before committing Lua changes.
