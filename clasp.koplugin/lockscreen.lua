local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local Size = require("ui/size")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local logger = require("logger")
local T = require("ffi/util").template
local _ = require("gettext")
local Confirm = require("confirm")
local Screen = Device.screen

local MAX_ATTEMPTS = 5       -- wrong PINs in a row before the cooldown
local COOLDOWN_SECONDS = 10
local MESSAGE_SECONDS = 1.5
local MAX_DOTS = 12          -- the buffer can be longer (Lockgate); the dots stop growing here

local LockScreen = InputContainer:extend{
    name = "ClaspLockScreen",
    modal = true,
    covers_fullscreen = true,
    opts = nil,      -- Confirm options: auto, lockgate, len, hash, target
    on_unlock = nil,
    wallpaper = nil, -- full-screen blitbuffer painted behind the keypad, or nil for white
    size = "medium",
}

-- Keypad width as a share of the screen's short side.
LockScreen.SIZES = { small = 0.5, medium = 0.65, large = 0.8 }

function LockScreen:init()
    self.buf = ""
    self.failures = 0
    self.cooling_down = false
    self.restore_title = function()
        self.cooling_down = false
        self.title:setText(_("Enter PIN"))
        self:refreshStatus()
    end

    local sw, sh = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = sw, h = sh }
    if Device:hasFrontlight() then
        self.ges_events.Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } }
    end
    local width = math.floor(math.min(sw, sh) * (LockScreen.SIZES[self.size] or LockScreen.SIZES.medium))
    local key_height = math.floor(width / 6)
    local icon_size = math.floor(key_height / 2)

    self.title = TextWidget:new{
        text = _("Enter PIN"),
        face = Font:getFace("cfont", 24),
        max_width = width,
    }
    self.dots = TextWidget:new{
        text = "",
        face = Font:getFace("cfont", 36),
    }
    -- FrameContainer records its painted position, which the partial refresh needs.
    self.status = FrameContainer:new{
        bordersize = 0,
        padding = 0,
        VerticalGroup:new{
            align = "center",
            CenterContainer:new{ dimen = Geom:new{ w = width, h = self.title:getSize().h }, self.title },
            CenterContainer:new{ dimen = Geom:new{ w = width, h = Screen:scaleBySize(60) }, self.dots },
        },
    }
    if Device:hasBattery() then
        -- Read once, since the lock is up briefly. Same symbol as the reader footer (readerfooter.lua).
        local powerd = Device:getPowerDevice()
        local capacity = powerd:getCapacity()
        table.insert(self.status[1], 1, TextWidget:new{
            text = powerd:getBatterySymbol(powerd:isCharged(), powerd:isCharging(), capacity) .. " " .. capacity .. "%",
            face = Font:getFace("ffont", 16),
        })
        table.insert(self.status[1], 2, VerticalSpan:new{ width = Size.span.vertical_default })
    end

    local function key(digit)
        return {
            text = digit,
            font_size = 32,
            height = key_height,
            callback = self:guard(function() self:pressDigit(digit) end),
        }
    end
    local confirm_key = self.opts.auto
        and { text = "", enabled = false, height = key_height }
        or {
            icon = "check",
            icon_width = icon_size,
            icon_height = icon_size,
            height = key_height,
            callback = self:guard(function() self:pressConfirm() end),
        }
    self.keypad = ButtonTable:new{
        width = width,
        show_parent = self,
        buttons = {
            { key("1"), key("2"), key("3") },
            { key("4"), key("5"), key("6") },
            { key("7"), key("8"), key("9") },
            {
                {
                    icon = "chevron.left",
                    icon_width = icon_size,
                    icon_height = icon_size,
                    height = key_height,
                    callback = self:guard(function() self:pressBackspace() end),
                },
                key("0"),
                confirm_key,
            },
        },
    }

    self[1] = CenterContainer:new{
        dimen = Geom:new{ w = sw, h = sh },
        FrameContainer:new{
            background = Blitbuffer.COLOR_WHITE,
            radius = Size.radius.window,
            padding = Size.padding.large,
            VerticalGroup:new{
                align = "center",
                self.status,
                VerticalSpan:new{ width = Size.span.vertical_large * 2 },
                self.keypad,
            },
        },
    }
end

function LockScreen:paintTo(bb, x, y)
    if self.wallpaper then
        bb:blitFrom(self.wallpaper, x, y, 0, 0, self.dimen.w, self.dimen.h)
    else
        bb:paintRect(x, y, self.dimen.w, self.dimen.h, Blitbuffer.COLOR_WHITE)
    end
    InputContainer.paintTo(self, bb, x, y)
end

-- Returning true stops UIManager:sendEvent here, so ReaderUI and its gestures never see input
-- (same as frontend/ui/widget/screensaverlockwidget.lua).
function LockScreen:handleEvent(event)
    InputContainer.handleEvent(self, event)
    return true
end

-- Fail open: unlock on error rather than trap the reader.
function LockScreen:guard(fn)
    return function()
        local ok, err = pcall(fn)
        if not ok then
            logger.err("Clasp: lock screen error, unlocking:", err)
            self:unlock()
        end
    end
end

local function changeFrontlight(dir, distance)
    local powerd = Device:getPowerDevice()
    local x = math.min(1, distance / (Screen:getHeight() * 0.8))
    local new = powerd:frontlightIntensity() + dir * math.ceil(powerd.fl_max * x * x / 2)
    if new <= 0 then
        powerd:turnOffFrontlight()
    else
        powerd:setIntensity(new)
    end
    powerd:updateResumeFrontlightState()
end

-- Vertical swipes change the frontlight, scaled like DeviceListener:onChangeFlIntensity
-- (frontend/device/devicelistener.lua).
function LockScreen:onSwipe(_, ges)
    local dir = ges.direction == "north" and 1 or ges.direction == "south" and -1
    if not dir or self.cooling_down then return true end
    self:guard(function() changeFrontlight(dir, ges.distance) end)()
    return true
end

function LockScreen:unlock()
    UIManager:close(self, "full")
    self.on_unlock()
end

function LockScreen:pressDigit(digit)
    if self.cooling_down then return end
    self.buf = Confirm.push(self.buf, digit)
    self:apply(Confirm.afterDigit(self.buf, self.opts))
end

function LockScreen:pressBackspace()
    if self.cooling_down then return end
    self.buf = self.buf:sub(1, -2)
    self:refreshStatus()
end

function LockScreen:pressConfirm()
    if self.cooling_down then return end
    self:apply(Confirm.onConfirm(self.buf, self.opts))
end

function LockScreen:apply(decision)
    if decision == "unlock" then
        self:unlock()
        return
    end
    if decision == "wrong" then
        self.buf = ""
        self.failures = self.failures + 1
        if self.failures >= MAX_ATTEMPTS then
            self.failures = 0
            self.cooling_down = true
            self:showMessage(T(_("Too many tries. Wait %1 seconds."), COOLDOWN_SECONDS), COOLDOWN_SECONDS)
        else
            self:showMessage(_("Wrong PIN"), MESSAGE_SECONDS)
        end
    end
    self:refreshStatus()
end

function LockScreen:showMessage(text, seconds)
    self.title:setText(text)
    UIManager:unschedule(self.restore_title)
    UIManager:scheduleIn(seconds, self.restore_title)
end

function LockScreen:refreshStatus()
    self.dots:setText(string.rep("*", math.min(#self.buf, MAX_DOTS)))
    UIManager:setDirty(self, function()
        return "fast", self.status.dimen
    end)
end

function LockScreen:onCloseWidget()
    UIManager:unschedule(self.restore_title)
end

return LockScreen