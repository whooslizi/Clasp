local Confirm = require("confirm")

local function hash(digits) return "h:" .. digits end
local PIN = "131366"

local function opts(auto, lockgate)
    return { auto = auto, lockgate = lockgate, len = #PIN, hash = hash, target = hash(PIN) }
end

-- Feeds digits one by one, returning the first decision and the buffer at that point.
local function type_digits(digits, o)
    local buf = ""
    for d in digits:gmatch("%d") do
        buf = Confirm.push(buf, d)
        local decision = Confirm.afterDigit(buf, o)
        if decision then return decision, buf end
    end
    return nil, buf
end

return {
    ["push caps the buffer and drops the oldest digits"] = function()
        local buf = ""
        for i = 1, Confirm.MAX_BUFFER + 5 do buf = Confirm.push(buf, tostring(i % 10)) end
        assert(#buf == Confirm.MAX_BUFFER)
        assert(buf:sub(-1) == tostring((Confirm.MAX_BUFFER + 5) % 10))
    end,
    ["manual mode never decides on a digit"] = function()
        assert(type_digits(PIN, opts(false, false)) == nil)
        assert(type_digits(PIN, opts(false, true)) == nil)
    end,
    ["manual, lockgate off: confirm needs the exact PIN"] = function()
        assert(Confirm.onConfirm(PIN, opts(false, false)) == "unlock")
        assert(Confirm.onConfirm("9" .. PIN, opts(false, false)) == "wrong")
    end,
    ["manual, lockgate on: confirm searches the whole buffer"] = function()
        assert(Confirm.onConfirm("19191919131366191919", opts(false, true)) == "unlock")
        assert(Confirm.onConfirm("1919191913136191919", opts(false, true)) == "wrong")
    end,
    ["auto, lockgate off: unlocks on the PIN"] = function()
        assert(type_digits(PIN, opts(true, false)) == "unlock")
    end,
    ["auto, lockgate off: wrong once the length is reached"] = function()
        local decision, buf = type_digits("999999", opts(true, false))
        assert(decision == "wrong" and buf == "999999")
        assert(type_digits("99999", opts(true, false)) == nil)
    end,
    ["auto, lockgate on: unlocks when the last digits form the PIN"] = function()
        local decision, buf = type_digits("19191919131366191919", opts(true, true))
        assert(decision == "unlock" and buf == "19191919131366")
    end,
    ["auto, lockgate on: a miss is never wrong"] = function()
        assert(type_digits(string.rep("9", 40), opts(true, true)) == nil)
    end,
    ["auto, lockgate on: still unlocks after the buffer has rolled"] = function()
        assert(type_digits(string.rep("9", 40) .. PIN, opts(true, true)) == "unlock")
    end,
}
