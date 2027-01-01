-- Tells players that a newer version exists. Addons can't go online, so members compare the
-- versions in each other's sync messages (see Sync.lua).
local addonName, ns = ...

local Version = {}
ns.Version = Version

Version.LINK = "https://github.com/pinto430/GuildManager/releases/latest"

local newest -- the newest version above ours heard this session

-- A number to compare versions by, or nil if it isn't one such as 0.6.1.
local function Rank(text)
    if type(text) ~= "string" then return nil end
    local major, minor, patch = text:match("^(%d%d?%d?)%.(%d%d?%d?)%.(%d%d?%d?)$")
    return major and major * 1000000 + minor * 1000 + patch
end

function Version.Own()
    return C_AddOns.GetAddOnMetadata(addonName, "Version") or "?"
end

-- What others may know of ours. A test copy such as 0.7.0-dev stays quiet, as nobody can download it.
function Version.Shared()
    local own = Version.Own()
    return Rank(own) and own or nil
end

local function OwnRank()
    return Rank((Version.Own():gsub("%-.*", ""))) or 0
end

-- True if the sender should hear from us that there is a newer version.
function Version.IsOlder(theirs)
    local rank = Rank(theirs)
    return rank ~= nil and Version.Shared() ~= nil and rank < OwnRank()
end

-- True if the sender can tell others about our version as well as we can.
function Version.IsCurrent(theirs)
    return (Rank(theirs) or -1) >= OwnRank()
end

-- nil if nobody has a newer one.
function Version.Newest()
    return newest
end

function Version.Heard(theirs)
    local rank = Rank(theirs)
    if not rank or rank <= OwnRank() or rank <= (Rank(newest) or 0) then return end
    newest = theirs
    if ns.db.toldVersion ~= theirs then -- one chat line for each new version
        ns.db.toldVersion = theirs
        ns.Print(("Version %s is out, and you have %s. Type /gman and open Info for the download link."):format(
            theirs, Version.Own()))
    end
    ns.Fire("changed")
end
