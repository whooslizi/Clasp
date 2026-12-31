local Device = require("device")
local Screen = Device.screen

if not Device:isTouchDevice() then
    -- The keypad is touch-only: on a device without a touchscreen the lock could never be opened.
    return { disabled = true }
end

local ConfirmBox = require("ui/widget/confirmbox")
local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local NetworkMgr = require("ui/network/manager")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local time = require("ui/time")
local T = require("ffi/util").template
local _ = require("gettext")
local LockScreen = require("lockscreen")
local Matcher = require("matcher")
local PinStore = require("pinstore")
local Updater = require("updater")

-- Shared by every Clasp instance: ReaderUI and FileManager each create their own.
local settings_file = DataStorage:getSettingsDir() .. "/clasp.lua"
-- No settings file yet means a fresh install (or one reset by deleting it): ask for a PIN at once.
local needs_setup = lfs.attributes(settings_file, "mode") ~= "file"
local settings = LuaSettings:open(settings_file)
local active_lock = nil
local wallpaper = nil
local pin_dialog = nil

local function hasPin()
    return settings:has("hash")
end

-- On Resume the sleep screen is still in the framebuffer: Screensaver:close only schedules a repaint
-- (frontend/device/kindle/device.lua outofScreenSaver, frontend/ui/screensaver.lua bb_copy).
local function captureWallpaper()
    local mode = G_reader_settings:readSetting("screensaver_type")
    local is_image = mode == "cover" or mode == "document_cover" or mode == "random_image"
    -- Any other mode, or an image without background, would copy the book page itself.
    -- shortcut: portrait only, since the sleep screen is drawn rotated in landscape; handle rotation if asked.
    if not is_image or G_reader_settings:readSetting("screensaver_img_background") == "none"
            or Screen:getWidth() > Screen:getHeight() then
        return
    end
    local old = wallpaper
    wallpaper = Screen.bb:copy()
    if active_lock then
        active_lock.wallpaper = wallpaper
    end
    if old then old:free() end
end

local function currentWallpaper()
    if wallpaper and wallpaper:getWidth() == Screen:getWidth() and wallpaper:getHeight() == Screen:getHeight() then
        return wallpaper
    end
end

local function lock()
    if active_lock or UIManager:isWidgetShown(pin_dialog) or not hasPin() then
        return
    end
    local widget
    local ok, err = pcall(function()
        widget = LockScreen:new{
            opts = {
                auto = settings:readSetting("confirm_mode") == "auto",
                lockgate = settings:isTrue("lockgate"),
                len = settings:readSetting("pin_length"),
                hash = PinStore.hasher(settings:readSetting("salt")),
                target = settings:readSetting("hash"),
            },
            on_unlock = function() active_lock = nil end,
            wallpaper = currentWallpaper(),
            size = settings:readSetting("keypad_size"),
        }
        UIManager:show(widget, "full")
    end)
    if ok then
        active_lock = widget
    else
        logger.err("Clasp: could not show the lock screen:", err)
        if widget then UIManager:close(widget, "full") end
    end
end

local Clasp = WidgetContainer:extend{
    name = "clasp",
    is_doc_only = false,
}

function Clasp:init()
    self.ui.menu:registerToMainMenu(self)
    self.idle_task = function() self:checkIdle() end
    self.last_input = UIManager:getElapsedTimeSinceBoot()
    -- As in plugins/autosuspend.koplugin/main.lua; the hook also unregisters on onCloseWidget.
    UIManager.event_hook:registerWidget("InputEvent", self)
    self:scheduleIdle()
    if needs_setup then
        needs_setup = false
        UIManager:nextTick(function() self:setPin(true) end)
    end
end

function Clasp:onInputEvent()
    self.last_input = UIManager:getElapsedTimeSinceBoot()
end

function Clasp:onCloseWidget()
    UIManager:unschedule(self.idle_task)
end

local function idleTimeout()
    return (settings:readSetting("set_time") or 0) * 60
end

function Clasp:scheduleIdle(seconds)
    UIManager:unschedule(self.idle_task)
    if idleTimeout() > 0 and hasPin() then
        UIManager:scheduleIn(seconds or idleTimeout(), self.idle_task)
    end
end

function Clasp:checkIdle()
    local remaining = idleTimeout() - time.to_number(UIManager:getElapsedTimeSinceBoot() - self.last_input)
    if remaining > 0 then
        self:scheduleIdle(remaining)
        return
    end
    lock()
    self:scheduleIdle()
end

-- Kindle's powerd leaves the frontlight on across a suspend (frontend/device/kindle/powerd.lua,
-- beforeSuspend), so the light would glow under the closed cover and drain the battery.
-- Do here what Kobo's powerd does for itself (frontend/device/kobo/powerd.lua, beforeSuspend,
-- _suspendFrontlight and _resumeFrontlight): off on Suspend, back on on Resume.
function Clasp:suspendFrontlight()
    if not (settings:nilOrTrue("frontlight_off_on_suspend") and hasPin() and Device:hasFrontlight()) then
        return
    end
    local powerd = Device:getPowerDevice()
    -- Record only while the light is still on: a second Suspend while already asleep
    -- (power button in screen saver mode) or another Clasp instance must not overwrite
    -- the remembered state with "off". turnOffFrontlight keeps the old intensity, so
    -- turnOnFrontlight restores it.
    if powerd:isFrontlightOn() then
        self.fl_was_on = true
        powerd:turnOffFrontlight()
    end
end

function Clasp:resumeFrontlight()
    if self.fl_was_on then
        self.fl_was_on = nil
        Device:getPowerDevice():turnOnFrontlight()
    end
end

-- Lock on the Resume after a Suspend, so the lock is never drawn over the screensaver.
function Clasp:onSuspend()
    UIManager:unschedule(self.idle_task)
    self.lock_pending = settings:nilOrTrue("lock_on_suspend") and hasPin() and not UIManager:isWidgetShown(pin_dialog)
    self:suspendFrontlight()
end

function Clasp:onResume()
    self:resumeFrontlight()
    if hasPin() then
        captureWallpaper()
    end
    if self.lock_pending then
        self.lock_pending = false
        lock()
    end
    self.last_input = UIManager:getElapsedTimeSinceBoot()
    self:scheduleIdle()
end

-- sticky: stays up until tapped, for messages worth reading in full.
local function info(text, sticky)
    UIManager:show(InfoMessage:new{ text = text, timeout = not sticky and 3 or nil })
end

-- required: no Cancel button, used for the first-run setup.
local function askPin(title, on_done, required, description)
    local buttons = {}
    if not required then
        table.insert(buttons, {
            text = _("Cancel"),
            id = "close",
            callback = function()
                UIManager:close(pin_dialog)
            end,
        })
    end
    table.insert(buttons, {
        text = _("OK"),
        is_enter_default = true,
        callback = function()
            local text = pin_dialog:getInputText()
            UIManager:close(pin_dialog)
            on_done(text)
        end,
    })
    pin_dialog = InputDialog:new{
        title = title,
        description = description,
        input_type = "number",
        text_type = "password",
        buttons = { buttons },
    }
    UIManager:show(pin_dialog)
    pin_dialog:onShowKeyboard()
end

local function checkPin(pin)
    return Matcher.exact(pin, settings:readSetting("pin_length"),
        PinStore.hasher(settings:readSetting("salt")), settings:readSetting("hash"))
end

local function withCurrentPin(next_step)
    if not hasPin() then
        return next_step()
    end
    askPin(_("Current PIN"), function(pin)
        if checkPin(pin) then
            next_step()
        else
            info(_("Wrong PIN. Nothing was changed."))
        end
    end)
end

-- required: first-run setup, which starts over on a mistake instead of giving up.
function Clasp:setPin(required, problem)
    local function fail(message)
        if required then
            self:setPin(true, message)
        else
            info(message .. " " .. _("Nothing was changed."))
        end
    end
    withCurrentPin(function()
        askPin(T(_("New PIN (%1 to %2 digits)"), PinStore.MIN_LENGTH, PinStore.MAX_LENGTH), function(pin)
            if not PinStore.isValid(pin) then
                fail(T(_("A PIN must be %1 to %2 digits."), PinStore.MIN_LENGTH, PinStore.MAX_LENGTH))
                return
            end
            askPin(_("Repeat new PIN"), function(again)
                if again ~= pin then
                    fail(_("The PINs did not match."))
                    return
                end
                for key, value in pairs(PinStore.create(pin)) do
                    settings:saveSetting(key, value)
                end
                settings:flush()
                self:scheduleIdle()
                info(_("PIN saved. Clasp is on."))
            end, required)
        end, required, problem or (required and _("Welcome to Clasp. Choose a PIN to lock KOReader.")))
    end)
end

function Clasp:removePin()
    withCurrentPin(function()
        settings:delSetting("salt")
        settings:delSetting("hash")
        settings:delSetting("pin_length")
        settings:flush()
        self:scheduleIdle()
        info(_("PIN removed. Clasp is off."))
    end)
end

function Clasp:checkForUpdate()
    local current = dofile(self.path .. "/_meta.lua").version
    local ok, release, err = pcall(Updater.fetchLatest)
    if not (ok and release) then
        info(T(_("Could not check for updates.\n\n%1"), tostring(ok and err or release)), true)
        return
    end
    if not Updater.isNewer(release.tag, current) then
        info(T(_("Clasp v%1 is up to date."), current))
        return
    end
    if not release.zip then
        info(T(_("Clasp %1 is available, but it has no download yet. See:\n%2"), release.tag, release.url), true)
        return
    end
    UIManager:show(ConfirmBox:new{
        text = T(_("Clasp %1 is available. You have v%2.\n\nDownload and install it now? Your PIN and settings are kept."), release.tag, current),
        ok_text = _("Install"),
        ok_callback = function() self:installUpdate(release) end,
    })
end

function Clasp:installUpdate(release)
    local progress = InfoMessage:new{ text = _("Downloading Clasp update...") }
    UIManager:show(progress)
    UIManager:forceRePaint()
    local ok, installed, err = pcall(Updater.install, release.zip, self.path)
    UIManager:close(progress)
    if ok and installed then
        UIManager:askForRestart(T(_("Clasp %1 is installed. Restart KOReader to use it."), release.tag))
    else
        info(T(_("The update failed. Clasp was not changed.\n\n%1"), tostring(ok and err or installed)), true)
    end
end

local LOCKGATE_HELP = _([[Unlock when your PIN appears anywhere in what you type. Example: with PIN 131366, typing 19191919131366191919 unlocks.

This makes guessing much easier: one long string of digits tries many PINs at once.]])

local function radioItem(key, default, text, value)
    return {
        text = text,
        radio = true,
        checked_func = function() return (settings:readSetting(key) or default) == value end,
        callback = function()
            settings:saveSetting(key, value)
            settings:flush()
        end,
    }
end

function Clasp:addToMainMenu(menu_items)
    menu_items.clasp = {
        text = _("Clasp"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text_func = function() return hasPin() and _("Change PIN") or _("Set PIN") end,
                callback = function() self:setPin() end,
            },
            {
                text = _("Remove PIN"),
                enabled_func = hasPin,
                callback = function() self:removePin() end,
                separator = true,
            },
            {
                text = _("Lock on suspend"),
                help_text = _("Lock when the sleep cover closes or the power button is pressed."),
                checked_func = function() return settings:nilOrTrue("lock_on_suspend") end,
                callback = function()
                    settings:flipNilOrTrue("lock_on_suspend")
                    settings:flush()
                end,
            },
            {
                text = _("Frontlight off on suspend"),
                help_text = _("Turn the frontlight off while the Kindle sleeps, and back on when it wakes."),
                checked_func = function() return settings:nilOrTrue("frontlight_off_on_suspend") end,
                callback = function()
                    settings:flipNilOrTrue("frontlight_off_on_suspend")
                    settings:flush()
                end,
            },
            {
                text_func = function()
                    local minutes = settings:readSetting("set_time") or 0
                    return minutes > 0 and T(_("Lock when idle: %1 min"), minutes) or _("Lock when idle: off")
                end,
                keep_menu_open = true,
                callback = function(touchmenu_instance)
                    UIManager:show(SpinWidget:new{
                        title_text = _("Lock when idle"),
                        info_text = _("Minutes without any input before Clasp locks. 0 turns it off."),
                        value = settings:readSetting("set_time") or 0,
                        value_min = 0,
                        value_max = 240,
                        value_hold_step = 10,
                        default_value = 0,
                        precision = "%d",
                        unit = _("min"),
                        callback = function(spin)
                            settings:saveSetting("set_time", spin.value)
                            settings:flush()
                            self:scheduleIdle()
                            touchmenu_instance:updateItems()
                        end,
                    })
                end,
            },
            {
                text = _("Lockgate"),
                help_text = LOCKGATE_HELP,
                checked_func = function() return settings:isTrue("lockgate") end,
                callback = function()
                    settings:flipNilOrFalse("lockgate")
                    settings:flush()
                end,
            },
            {
                text_func = function()
                    return settings:readSetting("confirm_mode") == "auto"
                        and _("Confirm: auto") or _("Confirm: manual")
                end,
                help_text = _("Manual: press the check button to unlock. Auto: unlock as soon as the right digits are typed."),
                sub_item_table = {
                    radioItem("confirm_mode", "manual", _("Manual"), "manual"),
                    radioItem("confirm_mode", "manual", _("Auto"), "auto"),
                },
            },
            {
                text = _("Keypad size"),
                help_text = _("The lock screen shows your KOReader sleep screen image behind the keypad. A smaller keypad leaves more of it visible."),
                sub_item_table = {
                    radioItem("keypad_size", "medium", _("Small"), "small"),
                    radioItem("keypad_size", "medium", _("Medium"), "medium"),
                    radioItem("keypad_size", "medium", _("Large"), "large"),
                },
                separator = true,
            },
            {
                text = _("Lock now"),
                enabled_func = hasPin,
                callback = function() lock() end,
            },
            {
                text = _("Check for update"),
                callback = function()
                    NetworkMgr:runWhenOnline(function() self:checkForUpdate() end)
                end,
            },
        },
    }
end

return Clasp
