-- Who in the guild has which profession, and which recipes they know.
--
-- Skill levels can be read at any time. The game only lists recipes while that profession's
-- window is open, so they are read then and remembered. Each player has to open each of
-- their professions once.
local _, ns = ...

local Professions = {}
ns.Professions = Professions

local Store, Permissions = ns.Store, ns.Permissions

local LIFETIME = 90 * ns.DAY -- characters not played for this long drop off the list
local RENEW_BELOW = 60 * ns.DAY
local SKILL_INTERVAL = 15 * 60 -- leveling a profession is shared at most this often
local LOGIN_DELAY = 8
local MAX_PROFESSIONS, MAX_RECIPES = 10, 1500
local MAX_PACKED = 9000

-- Herbalism, Skinning and Fishing have no recipes. (Mining has smelting.)
local WITHOUT_RECIPES = { [182] = true, [393] = true, [356] = true }

-- Specializations are spells a character knows: { spell ID, skill line, English name, spell of
-- the specialization it builds on }. IDs were checked against Wowhead's Forever pages.
local SPECIALIZATIONS = {
    { 9788, 164, "Armorsmith" }, { 9787, 164, "Weaponsmith" },
    { 17041, 164, "Master Axesmith", 9787 }, { 17040, 164, "Master Hammersmith", 9787 },
    { 17039, 164, "Master Swordsmith", 9787 },
    { 10656, 165, "Dragonscale Leatherworking" }, { 10658, 165, "Elemental Leatherworking" },
    { 10660, 165, "Tribal Leatherworking" },
    { 20219, 202, "Gnomish Engineer" }, { 20222, 202, "Goblin Engineer" },
}

-- Recipe IDs are sorted and stored as the differences between them, in hexadecimal.
local function Pack(ids)
    table.sort(ids)
    local parts, last = {}, 0
    for index = 1, math.min(#ids, MAX_RECIPES) do
        table.insert(parts, ("%x"):format(ids[index] - last))
        last = ids[index]
    end
    return table.concat(parts, " ")
end

local function Unpack(text)
    local ids, last = {}, 0
    for part in text:gmatch("%x+") do
        local value = #part <= 7 and tonumber(part, 16)
        if not value or #ids >= MAX_RECIPES then break end
        last = last + value
        table.insert(ids, last)
    end
    return ids
end

-- Contents: c class, p professions { s skill line ID, n name, k skill, m highest skill,
-- r packed recipe IDs, or nil if that window hasn't been opened yet,
-- z specialization spell IDs, or nil if none }
Store.DefineKind("P", false, function(data)
    if type(data.p) ~= "table" then return nil end
    local clean, seen = { p = {} }, {}
    clean.c = ns.CleanClass(data.c)
    for index = 1, MAX_PROFESSIONS do
        local entry = data.p[index]
        local line = type(entry) == "table" and ns.CleanInteger(entry.s, 1, 2 ^ 31 - 1)
        local name = line and ns.CleanText(entry.n, 40) or ""
        if name ~= "" and not seen[line] then
            seen[line] = true
            local recipes = entry.r
            if type(recipes) ~= "string" or #recipes > MAX_PACKED or recipes:find("[^%x ]") then recipes = nil end
            local has, known = {}, {}
            for slot = 1, type(entry.z) == "table" and #SPECIALIZATIONS or 0 do
                if entry.z[slot] then has[entry.z[slot]] = true end
            end
            for _, special in ipairs(SPECIALIZATIONS) do
                if has[special[1]] and special[2] == line then table.insert(known, special[1]) end
            end
            table.insert(clean.p, {
                s = line, n = name, r = recipes, z = known[1] and known or nil,
                k = ns.CleanInteger(entry.k, 0, 9999) or 0, m = ns.CleanInteger(entry.m, 0, 9999) or 0,
            })
        end
    end
    return clean.p[1] and clean or nil
end)

-- Reading ------------------------------------------------------------------------------

function Professions.HasRecipes(line)
    return not WITHOUT_RECIPES[line]
end

-- An entry's specialization, such as "Goblin Engineer" or "Tribal", or nil. Names come from
-- the game, without the profession's own name.
function Professions.Specialization(entry)
    local has, names = {}, {}
    for _, id in ipairs(entry.z or {}) do has[id] = true end
    for _, special in ipairs(SPECIALIZATIONS) do -- a master smith's also covers Weaponsmith
        if has[special[1]] and special[4] then has[special[4]] = nil end
    end
    for _, special in ipairs(SPECIALIZATIONS) do
        if has[special[1]] then
            local name = C_Spell.GetSpellName(special[1])
            if not name or name == "" or issecretvalue(name) then name = special[3] end
            local from, to = name:find(entry.n, 1, true)
            local short = from and strtrim(name:sub(1, from - 1) .. name:sub(to + 1)) or name
            table.insert(names, short ~= "" and short or name)
        end
    end
    return names[1] and table.concat(names, ", ") or nil
end

-- What someone shared about their professions, or nil.
function Professions.Get(name)
    return Store.GetLive(name .. "/professions")
end

-- Everyone in the guild who shared their professions: those online first, then by name.
function Professions.List()
    local list = {}
    for _, record in ipairs(Store.List("P")) do
        if Permissions.IsMember(record.a) then table.insert(list, record) end
    end
    ns.Members.SortByOnline(list)
    return list
end

-- Recipe names come from the game, so everyone sees them in their own language.
local names, requested = {}, {}

local function RecipeName(id)
    if names[id] then return names[id] end
    local name = C_Spell.GetSpellName(id)
    if name and name ~= "" and not issecretvalue(name) then
        names[id] = name
        return name
    end
    if not requested[id] then
        requested[id] = true
        C_Spell.RequestLoadSpellData(id)
    end
    return "Recipe " .. id
end

local unpacked = setmetatable({}, { __mode = "k" })

-- Recipe IDs of one entry of a record's p list, or nil if they aren't known yet.
function Professions.Recipes(entry)
    if not entry.r then return nil end
    if not unpacked[entry] then unpacked[entry] = Unpack(entry.r) end
    return unpacked[entry]
end

-- Recipes of an entry whose name contains the text, as { id, name }, by name.
function Professions.Find(entry, text)
    local found = {}
    text = text:lower()
    for _, id in ipairs(Professions.Recipes(entry) or {}) do
        local name = RecipeName(id)
        if text == "" or name:lower():find(text, 1, true) then
            table.insert(found, { id = id, name = name })
        end
    end
    table.sort(found, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return found
end

-- Every profession in the guild with its members, by name:
--   { line, name, members = { { record, entry, isOnline, matches } } }
-- Members are listed online first (on any character), then by skill. With a search text, only
-- those whose name, main, profession, specialization or recipes match are listed.
-- matches is the number of matching recipes.
function Professions.Groups(search)
    local groups, byLine = {}, {}
    local text = search:lower()
    for _, record in ipairs(Professions.List()) do
        local isOnline = ns.Members.OnlineAs(record.a) ~= nil
        local people = record.a .. "\n" .. (ns.Members.AltOf(record.a) or "")
        local nameMatches = people:lower():find(text, 1, true) ~= nil
        for _, entry in ipairs(record.d.p) do
            local matches = search ~= "" and #Professions.Find(entry, search) or 0
            local words = (entry.n .. "\n" .. (Professions.Specialization(entry) or "")):lower()
            if nameMatches or matches > 0 or words:find(text, 1, true) then
                local group = byLine[entry.s]
                if not group then
                    group = { line = entry.s, name = entry.n, members = {} }
                    byLine[entry.s] = group
                    table.insert(groups, group)
                end
                table.insert(group.members, {
                    record = record, entry = entry, isOnline = isOnline,
                    matches = matches > 0 and matches or nil,
                })
            end
        end
    end
    table.sort(groups, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.line < b.line
    end)
    for _, group in ipairs(groups) do
        table.sort(group.members, function(a, b)
            if a.isOnline ~= b.isOnline then return a.isOnline end
            if a.entry.k ~= b.entry.k then return a.entry.k > b.entry.k end
            return a.record.a < b.record.a
        end)
    end
    return groups
end

-- Members who can make an item, by the exact name of its recipe, and the item's ID if known.
function Professions.Crafters(itemName)
    local names, itemID, wanted = {}, nil, itemName:lower()
    for _, record in ipairs(Professions.List()) do
        for _, entry in ipairs(record.d.p) do
            for _, id in ipairs(Professions.Recipes(entry) or {}) do
                if RecipeName(id):lower() == wanted then
                    itemID = itemID or Professions.Details(id).item
                    if names[#names] ~= record.a then table.insert(names, record.a) end
                end
            end
        end
    end
    return names, itemID
end

-- What a recipe makes and needs: { icon, item, reagents = { { i item ID, q quantity } } }.
function Professions.Details(id)
    local details = { reagents = {} }
    local schematic = C_TradeSkillUI.GetRecipeSchematic(id, false)
    if schematic then
        details.icon, details.item = schematic.icon, schematic.outputItemID
        for _, slot in ipairs(schematic.reagentSlotSchematics) do
            local reagent = slot.required and slot.reagents[1]
            if reagent and reagent.itemID then
                table.insert(details.reagents, { i = reagent.itemID, q = slot.quantityRequired })
            end
        end
    end
    details.icon = details.icon or C_Spell.GetSpellTexture(id)
    return details
end

-- What each recipe makes: [recipe ID] = item ID, or false for none. It never changes.
local outputs = {}
local makers -- [item ID] = { line, name of the profession, names of members who know a recipe for it }

local function OutputOf(id)
    if outputs[id] == nil then outputs[id] = Professions.Details(id).item or false end
    return outputs[id]
end

-- Who can make an item, as { line, name of the profession, names }, or nil. Without an item ID, as for
-- enchants, it goes by the recipe's name.
function Professions.Maker(itemID, itemName)
    if itemID and makers then return makers[itemID] end
    local found, wanted = {}, itemName:lower()
    for _, record in ipairs(Professions.List()) do
        for _, entry in ipairs(record.d.p) do
            for _, id in ipairs(Professions.Recipes(entry) or {}) do
                local key = itemID and OutputOf(id) or not itemID and RecipeName(id):lower() == wanted and wanted
                if key then
                    local maker = found[key] or { line = entry.s, name = entry.n, names = {} }
                    found[key] = maker
                    if maker.line == entry.s and maker.names[#maker.names] ~= record.a then
                        table.insert(maker.names, record.a)
                    end
                end
            end
        end
    end
    if itemID then makers = found end
    return found[itemID or wanted]
end

ns.On("changed", function() makers = nil end)

-- Our own --------------------------------------------------------------------------------

-- Recipes are saved per character: [skill line] = packed IDs.
local function SavedRecipes()
    local guid = UnitGUID("player")
    ns.db.recipes[guid] = ns.db.recipes[guid] or {}
    return ns.db.recipes[guid]
end

local function KnownSpecializations(line)
    local known = {}
    for _, special in ipairs(SPECIALIZATIONS) do
        if special[2] == line and C_SpellBook.IsSpellKnown(special[1]) then table.insert(known, special[1]) end
    end
    return known[1] and known or nil
end

local function ReadProfessions()
    local list, slots = {}, { GetProfessions() }
    local saved = SavedRecipes()
    for index = 1, MAX_PROFESSIONS do -- slots can have gaps
        if slots[index] then
            local name, _, rank, maxRank, _, _, line = GetProfessionInfo(slots[index])
            if name and line then
                table.insert(list, {
                    s = line, n = name, k = rank, m = maxRank, r = saved[line], z = KnownSpecializations(line),
                })
            end
        end
    end
    table.sort(list, function(a, b) return a.s < b.s end)
    return list
end

-- "now" if something important changed, "later" if only skill levels did.
local function Compare(old, new)
    old, new = old.p, new.p
    if #old ~= #new then return "now" end
    local change
    for index, entry in ipairs(new) do
        local before = old[index]
        if before.s ~= entry.s or before.r ~= entry.r
            or table.concat(before.z or {}, ",") ~= table.concat(entry.z or {}, ",") then
            return "now"
        end
        if before.k ~= entry.k or before.m ~= entry.m then change = "later" end
    end
    return change
end

local RULES = {
    name = "professions", lifetime = LIFETIME, renewBelow = RENEW_BELOW, interval = SKILL_INTERVAL, compare = Compare,
}

local function Share()
    if not ns.me or not Store.IsOpen() then return end
    local list = ReadProfessions()
    -- Also empty when the game hasn't loaded them yet, so never share that.
    if not list[1] then return end
    Store.PutOwn("P", { c = ns.myClass, p = list }, RULES)
end
function RULES.again() Share() end

Professions.Mine = ReadProfessions

-- Opens the game's window for one of our professions, which also reads its recipes.
function Professions.OpenWindow(line)
    if InCombatLockdown() then
        ns.Print("Profession windows can't be opened in combat.")
    elseif not C_TradeSkillUI.OpenTradeSkill(line) then
        ns.Print("The game didn't open that window. Open it from your professions book instead.")
    end
end

-- Our professions whose recipes haven't been read yet, as a list of names.
function Professions.Unread()
    local list = {}
    for _, entry in ipairs(ReadProfessions()) do
        if not entry.r and Professions.HasRecipes(entry.s) then table.insert(list, entry.n) end
    end
    return list
end

-- The game numbers a profession and its parts differently, so try each number it gives.
local function MyLine(...)
    for index = 1, select("#", ...) do
        local info = select(index, ...)
        for _, entry in ipairs(ReadProfessions()) do
            if info and (entry.s == info.professionID or entry.s == info.parentProfessionID) then return entry.s end
        end
    end
end

-- Reads the open profession window, unless it shows someone else's recipes.
local function ReadWindow()
    local TradeSkill = C_TradeSkillUI
    if not TradeSkill.IsTradeSkillReady() or TradeSkill.IsDataSourceChanging() or TradeSkill.IsTradeSkillLinked()
        or TradeSkill.IsTradeSkillGuild() or TradeSkill.IsTradeSkillGuildMember() or TradeSkill.IsNPCCrafting() then
        return
    end
    local line = MyLine(TradeSkill.GetBaseProfessionInfo(), TradeSkill.GetChildProfessionInfo())
    if not line then return end
    local ids, seen = {}, {}
    -- The first ignores the window's search and filters. Blizzard's own code only uses the second.
    local GetIDs = TradeSkill.GetAllRecipeIDs or TradeSkill.GetFilteredRecipeIDs
    for _, id in ipairs(GetIDs()) do
        local info = TradeSkill.GetRecipeInfo(id)
        if info and info.learned and not info.isDummyRecipe and not info.isRecraft and not seen[id] then
            seen[id] = true
            table.insert(ids, id)
        end
    end
    if not ids[1] then return end
    SavedRecipes()[line] = Pack(ids)
    Share()
    ns.Fire("changed")
end

-- A recipe learned while its window is closed.
local function AddRecipe(id)
    local line = MyLine(C_TradeSkillUI.GetProfessionInfoByRecipeID(id))
    local saved = line and SavedRecipes()[line]
    if not saved then return end -- opening the window will read them all
    local ids = Unpack(saved)
    for _, known in ipairs(ids) do
        if known == id then return end
    end
    table.insert(ids, id)
    SavedRecipes()[line] = Pack(ids)
    Share()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("SKILL_LINES_CHANGED")
events:RegisterEvent("SPELLS_CHANGED") -- learning a specialization
events:RegisterEvent("TRADE_SKILL_SHOW")
events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
events:RegisterEvent("NEW_RECIPE_LEARNED")
events:RegisterEvent("SPELL_DATA_LOAD_RESULT")
events:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "SPELL_DATA_LOAD_RESULT" then
        if not issecretvalue(arg1) and requested[arg1] and arg2 then ns.Fire("changed") end
    elseif event == "NEW_RECIPE_LEARNED" then
        AddRecipe(arg1)
    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then
        ns.Soon(0.5, ReadWindow)
    else
        ns.Soon(LOGIN_DELAY, Share)
    end
end)
