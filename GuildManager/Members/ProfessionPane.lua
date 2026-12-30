-- Professions view of the Members tab: every profession with its members below, and the recipes of the selected one.
local _, ns = ...

local UI, Professions, Permissions, Members = ns.UI, ns.Professions, ns.Permissions, ns.Members

local LIST_WIDTH = 390

-- A row is either a profession heading or one of its members.
local function CreateMemberRow(pane)
    return function(row)
        UI.MakeSelectable(row)
        row.band = row:CreateTexture(nil, "BACKGROUND")
        row.band:SetAllPoints()
        row.band:SetColorTexture(1, 1, 1, 0.08)
        row.heading = UI.Label(row, "", "GameFontNormal")
        row.heading:SetPoint("LEFT", 8, 0)
        row.count = UI.Label(row, "", "GameFontDisableSmall")
        row.count:SetPoint("RIGHT", -8, 0)
        row.name = UI.Label(row, "", "GameFontHighlight")
        row.name:SetPoint("LEFT", 26, 0)
        row.name:SetWidth(150)
        row.name:SetWordWrap(false)
        row.skill = UI.Label(row, "", "GameFontHighlightSmall")
        row.skill:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
        row.special = UI.Label(row, "", "GameFontNormalSmall")
        row.special:SetPoint("LEFT", 212, 0)
        row.special:SetWidth(115)
        row.special:SetWordWrap(false)
        row.online = UI.Label(row, "", "GameFontHighlightSmall")
        row.online:SetPoint("RIGHT", -8, 0)
        row:SetScript("OnClick", function()
            local item = row.item
            if item.group then
                local line = item.group.line
                pane.collapsed[line] = not pane.collapsed[line] or nil
            else
                pane.selectedID, pane.selectedLine = item.record.id, item.entry.s
            end
            pane:Refresh()
        end)
        row:SetScript("OnEnter", function()
            local main = row.item.record and Members.AltOf(row.item.record.a)
            if not main then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:SetText(row.item.record.a)
            GameTooltip:AddLine("Alt of " .. main, 1, 1, 1)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
end

local function UpdateMemberRow(pane)
    return function(row, item)
        local group = item.group
        row.band:SetShown(group ~= nil)
        row.selected:SetShown(not group and item == pane.selected)
        if group then
            row.heading:SetText((item.isCollapsed and "+  " or "-  ") .. group.name)
            row.count:SetText(("%d member%s"):format(#group.members, #group.members == 1 and "" or "s"))
            row.name:SetText("")
            row.skill:SetText("")
            row.special:SetText("")
            row.online:SetText("")
            return
        end
        row.heading:SetText("")
        row.count:SetText("")
        row.name:SetText(UI.PlayerName(item.record.a, item.record.d.c)
            .. (Members.AltOf(item.record.a) and " |cff888888(alt)|r" or ""))
        row.skill:SetText(tostring(item.entry.k))
        row.special:SetText(item.matches and ("|cffffffff%d match%s|r"):format(item.matches,
            item.matches == 1 and "" or "es") or Professions.Specialization(item.entry) or "")
        row.online:SetText(UI.OnlineText(item.record.a))
    end
end

local function ShowRecipeTooltip(row)
    local recipe = row.item
    local details = Professions.Details(recipe.id)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if details.item then
        GameTooltip:SetHyperlink("item:" .. details.item)
    else
        GameTooltip:SetSpellByID(recipe.id)
    end
    if details.reagents[1] then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Reagents")
        for _, reagent in ipairs(details.reagents) do
            reagent.n = "Item " .. reagent.i -- until the game has loaded its name
            GameTooltip:AddLine(("%s x%d"):format(UI.ItemName(reagent), reagent.q), 1, 1, 1)
        end
    end
    GameTooltip:Show()
end

-- Starts a request in the Market for what a recipe makes. Enchants make no item, so they are
-- asked for by name.
local function RequestRecipe(recipe, crafter)
    local itemID = Professions.Details(recipe.id).item
    ns.OpenRequestForm({
        item = { i = itemID, n = itemID and C_Item.GetItemNameByID(itemID) or recipe.name, q = 1 },
        note = crafter ~= ns.me and crafter .. " can make this" or nil,
    })
end

local function RequestButton(row, text, width, title, explanation, onClick)
    local button = UI.Button(row, text, width, onClick)
    button:SetScript("OnEnter", function()
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(Permissions.Can(ns.me, "request") and explanation
            or "Your guild rank can't post requests.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    button:SetMotionScriptsWhileDisabled(true)
    return button
end

local function CreateRecipeRow(row)
    row.request = RequestButton(row, "+", 24, "Request this",
        "Opens a new request in the Market. Nothing is posted until you click Post.",
        function() RequestRecipe(row.item, row.item.crafter) end)
    row.request:SetPoint("RIGHT", -4, 0)
    row.mats = RequestButton(row, "Mats", 48, "Request the ingredients",
        "Lists what this needs and what you have, to request one or all of them.",
        function() ns.OpenIngredients(row.item) end)
    row.mats:SetPoint("RIGHT", -32, 0)
    row.bound = UI.Label(row, "BoP", "GameFontDisableSmall")
    row.bound:SetPoint("RIGHT", -6, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 6, 0)
    row.name = UI.Label(row, "", "GameFontHighlight")
    row.name:SetPoint("LEFT", 30, 0)
    row.name:SetPoint("RIGHT", row.mats, "LEFT", -6, 0)
    row.name:SetWordWrap(false)
    row:SetScript("OnEnter", ShowRecipeTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
end

local function UpdateRecipeRow(row, item)
    local details = Professions.Details(item.id)
    local isBound = details.item ~= nil and UI.IsBound(details.item)
    row.icon:SetTexture(details.icon or UI.QUESTION_ICON)
    row.name:SetText(item.name)
    row.request:SetShown(not isBound)
    row.bound:SetShown(isBound)
    row.request:SetEnabled(Permissions.Can(ns.me, "request"))
    row.mats:SetShown(details.reagents[1] ~= nil)
    row.mats:SetEnabled(Permissions.Can(ns.me, "request"))
end

local function CreateDetail(parent, pane)
    local detail = CreateFrame("Frame", nil, parent)
    detail.name = UI.Label(detail, "", "GameFontNormalLarge")
    detail.name:SetPoint("TOPLEFT", 10, -8)
    detail.name:SetPoint("TOPRIGHT", -106, -8)
    detail.name:SetWordWrap(false)
    detail.info = UI.Label(detail, "", "GameFontHighlight")
    detail.info:SetPoint("TOPLEFT", 10, -30)
    detail.others = UI.Label(detail, "", "GameFontDisableSmall")
    detail.others:SetPoint("TOPLEFT", 10, -50)
    detail.others:SetPoint("TOPRIGHT", -10, -50)
    detail.others:SetWordWrap(false)
    detail.whisper = UI.Button(detail, "Whisper", 90, function() UI.Whisper(pane.selected.record.a) end)
    detail.whisper:SetPoint("TOPRIGHT", -8, -8)
    local body = CreateFrame("Frame", nil, detail, "InsetFrameTemplate")
    body:SetPoint("TOPLEFT", 6, -68)
    body:SetPoint("BOTTOMRIGHT", -6, 4)
    detail.recipes = UI.List(body, 22, CreateRecipeRow, UpdateRecipeRow)
    detail.recipes:SetPoint("TOPLEFT", 4, -4)
    detail.recipes:SetPoint("BOTTOMRIGHT", -4, 4)

    function detail:Refresh(member, search)
        local record, entry = member.record, member.entry
        local all = Professions.Recipes(entry)
        self.name:SetText(UI.PlayerName(record.a, record.d.c))
        local special = Professions.Specialization(entry)
        local title = entry.n .. (special and " (" .. special .. ")" or "")
        self.info:SetText(("%s  %d / %d%s"):format(title, entry.k, entry.m,
            all and ("  |cff888888(%d recipe%s)|r"):format(#all, #all == 1 and "" or "s") or ""))
        local others = {}
        for _, other in ipairs(record.d.p) do
            if other.s ~= entry.s then table.insert(others, ("%s %d"):format(other.n, other.k)) end
        end
        local main = Members.AltOf(record.a)
        self.others:SetText(("%s%s, updated %s%s"):format(main and "Alt of " .. main .. ". " or "",
            UI.OnlineText(record.a), ns.FormatTime(record.r),
            others[1] and ".  Also: " .. table.concat(others, ", ") or ""))
        self.whisper:SetShown(Members.MainOf(record.a) ~= Members.MainOf(ns.me))
        -- If only the member or the profession matched, show everything they can make.
        local recipes = Professions.Find(entry, member.matches and search or "")
        for _, recipe in ipairs(recipes) do recipe.crafter = record.a end
        self.recipes:SetItems(recipes,
            Professions.HasRecipes(entry.s) and "Recipes appear here once they open this profession's window."
            or entry.n .. " has no recipes.")
    end
    return detail
end

function ns.CreateProfessionView(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane.collapsed = {} -- [skill line] = true

    pane.search = UI.EditBox(pane, 250, "Search for a recipe, profession or member", 60)
    pane.search:SetPoint("TOPLEFT", 14, -10)
    pane.search:HookScript("OnTextChanged", function() pane:Refresh() end)
    local clear = UI.Button(pane, "Clear", 56, function()
        pane.search:SetText("")
        pane.search:ClearFocus()
    end)
    clear:SetPoint("LEFT", pane.search, "RIGHT", 6, 0)

    pane.list = UI.List(pane, 24, CreateMemberRow(pane), UpdateMemberRow(pane))
    pane.list:SetPoint("TOPLEFT", 4, -40)
    pane.list:SetPoint("BOTTOMLEFT", 4, 28)
    pane.list:SetWidth(LIST_WIDTH)
    pane.unread = UI.Label(pane, "", "GameFontNormalSmall")
    pane.unread:SetPoint("BOTTOMLEFT", 10, 10)
    pane.unread:SetPoint("BOTTOMRIGHT", -10, 10)
    pane.unread:SetWordWrap(false)
    pane.detail = CreateDetail(pane, pane)
    pane.detail:SetPoint("TOPLEFT", LIST_WIDTH + 8, 0)
    pane.detail:SetPoint("BOTTOMRIGHT", 0, 28)

    function pane:Refresh()
        local search = ns.CleanText(self.search:GetText(), 60)
        local rows, first = {}, nil
        self.selected = nil
        for _, group in ipairs(Professions.Groups(search)) do
            -- A search opens everything, so no match stays hidden.
            local isCollapsed = search == "" and self.collapsed[group.line] == true
            table.insert(rows, { group = group, isCollapsed = isCollapsed })
            for _, member in ipairs(group.members) do
                if not isCollapsed then table.insert(rows, member) end
                first = first or member
                if member.record.id == self.selectedID and group.line == self.selectedLine then
                    self.selected = member
                end
            end
        end
        if not self.selected and first then
            self.selected = first
            -- Results of a search don't replace the player's own choice.
            if search == "" then self.selectedID, self.selectedLine = first.record.id, first.entry.s end
        end
        self.list:SetItems(rows, search ~= "" and "Nothing found. Members only appear if they use this addon."
            or "No professions shared yet. Members appear here once they log in with this addon.")

        local unread = Professions.Unread()
        self.unread:SetText(unread[1] and ("Click Setup below to share your recipes for: %s"):format(
            table.concat(unread, ", ")) or "")
        self.detail:SetShown(self.selected ~= nil)
        if self.selected then self.detail:Refresh(self.selected, search) end
    end
    return pane
end
