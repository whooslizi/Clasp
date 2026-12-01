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

-- KOReader modules are required inside the functions below, so specs can load isNewer with plain Lua.
-- Request pattern from plugins/exporter.koplugin/base.lua; redirects are followed here, HTTPS only,
-- since release downloads bounce to another host.
local function get(url, headers, make_sink)
    local http = require("socket.http")
    local socket = require("socket")
    local socketutil = require("socketutil")
    for _ = 1, 5 do
        socketutil:set_timeout(socketutil.LARGE_BLOCK_TIMEOUT, socketutil.LARGE_TOTAL_TIMEOUT)
        local code, response_headers, status = socket.skip(1, http.request{
            url = url,
            headers = headers,
            sink = make_sink(),
            redirect = false,
        })
        socketutil:reset_timeout()
        local location = response_headers and response_headers.location
        if code == 200 then
            return true
        elseif (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and location then
            if not location:match("^https://") then
                return nil, "refused a redirect away from HTTPS"
            end
            url = location
        else
            return nil, tostring(status or code or "network unreachable")
        end
    end
    return nil, "too many redirects"
end

-- Returns { tag, url, zip } for the latest release (zip is nil if it has no plugin zip), or nil and an error.
function Updater.fetchLatest()
    local ltn12 = require("ltn12")
    local rapidjson = require("rapidjson")
    local body
    local ok, err = get("https://api.github.com/repos/" .. Updater.REPO .. "/releases/latest",
        { ["Accept"] = "application/vnd.github+json" },
        function()
            body = {}
            return ltn12.sink.table(body)
        end)
    if not ok then
        return nil, err
    end
    local release = rapidjson.decode(table.concat(body))
    if type(release) ~= "table" or not release.tag_name then
        return nil, "unexpected response from GitHub"
    end
    local zip
    for _, asset in ipairs(release.assets or {}) do
        if asset.name == "clasp.koplugin-" .. release.tag_name .. ".zip" then
            zip = asset.browser_download_url
        end
    end
    return { tag = release.tag_name, url = release.html_url, zip = zip }
end

-- Downloads the release zip and swaps it in for plugin_dir. Work happens next to plugin_dir under names
-- that do not end in .koplugin, so PluginLoader never loads a half-done copy. On any failure the
-- installed version is left as it was.
function Updater.install(zip_url, plugin_dir)
    local Archiver = require("ffi/archiver")
    local lfs = require("libs/libkoreader-lfs")
    local ltn12 = require("ltn12")
    local purgeDir = require("ffi/util").purgeDir

    local parent = plugin_dir:match("^(.*)/[^/]+$") or "."
    local zip_path = parent .. "/clasp-update.zip"
    local staging = parent .. "/clasp-update"
    local backup = parent .. "/clasp-previous"
    local new_dir = staging .. "/clasp.koplugin"
    local function cleanup()
        os.remove(zip_path)
        purgeDir(staging)
        purgeDir(backup)
    end
    local function fail(message)
        cleanup()
        return nil, message
    end

    cleanup()
    local ok, err = get(zip_url, nil, function()
        return ltn12.sink.file(io.open(zip_path, "wb"))
    end)
    if not ok then
        return fail(err)
    end

    local reader = Archiver.Reader:new()
    if not reader:open(zip_path) then
        return fail(reader.err or "cannot open the download")
    end
    local files = {}
    for entry in reader:iterate() do
        if entry.mode == "file" and entry.path:match("^clasp%.koplugin/[^/]+$") then
            table.insert(files, entry.path)
        end
    end
    lfs.mkdir(staging)
    lfs.mkdir(new_dir)
    for _, path in ipairs(files) do
        if not reader:extractToPath(path, staging .. "/" .. path) then
            reader:close()
            return fail(reader.err or ("cannot extract " .. path))
        end
    end
    reader:close()
    if lfs.attributes(new_dir .. "/main.lua", "mode") ~= "file"
            or lfs.attributes(new_dir .. "/_meta.lua", "mode") ~= "file" then
        return fail("the download is not a Clasp plugin")
    end

    if not os.rename(plugin_dir, backup) then
        return fail("cannot move the installed version aside")
    end
    if not os.rename(new_dir, plugin_dir) then
        if os.rename(backup, plugin_dir) then
            return fail("cannot put the new version in place")
        end
        return nil, "cannot put the new version in place; the old one is in " .. backup
    end
    cleanup()
    return true
end

return Updater
