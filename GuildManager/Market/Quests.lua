-- Items that quests in the player's log or a recipe still need, for asking the guild.
-- Both come as a project:
--   { title, note and u purpose for its requests, items = { { i item ID or nil, n name, q still missing, have,
--     needed, crafters names of members who can make it, request our open request or nil,
--     isLoading if the game doesn't know its name yet } } }
local _, ns = ...

local Quests = {}
ns.Quests = Quests

local Market, Professions = ns.Market, ns.Professions

-- "0/4 Cured Rugged Hide" or "Cured Rugged Hide: 0/4" without the count.
local function ItemName(text)
    text = text:gsub("%d+%s*/%s*%d+", ""):gsub("：", "")
    return ns.CleanText(text:gsub("^[%s:]+", ""):gsub("[%s:]+$", ""), 60)
end

-- Our open request for an item, by ID or name, or nil.
local function MyRequest(itemID, name)
    for _, listing in ipairs(ns.Store.List("L")) do
        if Market.IsMine(listing) and listing.d.ty == "w"
            and (itemID and listing.d.it.i == itemID or listing.d.it.n:lower() == name:lower()) then
            return listing
        end
    end
end

-- What a quest in the log still needs.
-- The game only gives the names of items, so the ID is missing if neither the guild's recipes
-- nor ns.FindItem know the name.
local function QuestProject(questID, title)
    local quest = { id = questID, title = title, note = "For the quest " .. title, u = "quest", items = {} }
    for _, objective in ipairs(C_QuestLog.GetQuestObjectives(questID) or {}) do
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
                    needed = objective.numRequired, crafters = crafters, request = MyRequest(itemID, name),
                })
            end
        end
    end
    return quest.items[1] and quest or nil
end

-- A project for one quest, or nil if it needs no items.
function Quests.ForQuest(questID)
    local title = C_QuestLog.GetTitleForQuestID(questID)
    if not title or issecretvalue(title) then return nil end
    return QuestProject(questID, title)
end

-- A project for each quest that still needs items, in the order of the quest log.
function Quests.List()
    local list = {}
    for index = 1, (C_QuestLog.GetNumQuestLogEntries()) do
        local info = C_QuestLog.GetInfo(index)
        if info and not info.isHeader and not info.isHidden and not issecretvalue(info.title) then
            table.insert(list, QuestProject(info.questID, info.title))
        end
    end
    return list
end

-- A project for the ingredients of a recipe { id, name }, crafted a number of times. Lists all of
-- them, also those we have enough of (q is 0).
function Quests.ForRecipe(recipe, times)
    local project = { title = recipe.name, note = "To make " .. recipe.name, u = "craft", items = {} }
    for _, reagent in ipairs(Professions.Details(recipe.id).reagents) do
        local name = C_Item.GetItemNameByID(reagent.i)
        local needed, have = reagent.q * times, C_Item.GetItemCount(reagent.i, true)
        table.insert(project.items, {
            i = reagent.i, n = name or "Item " .. reagent.i, isLoading = not name,
            q = math.max(0, needed - have), have = have, needed = needed,
            crafters = name and Professions.Crafters(name) or {}, request = MyRequest(reagent.i, name or ""),
        })
    end
    return project
end

-- Posts a request without a price for each of the items. Returns how many were posted.
function Quests.Request(project, items)
    local posted = 0
    for _, item in ipairs(items) do
        local listing = Market.Save(nil, {
            ty = "w", it = { i = item.i, n = item.n, q = item.q }, pr = 0, n = project.note, u = project.u,
        })
        if listing then posted = posted + 1 end
    end
    return posted
end
