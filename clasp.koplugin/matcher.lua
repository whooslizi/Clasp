--[[--
PIN matching on hashes. Pure Lua, no KOReader dependencies.

Every function takes the typed digit string, the stored PIN length, a hash
function (digits -> hex string, salt already applied) and the stored hash.
--]]

local Matcher = {}

-- The whole buffer is the PIN.
function Matcher.exact(buf, len, hash, target)
    return #buf == len and hash(buf) == target
end

-- The last `len` digits are the PIN.
function Matcher.suffix(buf, len, hash, target)
    return #buf >= len and hash(buf:sub(-len)) == target
end

-- The PIN appears anywhere in the buffer (Lockgate).
function Matcher.contains(buf, len, hash, target)
    for i = 1, #buf - len + 1 do
        if hash(buf:sub(i, i + len - 1)) == target then
            return true
        end
    end
    return false
end

return Matcher
