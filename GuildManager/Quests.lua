-- Items that quests in the player's log still need, for asking the guild.
local _, ns = ...

local Quests = {}
ns.Quests = Quests

local Market, Professions = ns.Market, ns.Professions

-- "0/4 Cured Rugged Hide" or "Cured Rugged Hide: 0/4" without the count.
local function ItemName(text)
    text = text:gsub("%d+%s*/%s*%d+", ""):gsub("：", "")
    return ns.CleanText(text:gsub("^[%s:]+", ""):gsub("[%s:]+$", ""), 60)
end

-- Our open request for an item by name, or nil.
local function MyRequest(name)
    for _, listing in ipairs(ns.Store.List("L")) do
        if Market.IsMine(listing) and listing.d.ty == "w" and listing.d.it.n:lower() == name:lower() then
            return listing
        end
    end
end

-- Quests that still need items, in the order of the quest log:
--   { id, title, items = { { i item ID or nil, n name, q still missing, have, needed,
--     crafters names of members who can make it, isRequested } } }
-- The game only gives the names of items, so the ID is missing if neither the guild's recipes
-- nor ns.FindItem know the name.
function Quests.List()
    local list = {}
    for index = 1, (C_QuestLog.GetNumQuestLogEntries()) do
        local info = C_QuestLog.GetInfo(index)
        if info and not info.isHeader and not info.isHidden and not issecretvalue(info.title) then
            local quest = { id = info.questID, title = info.title, items = {} }
            for _, objective in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
                local name = objective.type == "item" and not objective.finished
                    and not issecretvalue(objective.text) and ItemName(objective.text) or ""
                if name ~= "" then -- it's empty until the game has loaded the item
                    local crafters, made = Professions.Crafters(name)
                    local itemID = made or ns.FindItem(name)
                    -- The quest only counts bags; the bank counts for us too.
                    local have = math.max(objective.numFulfilled, itemID and C_Item.GetItemCount(itemID, true) or 0)
                    if have < objective.numRequired then
                        table.insert(quest.items, {
                            i = itemID, n = name, q = objective.numRequired - have, have = have,
                            needed = objective.numRequired, crafters = crafters, isRequested = MyRequest(name) ~= nil,
                        })
                    end
                end
            end
            if quest.items[1] then table.insert(list, quest) end
        end
    end
    return list
end

function Quests.Note(quest)
    return "For the quest " .. quest.title
end

-- Posts a request without a price for each of the items. Returns how many were posted.
function Quests.Request(quest, items)
    local posted = 0
    for _, item in ipairs(items) do
        local listing = Market.Save(nil, {
            ty = "w", it = { i = item.i, n = item.n, q = item.q }, pr = 0, n = Quests.Note(quest),
        })
        if listing then posted = posted + 1 end
    end
    return posted
end
