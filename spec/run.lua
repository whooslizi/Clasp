-- Runs every spec with plain Lua: `lua spec/run.lua` from the repo root.
package.path = "clasp.koplugin/?.lua;spec/?.lua;" .. package.path

local failed = 0
for _, name in ipairs({ "matcher_spec", "confirm_spec", "updater_spec" }) do
    for test, fn in pairs(require(name)) do
        local ok, err = pcall(fn)
        print((ok and "ok   " or "FAIL ") .. name .. ": " .. test)
        if not ok then
            print("     " .. tostring(err))
            failed = failed + 1
        end
    end
end
os.exit(failed == 0 and 0 or 1)
