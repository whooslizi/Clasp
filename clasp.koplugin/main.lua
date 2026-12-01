local Device = require("device")

if not Device:isTouchDevice() then
    -- The keypad is touch-only: on a device without a touchscreen the lock could never be opened.
    return { disabled = true }
end

local DataStorage = require("datastorage")
local InfoMessage = require("ui/widget/infomessage")
local InputDialog = require("ui/widget/inputdialog")
local LuaSettings = require("luasettings")
local SpinWidget = require("ui/widget/spinwidget")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local time = require("ui/time")
local T = require("ffi/util").template
local _ = require("gettext")
local LockScreen = require("lockscreen")
local Matcher = require("matcher")
local PinStore = require("pinstore")

-- Shared by every Clasp instance: ReaderUI and FileManager each create their own.
local settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/clasp.lua")
local active_lock = nil
local pin_dialog = nil -- the open set/change/remove PIN dialog, if any

local function hasPin()
    return settings:has("hash")
end

-- Idempotent: never stacks a second lock, and never locks over a PIN dialog.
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
        }
        UIManager:show(widget, "full")
    end)
    if ok then
        active_lock = widget
    else
        -- Fail open: a broken lock must never leave the reader unusable.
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
    -- Same input hook as plugins/autosuspend.koplugin/main.lua; it also wraps onCloseWidget to unregister.
    UIManager.event_hook:registerWidget("InputEvent", self)
    self:scheduleIdle()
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

-- Inputs only stamp last_input; the timer re-arms itself for the time left, like autosuspend does.
function Clasp:checkIdle()
    local remaining = idleTimeout() - time.to_number(UIManager:getElapsedTimeSinceBoot() - self.last_input)
    if remaining > 0 then
        self:scheduleIdle(remaining)
        return
    end
    lock()
    self:scheduleIdle()
end

-- Locks on the Resume that follows a Suspend, so the lock is never drawn over the screensaver.
-- Sleep cover and power button both arrive here (frontend/device/generic/device.lua: _beforeSuspend, _afterResume).
function Clasp:onSuspend()
    UIManager:unschedule(self.idle_task)
    self.lock_pending = settings:nilOrTrue("lock_on_suspend") and hasPin() and not UIManager:isWidgetShown(pin_dialog)
end

function Clasp:onResume()
    if self.lock_pending then
        self.lock_pending = false
        lock()
    end
    self.last_input = UIManager:getElapsedTimeSinceBoot()
    self:scheduleIdle()
end

local function info(text)
    UIManager:show(InfoMessage:new{ text = text, timeout = 3 })
end

-- Numeric password prompt; on_done gets the typed text when the user presses OK.
local function askPin(title, on_done)
    pin_dialog = InputDialog:new{
        title = title,
        input_type = "number",
        text_type = "password",
        buttons = {
            {
                {
                    text = _("Cancel"),
                    id = "close",
                    callback = function()
                        UIManager:close(pin_dialog)
                    end,
                },
                {
                    text = _("OK"),
                    is_enter_default = true,
                    callback = function()
                        local text = pin_dialog:getInputText()
                        UIManager:close(pin_dialog)
                        on_done(text)
                    end,
                },
            },
        },
    }
    UIManager:show(pin_dialog)
    pin_dialog:onShowKeyboard()
end

local function checkPin(pin)
    return Matcher.exact(pin, settings:readSetting("pin_length"),
        PinStore.hasher(settings:readSetting("salt")), settings:readSetting("hash"))
end

-- Runs next_step only after the current PIN is entered correctly (or right away if none is set).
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

function Clasp:setPin()
    withCurrentPin(function()
        askPin(T(_("New PIN (%1 to %2 digits)"), PinStore.MIN_LENGTH, PinStore.MAX_LENGTH), function(pin)
            if not PinStore.isValid(pin) then
                info(T(_("A PIN must be %1 to %2 digits. Nothing was changed."), PinStore.MIN_LENGTH, PinStore.MAX_LENGTH))
                return
            end
            askPin(_("Repeat new PIN"), function(again)
                if again ~= pin then
                    info(_("The PINs did not match. Nothing was changed."))
                    return
                end
                for key, value in pairs(PinStore.create(pin)) do
                    settings:saveSetting(key, value)
                end
                settings:flush()
                self:scheduleIdle()
                info(_("PIN saved. Clasp is on."))
            end)
        end)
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

local LOCKGATE_HELP = _([[Unlock when your PIN appears anywhere in what you type. Example: with PIN 131366, typing 19191919131366191919 unlocks.

This makes guessing much easier: one long string of digits tries many PINs at once.]])

local function confirmModeItem(text, mode)
    return {
        text = text,
        radio = true,
        checked_func = function() return (settings:readSetting("confirm_mode") or "manual") == mode end,
        callback = function()
            settings:saveSetting("confirm_mode", mode)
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
                    confirmModeItem(_("Manual"), "manual"),
                    confirmModeItem(_("Auto"), "auto"),
                },
                separator = true,
            },
            {
                text = _("Lock now"),
                enabled_func = hasPin,
                callback = function() lock() end,
            },
        },
    }
end

return Clasp
