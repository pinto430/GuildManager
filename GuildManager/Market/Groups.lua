-- The ways the Market can group listings: by purpose, by player, or by the profession that provides the item.
local _, ns = ...

local Market, Members, Professions = ns.Market, ns.Members, ns.Professions

Market.GROUPINGS = {
    { key = "purpose", name = "By purpose" },
    { key = "player", name = "By player" },
    { key = "craft", name = "By profession" },
}

-- Skill lines of Herbalism, Mining and Skinning, shown as one group.
local GATHERING = { [182] = true, [186] = true, [393] = true }

-- Types of trade goods that hold what those professions provide: leather, metal and stone, herbs.
local GATHERED_TYPES = { [6] = true, [7] = true, [9] = true }

-- Gems from mining, which the game puts among other things.
local GEMS = {}
for _, id in ipairs({ 774, 818, 1206, 1210, 1529, 1705, 3864, 7909, 7910, 12361, 12363, 12364, 12799, 12800 }) do
    GEMS[id] = true
end

-- In those types, but made by another profession: cured hides, Enchanted Leather, refined salt and scales,
-- grinding stones, Arcanite and Enchanted Thorium Bars, and Sulfuron Ingots.
local NOT_GATHERED = {}
for _, id in ipairs({ 4231, 4233, 4236, 8172, 15407, 12810, 15409, 17967, 3470, 3478, 3486, 7966, 12644,
    12360, 12655, 17203 }) do
    NOT_GATHERED[id] = true
end

local function IsGathered(itemID)
    if not itemID or NOT_GATHERED[itemID] then return false end
    local class, subclass = select(6, C_Item.GetItemInfoInstant("item:" .. itemID))
    return GEMS[itemID] or class == Enum.ItemClass.Tradegoods and GATHERED_TYPES[subclass] or false
end

-- Our own professions, as { [skill line] = true }, with gathering = true for any of the gathering ones.
local function OwnLines()
    local lines, record = {}, Professions.Get(ns.me)
    for _, entry in ipairs(record and record.d.p or {}) do
        lines[GATHERING[entry.s] and "gathering" or entry.s] = true
    end
    return lines
end

local purposeRank = {}
for index, purpose in ipairs(Market.PURPOSES) do purposeRank[purpose.key] = index end

-- Each returns a group's key, name and rank. Groups are sorted by rank, then by name.
local GROUPERS = {
    purpose = function(listing)
        local key, name = Market.Purpose(listing)
        return key, name, purposeRank[key]
    end,
    player = function(listing)
        local main = Members.MainOf(listing.a)
        return main, main, main == Members.MainOf(ns.me) and 1 or 2
    end,
    craft = function(listing, own)
        local itemID = ns.ItemID(listing.d.it)
        local isGathered = IsGathered(itemID)
        local maker = not isGathered and Professions.Maker(itemID, listing.d.it.n) or nil
        if isGathered or maker and GATHERING[maker.line] then
            return "gathering", "Gathering", own.gathering and 1 or 3
        end
        if maker then return tostring(maker.line), maker.name, own[maker.line] and 1 or 2 end
        return "none", "No known crafter", 4
    end,
}

-- The key of the group a listing is in.
function Market.GroupKey(listing, grouping)
    return (GROUPERS[grouping](listing, OwnLines()))
end

-- Splits listings into groups, as { key, name, isOwn, listings, pending = how many are }. isOwn means that they are
-- ours, or that we have the profession; those come first.
function Market.Groups(listings, grouping)
    local groups, byKey, own = {}, {}, OwnLines()
    for _, listing in ipairs(listings) do
        local key, name, rank = GROUPERS[grouping](listing, own)
        local group = byKey[key]
        if not group then
            group = {
                key = key, name = name, rank = rank, isOwn = grouping ~= "purpose" and rank == 1,
                listings = {}, pending = 0,
            }
            byKey[key] = group
            table.insert(groups, group)
        end
        table.insert(group.listings, listing)
        if Market.Status(listing) == "pending" then group.pending = group.pending + 1 end
    end
    table.sort(groups, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return groups
end

-- "Bert Hill and 2 others can make this", or nil if we know of nobody.
function Market.MakersText(listing)
    local itemID = ns.ItemID(listing.d.it)
    local maker = Professions.Maker(itemID, listing.d.it.n)
    if not maker then return nil end
    local others = #maker.names - 1
    local first = maker.names[1]
    for _, name in ipairs(maker.names) do
        if name == ns.me then first = "You" end
    end
    return first .. (others > 0 and " and " .. ns.Count(others, "other") or "") .. " can make this"
end
