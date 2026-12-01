local sha2 = require("ffi/sha2")

local PinStore = {
    MIN_LENGTH = 4,
    MAX_LENGTH = 12,
}

local SALT_BYTES = 16

local function randomSalt()
    local bytes
    local f = io.open("/dev/urandom", "rb")
    if f then
        bytes = f:read(SALT_BYTES)
        f:close()
    end
    if not bytes or #bytes < SALT_BYTES then
        -- shortcut: math.random is not a cryptographic source; fine for a casual lock salt.
        math.randomseed(os.time())
        local t = {}
        for i = 1, SALT_BYTES do
            t[i] = string.char(math.random(0, 255))
        end
        bytes = table.concat(t)
    end
    return sha2.bin_to_hex(bytes)
end

function PinStore.isValid(pin)
    return type(pin) == "string" and pin:match("^%d+$") ~= nil
        and #pin >= PinStore.MIN_LENGTH and #pin <= PinStore.MAX_LENGTH
end

function PinStore.hasher(salt)
    return function(digits)
        return sha2.sha256(salt .. digits)
    end
end

function PinStore.create(pin)
    local salt = randomSalt()
    return {
        salt = salt,
        hash = PinStore.hasher(salt)(pin),
        pin_length = #pin,
    }
end

return PinStore
