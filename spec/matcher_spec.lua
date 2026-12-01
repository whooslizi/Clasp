local Matcher = require("matcher")

-- Stand-in for the salted SHA-256: any injective function works for matching logic.
local function hash(digits) return "h:" .. digits end
local PIN = "131366"
local TARGET = hash(PIN)

return {
    ["exact accepts the PIN"] = function()
        assert(Matcher.exact(PIN, #PIN, hash, TARGET))
    end,
    ["exact rejects a longer buffer containing the PIN"] = function()
        assert(not Matcher.exact("1" .. PIN, #PIN, hash, TARGET))
    end,
    ["exact rejects a wrong PIN of the right length"] = function()
        assert(not Matcher.exact("131367", #PIN, hash, TARGET))
    end,
    ["contains finds the PIN in the middle (brief example)"] = function()
        assert(Matcher.contains("19191919131366191919", #PIN, hash, TARGET))
    end,
    ["contains finds the PIN at both ends"] = function()
        assert(Matcher.contains(PIN .. "999", #PIN, hash, TARGET))
        assert(Matcher.contains("999" .. PIN, #PIN, hash, TARGET))
    end,
    ["contains rejects a buffer shorter than the PIN"] = function()
        assert(not Matcher.contains("13136", #PIN, hash, TARGET))
    end,
    ["contains rejects a non-contiguous PIN"] = function()
        assert(not Matcher.contains("1313066", #PIN, hash, TARGET))
    end,
    ["suffix only looks at the last digits"] = function()
        assert(Matcher.suffix("999" .. PIN, #PIN, hash, TARGET))
        assert(not Matcher.suffix(PIN .. "9", #PIN, hash, TARGET))
        assert(not Matcher.suffix("1313", #PIN, hash, TARGET))
    end,
}
