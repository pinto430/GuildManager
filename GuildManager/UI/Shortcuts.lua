-- Ways to ask the guild for items from the game's own windows: right-clicking a quest, or a material in the
-- profession window, shows the addon's icon at the cursor. Nothing opens until that is clicked.
--
-- The icon is our own rather than a line in the game's menu. Addons touching those menus can stop the game from
-- marking or promoting players (see UI.Dropdown).
local _, ns = ...

local UI, Quests, Permissions = ns.UI, ns.Quests, ns.Permissions

local STAYS = 8 -- seconds, if the player does nothing with it

-- The icon -------------------------------------------------------------------------------

local popup

local function CanRequest()
    return ns.Store.IsOpen() and Permissions.Can(ns.me, "request")
end

local function HidePopup()
    if popup then popup:Hide() end
end

-- lines: the tooltip. onClick() runs after the icon is gone.
local function ShowPopup(lines, onClick)
    if not popup then
        popup = UI.RoundButton(UIParent)
        popup:SetFrameStrata("FULLSCREEN_DIALOG")
        popup:SetClampedToScreen(true)
        popup:SetScript("OnClick", function()
            popup:Hide()
            popup.onClick()
        end)
        UI.Tooltip(popup, function()
            GameTooltip:SetText("Guild Manager")
            for _, line in ipairs(popup.lines) do GameTooltip:AddLine(line, 1, 1, 1) end
        end)
    end
    popup.lines, popup.onClick = lines, onClick
    -- The game's menu opens down from the cursor, so this goes above it.
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    popup:ClearAllPoints()
    popup:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / scale, y / scale + 6)
    popup:Show()
    popup.opened = (popup.opened or 0) + 1
    local opened = popup.opened
    C_Timer.After(STAYS, function()
        if popup.opened == opened and not popup:IsMouseOver() then popup:Hide() end
    end)
end

-- Quests ---------------------------------------------------------------------------------

-- Whether a quest still needs something that others can give us.
local function NeedsItems(questID)
    local project = Quests.ForQuest(questID)
    for _, item in ipairs(project and project.items or {}) do
        if not (item.i and UI.IsBound(item.i)) then return true end
    end
    return false
end

local function OnQuestClick(questID)
    HidePopup()
    if ns.AnySecret(questID) or type(questID) ~= "number" or not CanRequest() or not NeedsItems(questID) then return end
    ShowPopup({ "Request this quest's items from the guild" }, function() ns.OpenQuestItems(questID) end)
end

-- Materials ------------------------------------------------------------------------------

local form -- the recipe in the profession window

local function Materials()
    return form.reagentSlots and form.reagentSlots[Enum.CraftingReagentType.Basic] or {}
end

local function MaterialID(slot)
    local schematic = slot:GetReagentSlotSchematic()
    local reagent = schematic and schematic.reagents[1]
    return reagent and reagent.itemID
end

local function RequestMaterial(recipe, itemID)
    local project = Quests.ForRecipe(recipe, 1)
    for _, item in ipairs(project.items) do
        if item.i == itemID then
            if item.request then
                ns.OpenListing(item.request.id)
            else
                ns.OpenRequestForm({
                    item = { i = itemID, n = item.n, q = item.q > 0 and item.q or item.needed },
                    note = project.note, purpose = project.u,
                })
            end
            return
        end
    end
end

-- Whether others can send us the material in this slot.
local function CanRequestMaterial(slot)
    local itemID = MaterialID(slot)
    return itemID ~= nil and CanRequest() and not UI.IsBound(itemID)
end

-- The game sets up the slots again for each recipe, which drops what we added to their tooltips.
local function AddHints()
    for _, slot in ipairs(Materials()) do
        slot.Button:HookScript("OnEnter", function(button)
            if not CanRequestMaterial(slot) or not GameTooltip:IsOwned(button) then return end
            GameTooltip:AddLine("Right-click to request from the guild")
            GameTooltip:Show()
        end)
    end
end

local function OnMouseDown(mouseButton)
    if mouseButton ~= "RightButton" or not form or not form:IsVisible() then return end
    for _, slot in ipairs(Materials()) do
        -- Unlike IsMouseOver, this is false if another window covers it.
        if slot.Button:IsMouseMotionFocus() and CanRequestMaterial(slot) then
            local itemID = MaterialID(slot)
            local recipe = { id = form.recipeSchematic.recipeID, name = form.recipeSchematic.name }
            local lines = { "Request this material from the guild", "Shift-click: all materials of this recipe" }
            ShowPopup(lines, function()
                if IsShiftKeyDown() then ns.OpenIngredients(recipe) else RequestMaterial(recipe, itemID) end
            end)
            return
        end
    end
end

-- The game's windows ---------------------------------------------------------------------

local function FindForm()
    if form or not C_AddOns.IsAddOnLoaded("Blizzard_Professions") then return end
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    form = page and page.SchematicForm
    if form then hooksecurefunc(form, "Init", AddHints) end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("GLOBAL_MOUSE_DOWN")
events:SetScript("OnEvent", function(_, event, arg1)
    if event == "GLOBAL_MOUSE_DOWN" then
        if popup and not popup:IsMouseOver() then popup:Hide() end
        OnMouseDown(arg1)
    elseif event == "PLAYER_LOGIN" then
        if QuestMapLogTitleButton_CreateContextMenu then
            hooksecurefunc("QuestMapLogTitleButton_CreateContextMenu", function(title) OnQuestClick(title.questID) end)
        end
        if QuestObjectiveTracker then
            hooksecurefunc(QuestObjectiveTracker, "OnBlockHeaderClick", function(_, block, mouseButton)
                if mouseButton == "RightButton" then OnQuestClick(block.id) end
            end)
        end
        FindForm()
    elseif arg1 == "Blizzard_Professions" then
        FindForm()
    end
end)
