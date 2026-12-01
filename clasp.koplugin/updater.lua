local Updater = {
    REPO = "whooslizi/Clasp",
}

local function numbers(version)
    local t = {}
    for n in tostring(version):gmatch("%d+") do
        t[#t + 1] = tonumber(n)
    end
    return t
end

function Updater.isNewer(latest, current)
    local a, b = numbers(latest), numbers(current)
    for i = 1, math.max(#a, #b) do
        local x, y = a[i] or 0, b[i] or 0
        if x ~= y then
            return x > y
        end
    end
    return false
end

-- KOReader modules are required here, not at the top, so specs can load isNewer with plain Lua.
-- Request pattern from plugins/exporter.koplugin/base.lua.
function Updater.fetchLatest()
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local rapidjson = require("rapidjson")
    local socket = require("socket")
    local socketutil = require("socketutil")

    local sink = {}
    socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
    local code, _, status = socket.skip(1, http.request{
        url = "https://api.github.com/repos/" .. Updater.REPO .. "/releases/latest",
        headers = { ["Accept"] = "application/vnd.github+json" },
        sink = ltn12.sink.table(sink),
    })
    socketutil:reset_timeout()
    if code ~= 200 then
        return nil, tostring(status or code or "network unreachable")
    end
    local release = rapidjson.decode(table.concat(sink))
    if type(release) ~= "table" or not release.tag_name then
        return nil, "unexpected response from GitHub"
    end
    return release.tag_name, release.html_url
end

return Updater
