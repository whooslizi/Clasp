local Updater = require("updater")

return {
    ["a higher release tag is newer"] = function()
        assert(Updater.isNewer("v0.2.0", "0.1.0"))
        assert(Updater.isNewer("v1.0.0", "0.9.9"))
        assert(Updater.isNewer("v0.1.10", "0.1.9"))
    end,
    ["the same or an older tag is not newer"] = function()
        assert(not Updater.isNewer("v0.1.0", "0.1.0"))
        assert(not Updater.isNewer("v0.0.9", "0.1.0"))
    end,
    ["missing parts count as zero"] = function()
        assert(not Updater.isNewer("v1.0", "1.0.0"))
        assert(Updater.isNewer("v1.0.1", "1.0"))
    end,
}
