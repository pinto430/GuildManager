-- Default raid setups, and recommended consumables for every spec.
--
-- Raids and sizes: Blizzard's December 9, 2026 raid launch. Blizzard publishes no
-- recommended roles, so the spots are starting points based on community guides.
-- Consumables: hardcorehelper.com's per-spec lists (December 8, 2026), with item IDs
-- checked against Forever client data. Quantities are our own estimates.
-- To add a raid, add an entry to Profiles.RAIDS. Its key is shared with other members,
-- so never change or reuse one.
local _, ns = ...

local Profiles = {}
ns.Profiles = Profiles

-- Protection potions follow the damage the bosses deal, see docs/raids.md.
local AMULET, REPAIR_BOT = 16309, 18232
local FIRE = { 13457, "Greater Fire Protection Potion" }
local FROST = { 13456, "Greater Frost Protection Potion" }
local NATURE = { 13458, "Greater Nature Protection Potion" }
local SHADOW = { 13459, "Greater Shadow Protection Potion" }
local ARCANE = { 13461, "Greater Arcane Protection Potion" }

-- map: the game's map number, for lockouts.
-- hours: rough length, used for quantities. hyjal: the "Natural" flasks work fully there.
-- items: what each player brings, as { itemID, name, quantity }.
-- shared: what the raid needs in total, no matter who brings it.
Profiles.RAIDS = {
    {
        key = "barrow", map = 3052, name = "Barrow Deeps", size = 10, T = 2, H = 3, D = 5, hours = 2, hyjal = true,
        items = { { FROST[1], FROST[2], 2 }, { NATURE[1], NATURE[2], 2 }, { ARCANE[1], ARCANE[2], 2 } },
        shared = { { REPAIR_BOT, "Field Repair Bot 74A", 1 } },
    },
    {
        key = "hyjal", map = 2981, name = "Hyjal Summit", size = 20, T = 2, H = 5, D = 13, hours = 3, hyjal = true,
        items = { { NATURE[1], NATURE[2], 4 }, { SHADOW[1], SHADOW[2], 2 } },
        shared = { { REPAIR_BOT, "Field Repair Bot 74A", 2 } },
    },
    {
        key = "onyxia", map = 249, name = "Onyxia's Lair", size = 40, T = 3, H = 10, D = 27, hours = 1, hyjal = false,
        items = { { AMULET, "Drakefire Amulet", 1 }, { FIRE[1], FIRE[2], 2 } },
        shared = { { REPAIR_BOT, "Field Repair Bot 74A", 1 } },
    },
}

Profiles.CLASSES = {
    { key = "DRUID", name = "Druid" }, { key = "HUNTER", name = "Hunter" }, { key = "MAGE", name = "Mage" },
    { key = "PALADIN", name = "Paladin" }, { key = "PRIEST", name = "Priest" }, { key = "ROGUE", name = "Rogue" },
    { key = "SHAMAN", name = "Shaman" }, { key = "WARLOCK", name = "Warlock" },
    { key = "WARRIOR", name = "Warrior" },
}

-- Who a required item is for. RAID is a total that anyone can bring a part of.
Profiles.SHARED = "RAID"
Profiles.AUDIENCES = {
    { key = "ALL", name = "Everyone" }, { key = Profiles.SHARED, name = "Raid total" },
    { key = "T", name = "Tanks" }, { key = "H", name = "Healers" }, { key = "D", name = "Damage" },
}
for _, class in ipairs(Profiles.CLASSES) do
    table.insert(Profiles.AUDIENCES, { key = class.key, name = class.name .. "s" })
end

-- English names, shown until the game has loaded the item.
local NAMES = {
    [6373] = "Elixir of Fire Power", [9179] = "Elixir of Greater Intellect",
    [9187] = "Elixir of Greater Agility", [9206] = "Elixir of Greater Strength",
    [9264] = "Elixir of Shadow Power", [12404] = "Dense Sharpening Stone", [12662] = "Demonic Rune",
    [13442] = "Mighty Rage Potion", [13444] = "Major Mana Potion", [13446] = "Major Healing Potion",
    [13452] = "Elixir of the Mongoose", [13453] = "Elixir of Brute Force", [13454] = "Greater Arcane Elixir",
    [13455] = "Greater Stoneshield Potion", [13510] = "Flask of the Titans",
    [13511] = "Flask of Distilled Wisdom", [13512] = "Flask of Supreme Power",
    [13932] = "Poached Sunscale Salmon", [13935] = "Baked Salmon", [17708] = "Elixir of Frost Power",
    [18262] = "Elemental Sharpening Stone", [20748] = "Brilliant Mana Oil", [20749] = "Brilliant Wizard Oil",
    [21023] = "Dirge's Kickin' Chimaerok Chops", [246948] = "Distilled Firewater", [249870] = "Sage's Tea",
    [250069] = "Flank au Poivre", [250328] = "Elixir of Cunning", [250329] = "Elixir of the Phalanx",
    [250333] = "Greater Cleric's Elixir", [250337] = "Elixir of the Owl", [250338] = "Elixir of Sages",
    [250341] = "Greater Mageblood Elixir", [250343] = "Elixir of Nature Power",
    [250351] = "Elixir of the Grizzly", [250937] = "Major Spellblasting Potion",
    [250943] = "Major Frenzy Potion", [250949] = "Major Mender's Potion",
    [274274] = "Flask of Natural Aggression", [274275] = "Flask of Natural Precision",
}

local TITANS = 13510
local AGGRESSION, PRECISION = 274274, 274275 -- outside the Hyjal raids, Titans is better
local FIREWATER = 246948

-- flask, elixirs, food, weapon, potions
local SPECS = {
    { "arms", "WARRIOR", "D", "Arms Warrior",
        AGGRESSION, { 250351, 246948, 9187 }, 13932, 18262, { 13446, 13442 } },
    { "fury", "WARRIOR", "D", "Fury Warrior",
        PRECISION, { 250351, 246948, 9187 }, 13932, 18262, { 13446, 13442 } },
    { "protwar", "WARRIOR", "T", "Protection Warrior",
        TITANS, { 250329, 13453, 13452 }, 21023, 12404, { 13446, 13455 } },
    { "holypal", "PALADIN", "H", "Holy Paladin",
        13511, { 250333, 250341, 250337 }, 249870, 20748, { 13446, 13444, 250949, 12662 } },
    { "protpal", "PALADIN", "T", "Protection Paladin",
        TITANS, { 250329, 13453, 250328 }, 21023, 20749, { 13446, 13444, 13455, 12662 } },
    { "ret", "PALADIN", "D", "Retribution Paladin",
        13512, { 250351, 250328, 246948 }, 13932, 12404, { 13446, 13444, 250943, 12662 } },
    { "bm", "HUNTER", "D", "Beast Mastery Hunter",
        AGGRESSION, { 13452 }, 250069, nil, { 13446, 13444, 250943, 12662 } },
    { "mm", "HUNTER", "D", "Marksmanship Hunter",
        AGGRESSION, { 13452, 9179 }, 250069, nil, { 13446, 13444, 250943, 12662 } },
    { "surv", "HUNTER", "D", "Survival Hunter",
        AGGRESSION, { 13452, 246948, 9206 }, 250069, 12404, { 13446, 13444, 250943, 12662 } },
    { "assa", "ROGUE", "D", "Assassination Rogue",
        PRECISION, { 13452, 246948, 9206 }, 13932, 18262, { 13446, 250943 } },
    { "combat", "ROGUE", "D", "Combat Rogue",
        PRECISION, { 13452, 246948, 9206 }, 13932, 12404, { 13446, 250943 } },
    { "sub", "ROGUE", "D", "Subtlety Rogue",
        PRECISION, { 13452, 246948, 9206 }, 13932, 12404, { 13446, 250943 } },
    { "disc", "PRIEST", "H", "Discipline Priest",
        13511, { 250333, 250341, 250337 }, 249870, 20748, { 13446, 13444, 250949, 12662 } },
    { "holypri", "PRIEST", "H", "Holy Priest",
        13511, { 250333, 250341, 250338 }, 249870, 20748, { 13446, 13444, 250949, 12662 } },
    { "shadow", "PRIEST", "D", "Shadow Priest",
        13512, { 9264, 13454, 250337 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "ele", "SHAMAN", "D", "Elemental Shaman",
        13512, { 250343, 13454, 250337 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "enh", "SHAMAN", "D", "Enhancement Shaman",
        13512, { 250351, 250328, 246948 }, 13932, nil, { 13446, 13444, 250943, 12662 } },
    { "restosha", "SHAMAN", "H", "Restoration Shaman",
        13511, { 250341, 250333, 250337 }, 249870, 20748, { 13446, 13444, 250949, 12662 } },
    { "arcane", "MAGE", "D", "Arcane Mage",
        13512, { 250337, 13454, 250341 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "fire", "MAGE", "D", "Fire Mage",
        13512, { 13454, 250337, 6373 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "frost", "MAGE", "D", "Frost Mage",
        13512, { 13454, 250337, 17708 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "affli", "WARLOCK", "D", "Affliction Warlock",
        13512, { 9264, 13454, 250337 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "demo", "WARLOCK", "D", "Demonology Warlock",
        13512, { 9264, 13454, 250337 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "destro", "WARLOCK", "D", "Destruction Warlock",
        13512, { 9264, 13454, 250337 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "balance", "DRUID", "D", "Balance Druid",
        13512, { 13454, 250337, 250343 }, 13935, 20749, { 13446, 13444, 250937, 12662 } },
    { "cat", "DRUID", "D", "Feral Druid (cat)",
        PRECISION, { 13452, 9206, 246948 }, 13932, nil, { 13446, 250943 } },
    { "bear", "DRUID", "T", "Feral Druid (bear)",
        TITANS, { 250329, 13453, 13452 }, 21023, nil, { 13446, 13455 } },
    { "restodru", "DRUID", "H", "Restoration Druid",
        13511, { 250333, 250341, 250338 }, 249870, 20748, { 13446, 13444, 250949, 12662 } },
}

local raidByKey, audienceByKey, specByKey = {}, {}, {}
for _, raid in ipairs(Profiles.RAIDS) do raidByKey[raid.key] = raid end
for _, audience in ipairs(Profiles.AUDIENCES) do audienceByKey[audience.key] = audience end
Profiles.SPECS = {}
for _, row in ipairs(SPECS) do
    local spec = {
        key = row[1], class = row[2], role = row[3], name = row[4],
        flask = row[5], elixirs = row[6], food = row[7], weapon = row[8], potions = row[9],
    }
    table.insert(Profiles.SPECS, spec)
    specByKey[spec.key] = spec
end

function Profiles.Raid(key)
    return key and raidByKey[key]
end

function Profiles.Audience(key)
    return audienceByKey[key]
end

function Profiles.Spec(key)
    return key and specByKey[key]
end

-- The spec without its class, for places where a name's color already shows that.
function Profiles.ShortName(spec)
    for _, class in ipairs(Profiles.CLASSES) do
        if class.key == spec.class then return (spec.name:gsub(" " .. class.name, "")) end
    end
end

-- What a raid needs, as items ready for the raid form.
function Profiles.RaidItems(profile)
    local items = {}
    for _, row in ipairs(profile.items) do
        table.insert(items, { i = row[1], n = row[2], q = row[3] })
    end
    for _, row in ipairs(profile.shared) do
        table.insert(items, { i = row[1], n = row[2], q = row[3], f = Profiles.SHARED })
    end
    return items
end

-- True if a required item applies to a spec, or to anything with a role and a class.
function Profiles.AppliesTo(item, spec)
    return not item.f or item.f == Profiles.SHARED or item.f == spec.role or item.f == spec.class
end

-- Consumables for a spec in a raid. Amounts follow from how long each effect lasts:
-- flasks 2 hours, elixirs 1 hour, firewater, stones and oils 30 minutes, food 15 minutes.
function Profiles.Consumables(profile, spec)
    local items, hours = {}, profile.hours
    local function Add(itemID, quantity)
        table.insert(items, { i = itemID, n = NAMES[itemID], q = quantity })
    end
    local flask = spec.flask
    if not profile.hyjal and (flask == AGGRESSION or flask == PRECISION) then flask = TITANS end
    Add(flask, math.ceil(hours / 2))
    for _, itemID in ipairs(spec.elixirs) do
        Add(itemID, itemID == FIREWATER and hours * 2 or hours)
    end
    Add(spec.food, hours * 4)
    if spec.weapon then Add(spec.weapon, hours * 2) end
    for _, itemID in ipairs(spec.potions) do Add(itemID, hours * 5) end
    return items
end

-- The player's dual spec, as chosen in setup: { s primary, o secondary }, spec keys or nil.
-- The game doesn't tell which specs a player's talents amount to.
function Profiles.OwnSpecs()
    local guid = UnitGUID("player")
    ns.db.members[guid] = ns.db.members[guid] or {}
    return ns.db.members[guid]
end

-- The player's spec for a role, or their primary one if no role is given. Their dual spec
-- goes first, then the spec they last looked at, then the first that fits.
function Profiles.MySpec(role)
    local own, chosen = Profiles.OwnSpecs(), Profiles.Spec(ns.db.specs[ns.me])
    local primary, secondary = Profiles.Spec(own.s), Profiles.Spec(own.o)
    if not role and primary then return primary end
    -- With two specs for the same role, keep the one they last looked at.
    if chosen and chosen.role == role and (chosen == primary or chosen == secondary) then return chosen end
    if primary and primary.role == role then return primary end
    if secondary and secondary.role == role then return secondary end
    if chosen and (not role or chosen.role == role) then return chosen end
    local fallback
    for _, spec in ipairs(Profiles.SPECS) do
        if spec.class == ns.myClass then
            if spec.role == role then return spec end
            fallback = fallback or spec
        end
    end
    return chosen or fallback or Profiles.SPECS[1]
end

-- Only our own class is remembered, so looking at another class changes nothing.
function Profiles.RememberSpec(key)
    local spec = Profiles.Spec(key)
    if spec and spec.class == ns.myClass then ns.db.specs[ns.me] = key end
end
