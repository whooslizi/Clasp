--[[--
Lock-screen input rules: the digit buffer and what each key press decides.
Pure Lua, no KOReader dependencies.

`opts` fields: auto (bool), lockgate (bool), len (stored PIN length),
hash (digits -> hex, salt applied), target (stored hash).
Decisions are "unlock", "wrong" (count a failure, clear the buffer) or nil (keep typing).
--]]

local Matcher = require("matcher")

local Confirm = {
    MAX_BUFFER = 32,
}

-- Appends a digit; past MAX_BUFFER the oldest digits fall off (rolling window).
function Confirm.push(buf, digit)
    buf = buf .. digit
    if #buf > Confirm.MAX_BUFFER then
        buf = buf:sub(-Confirm.MAX_BUFFER)
    end
    return buf
end

function Confirm.afterDigit(buf, opts)
    if not opts.auto then
        return nil
    end
    if opts.lockgate then
        -- Never "wrong": the rolling window keeps the attempt going.
        return Matcher.suffix(buf, opts.len, opts.hash, opts.target) and "unlock" or nil
    end
    if #buf < opts.len then
        return nil
    end
    return Matcher.exact(buf, opts.len, opts.hash, opts.target) and "unlock" or "wrong"
end

function Confirm.onConfirm(buf, opts)
    local match = opts.lockgate and Matcher.contains or Matcher.exact
    return match(buf, opts.len, opts.hash, opts.target) and "unlock" or "wrong"
end

return Confirm
