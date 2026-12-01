local Matcher = {}

function Matcher.exact(buf, len, hash, target)
    return #buf == len and hash(buf) == target
end

function Matcher.suffix(buf, len, hash, target)
    return #buf >= len and hash(buf:sub(-len)) == target
end

function Matcher.contains(buf, len, hash, target)
    for i = 1, #buf - len + 1 do
        if hash(buf:sub(i, i + len - 1)) == target then
            return true
        end
    end
    return false
end

return Matcher
